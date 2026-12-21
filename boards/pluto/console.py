#!/usr/bin/env python3
"""PLUTO serial console (the FT230X on the power micro-USB, 115200 8N1): send a line, wait for a pattern.

usage: console.py [--port DEV] [--send LINE] [--until REGEX] [--spam] [--timeout S]

Prints everything it reads. Exits 0 when REGEX appears (or, without --until, when the timeout ends), 1 on timeout.
--spam keeps sending CR until REGEX appears: that stops U-Boot's autoboot.
"""
import argparse
import os
import re
import select
import sys
import termios
import time


def open_port(dev):
    fd = os.open(dev, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
    a = termios.tcgetattr(fd)
    a[0] = a[1] = a[3] = 0  # raw: no input, output or line processing
    a[2] = termios.CS8 | termios.CREAD | termios.CLOCAL
    a[4] = a[5] = termios.B115200
    a[6][termios.VMIN] = a[6][termios.VTIME] = 0
    termios.tcsetattr(fd, termios.TCSANOW, a)
    termios.tcflush(fd, termios.TCIFLUSH)
    return fd


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--port", default=os.environ.get("PLUTO_CONSOLE", "/dev/ttyUSB0"))
    ap.add_argument("--send")
    ap.add_argument("--until")
    ap.add_argument("--spam", action="store_true")
    ap.add_argument("--timeout", type=float, default=30)
    args = ap.parse_args()

    fd = open_port(args.port)
    if args.send is not None:
        os.write(fd, args.send.encode() + b"\r")
    pat = re.compile(args.until) if args.until else None
    seen, end = "", time.monotonic() + args.timeout
    while time.monotonic() < end:
        if args.spam:
            os.write(fd, b"\r")
        if select.select([fd], [], [], 0.02)[0]:
            text = os.read(fd, 4096).decode(errors="replace")
            sys.stdout.write(text)
            sys.stdout.flush()
            seen += text
            if pat and pat.search(seen):
                print()
                return 0
    if pat:
        print(f"\nconsole.py: no /{args.until}/ within {args.timeout:g} s", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
