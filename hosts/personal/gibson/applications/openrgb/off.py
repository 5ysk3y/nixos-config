"""
Use OpenRGB to turn every LED off before a sleep, and wait until it has.

The server writes to the controllers on threads of its own, so a client
that sends black and exits returns long before the slow SMBus the RAM sits
on has been written. The sleep then freezes the system with some sticks
still lit. This sends black several times, as a write the SMBus drops is
put right by the next, then waits for the last to reach the hardware.

Settings come from the environment:
  OFF_PASSES    times black is sent to every device (default 3)
  OFF_GAP       seconds between passes, and after the last (default 1)
  OPENRGB_PORT  the server's port (default 6742)
"""

import os
import sys
import time

from openrgb import OpenRGBClient
from openrgb.utils import RGBColor

PASSES = int(os.environ.get("OFF_PASSES", "3"))
GAP = float(os.environ.get("OFF_GAP", "1"))
PORT = int(os.environ.get("OPENRGB_PORT", "6742"))

BLACK = RGBColor(0, 0, 0)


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
