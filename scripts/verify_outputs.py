#!/usr/bin/env python3
"""Independent Python reference check of the simulation output files.

This is deliberately separate from the VHDL golden model: it re-implements
the 3x3 convolution, zero padding, smoothing division by 9 and saturation
in Python and compares every pixel of the files produced by the simulator.

Usage:
    python scripts/verify_outputs.py
"""

import sys
from pathlib import Path


def read_hex(path: Path):
    with open(path, "r", encoding="ascii") as f:
        return [int(line.strip(), 16) for line in f if line.strip()]


def reference(img, width, height, x, y, filter_sel):
    if filter_sel == 0:
        coeffs = [1] * 9
    else:
        coeffs = [0, -1, 0, -1, 5, -1, 0, -1, 0]

    total = 0
    for tap in range(9):
        px = x + (tap % 3) - 1
        py = y + (tap // 3) - 1
        if 0 <= px < width and 0 <= py < height:
            total += img[py * width + px] * coeffs[tap]

    if filter_sel == 0:
        total = total // 9  # sum is non-negative, matches VHDL truncation

    return max(0, min(255, total))


def check(input_file: Path, output_file: Path, width, height, filter_sel):
    img = read_hex(input_file)
    out = read_hex(output_file)

    expected_count = width * height
    if len(img) != expected_count or len(out) != expected_count:
        print(
            f"FAIL {output_file.name}: size input={len(img)} "
            f"output={len(out)} expected={expected_count}"
        )
        return False

    errors = 0
    for y in range(height):
        for x in range(width):
            expected = reference(img, width, height, x, y, filter_sel)
            actual = out[y * width + x]
            if expected != actual:
                errors += 1
                if errors <= 10:
                    print(
                        f"  mismatch ({x},{y}) expected {expected} got {actual}"
                    )

    status = "PASS" if errors == 0 else "FAIL"
    print(
        f"{status} {output_file.name}: {errors} mismatches "
        f"out of {expected_count}"
    )
    return errors == 0


def main():
    root = Path(__file__).resolve().parent.parent
    cases = [
        (root / "data" / "test_small.hex",
         root / "results" / "output_small_smooth.hex", 8, 6, 0),
        (root / "data" / "test_small.hex",
         root / "results" / "output_small_sharp.hex", 8, 6, 1),
        (root / "data" / "test_qqvga.hex",
         root / "results" / "output_smooth.hex", 160, 120, 0),
        (root / "data" / "test_qqvga.hex",
         root / "results" / "output_sharp.hex", 160, 120, 1),
    ]

    ok = True
    for case in cases:
        ok = check(*case) and ok

    print("INDEPENDENT REFERENCE CHECK:", "PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
