"""
Use OpenRGB to cause all LEDs to "breathe" in step.

The controllers' own breathing modes can't be kept in step (each has its
own speed and starts when it is set) and some devices have none. This
drives them all from one clock instead, in Direct mode, through the
OpenRGB server.

Settings come from the environment:
  BREATHE_COLOUR   hex colour at full brightness (default 0000FF)
  BREATHE_PERIOD   seconds per breath (default 8)
  BREATHE_MIN      brightness at the bottom of a breath, 0-1 (default 0.08)
  BREATHE_FPS      frames sent per second (default 25)
  BREATHE_EXCLUDE  comma-separated name parts of devices to leave alone
  OPENRGB_PORT     the server's port (default 6742)
"""

import math
import os
import sys
import time

from openrgb import OpenRGBClient
from openrgb.utils import RGBColor

COLOUR = os.environ.get("BREATHE_COLOUR", "0000FF").lstrip("#")
PERIOD = float(os.environ.get("BREATHE_PERIOD", "8"))
MIN = float(os.environ.get("BREATHE_MIN", "0.08"))
FPS = float(os.environ.get("BREATHE_FPS", "25"))
EXCLUDE = [
    part.strip().lower()
    for part in os.environ.get("BREATHE_EXCLUDE", "").split(",")
    if part.strip()
]
PORT = int(os.environ.get("OPENRGB_PORT", "6742"))

# How often to ask the server for its device list again, so devices it
# finds after we connect are picked up. The server finds the RAM within a
# second of starting but the motherboard's USB controller, which drives the
# fan headers, a few seconds later. So for the first minute it's asked
# often, then rarely.
RESCAN_SECONDS = 30
RESCAN_EARLY_SECONDS = 2
EARLY_SECONDS = 60

BASE = tuple(int(COLOUR[i : i + 2], 16) for i in (0, 2, 4))


def level(now):
    """The "current" brightness, the same for every device.

    The phase comes from the wall clock, so a restart picks the breath up from
    where it left off. A cosine eases in and out at both ends. Raising it to a
    rough gamma spends more of the breath in the dim half, where the eye notices
    steps most, so the fade looks even.
    """
    phase = (1 - math.cos(2 * math.pi * (now % PERIOD) / PERIOD)) / 2
    return MIN + (1 - MIN) * phase**2.2


def wanted(device):
    name = device.name.lower()
    return not any(part in name for part in EXCLUDE)


def set_direct(devices):
    usable = []
    for device in devices:
        try:
            device.set_mode("direct")
            usable.append(device)
        except (ValueError, IndexError):
            print(f"{device.name} has no Direct mode, skipping", file=sys.stderr)
    return usable


def main():
    client = OpenRGBClient("127.0.0.1", PORT, "breathe")
    # The server listens before it has found its devices, which takes a few
    # seconds after it starts (and so after every wake)
    for _ in range(30):
        if any(wanted(d) for d in client.devices):
            break
        time.sleep(1)
        client.update()
    found = [d for d in client.devices if wanted(d)]
    # Every wanted device the server reports, Direct mode or not, so a
    # rescan only redoes set_direct when that list changes
    seen = [d.name for d in found]
    devices = set_direct(found)
    print("breathing " + ", ".join(d.name for d in devices), flush=True)

    last = None
    began = last_scan = time.monotonic()
    frame = 1 / FPS
    while True:
        started = time.monotonic()

        early = started - began < EARLY_SECONDS
        rescan = RESCAN_EARLY_SECONDS if early else RESCAN_SECONDS
        if started - last_scan > rescan:
            client.update()
            fresh = [d for d in client.devices if wanted(d)]
            if [d.name for d in fresh] != seen:
                seen = [d.name for d in fresh]
                devices = set_direct(fresh)
                print("breathing " + ", ".join(d.name for d in devices), flush=True)
                last = None
            last_scan = started

        scale = level(time.time())
        colour = tuple(round(c * scale) for c in BASE)
        # Unchanged frames (the top and bottom of a breath) aren't resent,
        # which spares the slow SMBus the RAM sits on
        if colour != last:
            rgb = RGBColor(*colour)
            for device in devices:
                device.set_color(rgb, fast=True)
            last = colour

        time.sleep(max(0, frame - (time.monotonic() - started)))


if __name__ == "__main__":
    main()
