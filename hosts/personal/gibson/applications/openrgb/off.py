"""
Use OpenRGB to turn every LED off before a sleep, and wait until it has.

The server writes to the controllers on threads of its own, so a client
that sends black and exits returns long before the slow SMBus the RAM sits
on has been written. The sleep then freezes the system with some sticks
still lit. This sends black several times, as a write the SMBus drops is
put right by the next, then waits for the last to reach the hardware.

The motherboard's lighting controller runs on standby power, so a sleep
never resets it, but the fan controller on its addressable header loses
power. On wake that controller shows its own rainbow until it sees a
signal, and a board left in Direct mode sends none until the server is
back. The board is therefore left running its own effect, which keeps
signalling through the sleep. Its header is unpowered meanwhile, so the
fans stay dark.

Settings come from the environment:
  OFF_PASSES       times black is sent to every device (default 3)
  OFF_GAP          seconds between passes, and after the last (default 1)
  OFF_KEEP_DEVICE  name of the device left on its own effect (default none)
  OFF_KEEP_MODE    that effect (default Breathing)
  OFF_KEEP_COLOUR  its colour as hex (default 0000FF)
  OPENRGB_PORT     the server's port (default 6742)
"""

import os
import sys
import time

from openrgb import OpenRGBClient
from openrgb.utils import RGBColor

PASSES = int(os.environ.get("OFF_PASSES", "3"))
GAP = float(os.environ.get("OFF_GAP", "1"))
PORT = int(os.environ.get("OPENRGB_PORT", "6742"))

KEEP_DEVICE = os.environ.get("OFF_KEEP_DEVICE", "")
KEEP_MODE = os.environ.get("OFF_KEEP_MODE", "Breathing")
KEEP_COLOUR = RGBColor.fromHEX(os.environ.get("OFF_KEEP_COLOUR", "0000FF"))

BLACK = RGBColor(0, 0, 0)


def keep_effect(device):
    """Run the device's own effect, unsaved, in place of black."""
    mode = next(m for m in device.modes if m.name.lower() == KEEP_MODE.lower())
    if mode.colors:
        mode.colors = [KEEP_COLOUR] * len(mode.colors)
    device.set_mode(mode)


def main():
    client = OpenRGBClient("127.0.0.1", PORT, "off")
    # A sleep soon after a wake can come while the server, restarted on
    # wake, is still finding its devices
    for _ in range(10):
        if client.devices:
            break
        time.sleep(1)
        client.update()

    for _ in range(PASSES):
        for device in client.devices:
            if KEEP_DEVICE and KEEP_DEVICE in device.name:
                try:
                    keep_effect(device)
                except Exception as error:
                    print(f"{device.name}: {error}", file=sys.stderr)
                continue
            try:
                device.set_mode("direct")
            except (ValueError, IndexError):
                pass
            try:
                device.set_color(BLACK)
            except Exception as error:
                print(f"{device.name}: {error}", file=sys.stderr)
        time.sleep(GAP)

    print("off: " + ", ".join(d.name for d in client.devices), flush=True)


if __name__ == "__main__":
    main()
