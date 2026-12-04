#!/usr/bin/env python3
"""Convert a raw grayscale .hex dump to a binary PGM (P5) image.

Usage:
    python scripts/hex_to_pgm.py results/output_smooth.hex results/output_smooth.pgm
    python scripts/hex_to_pgm.py data/test_qqvga.hex data/test_qqvga.pgm

The .hex format is one 8-bit pixel per line (two hex digits), row-major.
"""

import argparse
from pathlib import Path


def read_hex(path: Path):
    with open(path, "r", encoding="ascii") as f:
        return [int(line.strip(), 16) for line in f if line.strip()]


def write_pgm(path: Path, pixels, width: int, height: int):
    if len(pixels) != width * height:
        raise ValueError(
            f"pixel count {len(pixels)} does not match {width}x{height}"
        )
    with open(path, "wb") as f:
        f.write(f"P5\n{width} {height}\n255\n".encode("ascii"))
        f.write(bytes(pixels))


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("input", type=Path, help="input .hex file")
    ap.add_argument("output", type=Path, help="output .pgm file")
    ap.add_argument("--width", type=int, default=160)
    ap.add_argument("--height", type=int, default=120)
    args = ap.parse_args()

    pixels = read_hex(args.input)
    write_pgm(args.output, pixels, args.width, args.height)
    print(f"Wrote {args.output} ({args.width}x{args.height})")


if __name__ == "__main__":
    main()
