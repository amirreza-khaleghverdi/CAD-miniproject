#!/usr/bin/env python3
"""Generate deterministic grayscale test images for the VHDL testbench.

Format: one 8-bit pixel per line, two uppercase hexadecimal digits.
Pixels are stored row-major (left to right, top to bottom).
"""

from pathlib import Path


def write_hex(path: Path, pixels):
    with open(path, "w", encoding="ascii") as f:
        for p in pixels:
            f.write(f"{p & 0xFF:02X}\n")


def small_image(width=8, height=6):
    pixels = []
    for y in range(height):
        for x in range(width):
            v = (10 + x * 7 + y * 9) % 256
            if (x, y) == (3, 2):
                v = 255          # bright impulse
            if (x, y) == (5, 4):
                v = 0            # dark impulse
            pixels.append(v)
    return pixels


def qqvga_image(width=160, height=120):
    pixels = []
    for y in range(height):
        for x in range(width):
            # Smooth deterministic gradient plus a mild 2-D texture.
            v = (x * 3 + y * 5 + (x * y) // 7) % 256

            # Bright block: produces positive sharpening overshoot.
            if 40 <= x < 80 and 30 <= y < 70:
                v = 250

            # Dark block: produces negative sharpening overshoot.
            if 100 <= x < 140 and 60 <= y < 100:
                v = 5

            # High-contrast checkerboard patch.
            if 10 <= x < 30 and 10 <= y < 30:
                v = 255 if ((x // 2 + y // 2) % 2 == 0) else 0

            pixels.append(v)
    return pixels


def main():
    data_dir = Path(__file__).resolve().parent
    write_hex(data_dir / "test_small.hex", small_image())
    write_hex(data_dir / "test_qqvga.hex", qqvga_image())
    print(f"Wrote {data_dir / 'test_small.hex'}")
    print(f"Wrote {data_dir / 'test_qqvga.hex'}")


if __name__ == "__main__":
    main()
