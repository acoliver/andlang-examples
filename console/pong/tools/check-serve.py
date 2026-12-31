#!/usr/bin/env python3
"""Run Pong on a Unix pseudo-terminal and verify that it serves without input."""
import fcntl
import os
import pty
import select
import struct
import subprocess
import sys
import termios
import time

binary = sys.argv[1] if len(sys.argv) > 1 else './target/andl/release/pong'
master, slave = pty.openpty()
try:
    fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack('HHHH', 24, 80, 0, 0))
    saved = termios.tcgetattr(slave)
    game = subprocess.Popen([binary], stdin=slave, stdout=slave)
    try:
        # Keep stdin open but silent until the ball has moved on its own.
        deadline = time.monotonic() + 3
        pending = b''
        positions = set()
        while len(positions) < 2:
            timeout = deadline - time.monotonic()
            if timeout <= 0 or not select.select([master], [], [], timeout)[0]:
                sys.exit('Ball did not move without input' if positions else 'No board before input')
            pending += os.read(master, 8192)
            frames = pending.split(b'\x1b[H')
            pending = frames.pop()
            for frame in frames:
                if b'|' in frame and b'O' in frame:
                    positions.add(frame.index(b'O'))
        os.write(master, b'q')
        if game.wait(timeout=2) != 0 or termios.tcgetattr(slave) != saved:
            sys.exit('Pong did not exit cleanly and restore the terminal')
    finally:
        if game.poll() is None:
            game.kill()
            game.wait()
finally:
    os.close(master)
    os.close(slave)
print('Passed: idle serve, quit, and terminal restore')
