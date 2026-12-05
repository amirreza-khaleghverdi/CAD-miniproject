#!/usr/bin/env python3
"""Independent Python reference check of the simulation output files.

This is deliberately separate from the VHDL golden model: it re-implements
the 3x3 convolution, border handling, smoothing division by 9, Sobel edge
detection and saturation in Python and compares every pixel of the files
produced by the simulator.

Usage:
    python scripts/verify_outputs.py
"""

import sys
from pathlib import Path


def read_hex(path: Path):
    with open(path, "r", encoding="ascii") as f:
        return [int(line.strip(), 16) for line in f if line.strip()]


def reference(img, width, height, x, y, mode, border_mode):
    """mode: 0 = smooth, 1 = sharp, 2 = Sobel edge.
    border_mode: 0 = zero padding, 1 = replication.
    """
    if mode == 2:
        gx = 0
        gy = 0
        for tap in range(9):
            px = x + (tap % 3) - 1
            py = y + (tap // 3) - 1
            if border_mode == 1:
                px = max(0, min(width - 1, px))
                py = max(0, min(height - 1, py))
            if 0 <= px < width and 0 <= py < height:
                p = img[py * width + px]
                if tap == 0:
                    gx -= p
                    gy -= p
                elif tap == 1:
                    gy -= 2 * p
                elif tap == 2:
                    gx += p
                    gy -= p
                elif tap == 3:
                    gx -= 2 * p
                elif tap == 4:
                    pass
                elif tap == 5:
                    gx += 2 * p
                elif tap == 6:
                    gx -= p
                    gy += p
                elif tap == 7:
                    gy += 2 * p
                elif tap == 8:
                    gx += p
                    gy += p
        return max(0, min(255, abs(gx) + abs(gy)))

    if mode == 0:
        coeffs = [1] * 9
    else:
        coeffs = [0, -1, 0, -1, 5, -1, 0, -1, 0]

    total = 0
    for tap in range(9):
        px = x + (tap % 3) - 1
        py = y + (tap // 3) - 1
        if border_mode == 1:
            px = max(0, min(width - 1, px))
            py = max(0, min(height - 1, py))
        if 0 <= px < width and 0 <= py < height:
            total += img[py * width + px] * coeffs[tap]

    if mode == 0:
        total = total // 9  # sum is non-negative, matches VHDL truncation

    return max(0, min(255, total))


def check(input_file: Path, output_file: Path, width, height, mode, border_mode=0):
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
            expected = reference(img, width, height, x, y, mode, border_mode)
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
        f"out of {expected_count} (mode={mode}, border={border_mode})"
    )
    return errors == 0


def main():
    root = Path(__file__).resolve().parent.parent
    data = root / "data"
    res = root / "results"

    cases = [
        # Original smooth/sharp with zero padding (regression).
        (data / "test_small.hex", res / "output_small_smooth.hex", 8, 6, 0, 0),
        (data / "test_small.hex", res / "output_small_sharp.hex", 8, 6, 1, 0),
        (data / "test_qqvga.hex", res / "output_smooth.hex", 160, 120, 0, 0),
        (data / "test_qqvga.hex", res / "output_sharp.hex", 160, 120, 1, 0),
        # Sobel edge detection, zero padding.
        (data / "test_small.hex", res / "output_small_edge.hex", 8, 6, 2, 0),
        (data / "test_qqvga.hex", res / "output_edge.hex", 160, 120, 2, 0),
        # Sobel edge detection, replication padding.
        (data / "test_small.hex", res / "output_small_edge_repl.hex", 8, 6, 2, 1),
        (data / "test_qqvga.hex", res / "output_edge_repl.hex", 160, 120, 2, 1),
        # Smooth/sharp with replication padding.
        (data / "test_small.hex", res / "output_small_smooth_repl.hex", 8, 6, 0, 1),
        (data / "test_small.hex", res / "output_small_sharp_repl.hex", 8, 6, 1, 1),
        (data / "test_qqvga.hex", res / "output_smooth_repl.hex", 160, 120, 0, 1),
        (data / "test_qqvga.hex", res / "output_sharp_repl.hex", 160, 120, 1, 1),
    ]

    ok = True
    for case in cases:
        ok = check(*case) and ok

    print("INDEPENDENT REFERENCE CHECK:", "PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
