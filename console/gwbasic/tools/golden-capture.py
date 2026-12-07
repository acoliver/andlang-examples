#!/usr/bin/env python3
"""Capture golden output from real GW-BASIC semantics via PC-BASIC.

Usage: golden-capture.py <dir-of-.bas-files> <out-dir>

For each .BAS file in <dir>, runs it headless in PC-BASIC (bug-for-bug
GW-BASIC compatible interpreter, GPL-3, robhagemans/pcbasic) with the
directory mounted as drive A:, and writes the captured stdout to
<out-dir>/<name>.golden. The capture is the raw byte stream PC-BASIC
emits, which uses CRLF line endings and GW-BASIC's exact PRINT
formatting (leading space for positive numbers, trailing space, E+nn
exponent form).

Requires: a Python env with pcbasic installed (pip install pcbasic).
"""

import os
import sys

from pcbasic import Session


def capture(bas_path: str, workdir: str) -> bytes:
    name = os.path.basename(bas_path)
    session = Session(video="cga", devices={"a": workdir})
    session.start()
    session.execute(f'LOAD "{name}"', as_type=bytes)
    return session.execute("RUN", as_type=bytes)


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__, file=sys.stderr)
        return 2
    src_dir, out_dir = sys.argv[1], sys.argv[2]
    os.makedirs(out_dir, exist_ok=True)
    for entry in sorted(os.listdir(src_dir)):
        if not entry.lower().endswith(".bas"):
            continue
        path = os.path.join(src_dir, entry)
        data = capture(path, src_dir)
        golden = os.path.join(out_dir, entry[:-4] + ".golden")
        with open(golden, "wb") as f:
            f.write(data)
        print(f"{entry} -> {golden} ({len(data)} bytes)")
    return 0


if __name__ == "__main__":
    sys.exit(main())