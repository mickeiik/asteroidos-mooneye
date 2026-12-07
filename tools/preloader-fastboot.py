"""Catch the MediaTek preloader at power-on and ask it to boot into fastboot.

At every power-on the watch shows up for about 3 seconds as 0e8d:2000
("MT65xx Preloader") with a serial port, /dev/ttyACM*. Writing "FASTBOOT" to
that port during that window makes the preloader start the bootloader in
fastboot mode; it answers with the reversed word, "TOOBTSAF".

Usage: python3 -I preloader-fastboot.py [seconds to wait, default 180]
"""

import glob
import os
import sys
import termios
import time

deadline = time.time() + float(sys.argv[1] if len(sys.argv) > 1 else 180)


def raw(fd):
    attrs = termios.tcgetattr(fd)
    attrs[0] = 0  # iflag
    attrs[1] = 0  # oflag
    attrs[2] = termios.CS8 | termios.CREAD | termios.CLOCAL  # cflag
    attrs[3] = 0  # lflag
    attrs[6][termios.VMIN] = 0
    attrs[6][termios.VTIME] = 1
    termios.tcsetattr(fd, termios.TCSANOW, attrs)


while time.time() < deadline:
    ports = glob.glob("/dev/ttyACM*")
    if not ports:
        time.sleep(0.02)
        continue
    port = ports[0]
    try:
        fd = os.open(port, os.O_RDWR | os.O_NOCTTY)
    except OSError as e:
        print(f"{port}: {e}", flush=True)
        time.sleep(0.05)
        continue
    print(f"{port}: open", flush=True)
    try:
        raw(fd)
        got = b""
        for _ in range(30):
            os.write(fd, b"FASTBOOT")
            time.sleep(0.05)
            try:
                got += os.read(fd, 64)
            except OSError:
                break
            if b"TOOBTSAF" in got or b"READY" in got:
                break
        print(f"answer: {got!r}", flush=True)
        if b"TOOBTSAF" in got:
            print("fastboot requested", flush=True)
            sys.exit(0)
    except OSError as e:
        print(f"{port}: {e}", flush=True)
    finally:
        try:
            os.close(fd)
        except OSError:
            pass
    time.sleep(0.2)

print("timed out", flush=True)
sys.exit(1)
