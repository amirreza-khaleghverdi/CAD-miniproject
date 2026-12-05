# Digital Image Filter in VHDL (Phase 3)

QQVGA (160x120) 8-bit grayscale image filter implemented in synthesizable
VHDL. The design uses a 3x3 sliding window, a coefficient ROM, a signed
multiply-accumulate unit, a control FSM, selectable border handling, and
three filters: smoothening, sharpening and Sobel edge detection.

The project is based on the original
[Digital-Image-Filter-in-VHDL](https://github.com/abhistranger/Digital-Image-Filter-in-VHDL)
source. Phase 2 corrected and completed the original architecture and added
output saturation. Phase 3 adds two genuinely new features:

1. **Sobel edge-detection mode** — a third filter using two convolution
   passes (Gx and Gy) and the `|Gx| + |Gy|` magnitude approximation.
2. **Runtime-configurable border handling** — zero padding or replication
   padding, selectable per operation and applied to all filters.

Both features are latched at the start of an operation, so changing the
control inputs mid-operation cannot corrupt the current result.

---

## 1. Directory layout

```
Digital-Image-Filter-in-VHDL/
├── src/
│   ├── image_filter_pkg.vhd   constants + unified golden reference model
│   ├── RAM_64Kx8.vhd          64K x 8 synchronous image RAM
│   ├── ROM_64x9.vhd           64 x 9 coefficient ROM (4 banks)
│   ├── MAC.vhd                signed multiply-accumulate unit
│   └── Image_filter.vhd       top-level FSM + datapath
├── tb/
│   ├── tb_pkg.vhd             hex I/O + reference comparison + test runners
│   ├── tb_Image_filter.vhd    original smooth/sharp self-checking testbench
│   ├── tb_small.vhd           8x6 smoke-test wrapper
│   ├── tb_qqvga.vhd           160x120 full regression wrapper
│   ├── tb_features.vhd        Phase 3 edge/border self-checking testbench
│   ├── tb_features_small.vhd  8x6 feature-test wrapper
│   └── tb_features_qqvga.vhd  160x120 feature-test wrapper
├── data/
│   ├── generate_test_images.py
│   ├── test_small.hex         8x6 deterministic input
│   └── test_qqvga.hex         160x120 deterministic input
├── results/                   outputs and logs produced by actual simulation
├── scripts/
│   ├── run_sim_ghdl.ps1       free GHDL flow (recommended)
│   ├── run_sim_ghdl.bat       Windows launcher for the GHDL flow
│   ├── run_sim.ps1            ModelSim/QuestaSim flow
│   ├── run_sim.bat            Windows launcher for the ModelSim flow
│   ├── verify_outputs.py      independent Python reference check
│   └── hex_to_pgm.py          convert .hex dumps to PGM images
├── asm_chart.pdf              original design documents
├── Overview of Design.pdf
└── README.md
```

`sim/` is a generated build directory and is ignored by git.

---

## 2. Architecture

```
                 +----------------------+
 load interface  |                      |
 --------------->|     RAM_64Kx8        |<-------------------+
                 |  input  : 0..19199   |                    |
                 |  output : 32768..    |                    |
                 +----------+-----------+                    |
                            | read pixel                     | write result
                            v                                |
                 +----------------------+                    |
                 |  3x3 sliding window  |                    |
                 |  zero or replication |                    |
                 +----------+-----------+                    |
                            | pixel                          |
                            v                                |
                 +----------------------+   +----------------+
                 |         MAC          |<--| ROM_64x9       |
                 |  pixel * coeff + acc |   | smooth/sharp   |
                 +----------+-----------+   | Sobel Gx/Gy    |
                            | accumulator   +----------------+
                            v
                 +----------------------+
                 | NORMALIZE / MAGNITUDE|
                 |  /9 or |Gx| + |Gy|   |
                 +----------+-----------+
                            |
                            v
                 +----------------------+
                 | SATURATE / CLIP      |
                 |  0 <= out <= 255     |
                 +----------+-----------+
                            |
                            v
                       Output RAM
```

Key constants (`src/image_filter_pkg.vhd`):

| Constant | Value |
|---|---|
| `PIXEL_WIDTH` | 8 |
| `COEFF_WIDTH` | 9 |
| `ACC_WIDTH` | 24 |
| `ADDR_WIDTH` | 16 |
| `ROM_ADDR_WIDTH` | 6 |
| `INPUT_BASE` | 0 |
| `OUTPUT_BASE` | 32768 |
| `SMOOTH_BASE` | 0 |
| `SHARP_BASE` | 16 |
| `SOBEL_GX_BASE` | 32 |
| `SOBEL_GY_BASE` | 48 |

Top-level control inputs:

| Input | Meaning |
|---|---|
| `filter_select` | `'0'` = smoothening, `'1'` = sharpening |
| `edge_enable` | `'1'` = Sobel edge detection (overrides `filter_select`) |
| `border_mode` | `'0'` = zero padding, `'1'` = replication padding |

The top-level entity has generics `IMAGE_WIDTH` (default 160) and
`IMAGE_HEIGHT` (default 120), so the same RTL can be verified on a small
image and on the full QQVGA image.

---

## 3. MAC (`src/MAC.vhd`)

| Signal | Type | Width | Range |
|---|---|---|---|
| pixel | unsigned | 8 | 0..255 |
| coefficient | signed | 9 | -256..255 |
| product | signed | 18 | pixel x coefficient |
| accumulator | signed | 24 | sum of 9 products |

Implementation details:

- Pixel is resized to a 9-bit **signed** value (`signed(resize(pixel, 9))`)
  so it multiplies correctly with the signed coefficient.
- `product = signed(pixel_9) * coefficient` (18-bit signed result).
- `clear = '1'` loads the first product into the accumulator.
- `enable = '1'` adds the next product.
- `reset = '1'` asynchronously clears the accumulator.
- `IEEE.NUMERIC_STD` is used throughout; there is no arithmetic directly on
  `std_logic_vector`.

The 24-bit accumulator is intentionally wider than the worst case
(9 x 255 x 256 = 587,520, which fits in 21 signed bits) to leave headroom.
Sobel uses coefficients in the range -2..+2, so its worst-case partial sums
are much smaller.

---

## 4. ROM coefficients (`src/ROM_64x9.vhd`)

Coefficients are 9-bit two's-complement values. The ROM was expanded from
32 to 64 entries so that all four kernels fit without moving the original
banks. The original smoothening and sharpening banks keep their original
base addresses (0 and 16), so the existing datapath is unchanged.

### Smoothening bank — base address 0

```
1 1 1
1 1 1
1 1 1
```

### Sharpening bank — base address 16

```
 0 -1  0
-1  5 -1
 0 -1  0
```

### Sobel Gx bank — base address 32

```
-1  0  1
-2  0  2
-1  0  1
```

### Sobel Gy bank — base address 48

```
-1 -2 -1
 0  0  0
 1  2  1
```

Addresses 9..15, 25..31, 41..47 and 57..63 are zero. The FSM selects the
base address from the latched mode:

- smoothening -> `SMOOTH_BASE = 0`
- sharpening  -> `SHARP_BASE = 16`
- edge, first pass (Gx)  -> `SOBEL_GX_BASE = 32`
- edge, second pass (Gy) -> `SOBEL_GY_BASE = 48`

---

## 5. RAM (`src/RAM_64Kx8.vhd`)

- 65,536 x 8 synchronous single-port RAM.
- The array is explicitly initialized to zero.
- Input image: addresses `0 .. 19199` (`0x0000 .. 0x4AFF`).
- Output image: addresses `32768 .. 51967` (`0x8000 .. 0xCAFF`).
- Input and output regions do not overlap.

### Image loading mechanism

The top-level exposes a simple load port:

```vhdl
load_enable  : in std_logic;
load_address : in std_logic_vector(15 downto 0);
load_data    : in std_logic_vector(7 downto 0);
```

The testbench reads a `.hex` file, then writes each pixel through this port
while the FSM is idle. No pixel data is hard-coded in the RTL.

The same RAM is later read through `out_read_enable` / `out_address` /
`out_data` to verify and export the result.

---

## 6. FSM (`src/Image_filter.vhd`)

| State | Purpose |
|---|---|
| `IDLE` | Wait for a rising edge on `start`. `ack` holds its previous value. |
| `INIT` | Clear `ack`, reset coordinates, latch mode and border mode, select the first coefficient base. |
| `FETCH` | Drive the RAM address and ROM coefficient address for the current tap. |
| `MAC_WAIT` | RAM/ROM data is valid; apply border handling and accumulate the product. |
| `NORMALIZE` | Divide by 9 (smooth), pass through (sharp), or save Gx and start Gy (edge). |
| `SATURATE` | Clamp the normalized value or gradient magnitude to 0..255. |
| `WRITE` | Write the saturated byte to the output region of RAM. |
| `NEXT_PIXEL` | Advance x/y; wrap rows; finish after the last pixel. |
| `DONE` | Assert `ack` and return to `IDLE`. |

For smoothening and sharpening, each pixel uses 9 taps x 2 cycles (fetch +
MAC) plus control cycles. For Sobel edge detection, the FSM runs two 9-tap
passes per pixel: the first pass accumulates Gx, saves it in `gx_reg`, and
the second pass accumulates Gy. The magnitude `|Gx| + |Gy|` is then
computed in `NORMALIZE` and saturated. Edge mode therefore takes roughly
twice the processing time of a single filter; this is the main hardware
trade-off of the new mode.

### Start behavior

`start` is rising-edge detected (`start = '1' and start_prev = '0'`). It is
ignored while the FSM is processing, so it cannot restart an operation in
progress. To start a new operation, `start` must return low and then rise
again.

### Ack behavior

`ack` is a level output:

- cleared in `INIT`,
- asserted in `DONE`,
- held asserted through `IDLE` until the next `INIT` or reset.

This makes it easy for a testbench or host to wait for `ack = '1'` and then
read the output RAM.

---

## 7. 3x3 window and border handling

For output pixel `(x, y)` the taps are read in row-major order:

```
(x-1,y-1) (x,y-1) (x+1,y-1)
(x-1,y)   (x,y)   (x+1,y)
(x-1,y+1) (x,y+1) (x+1,y+1)
```

Two border modes are supported and latched at the start of an operation:

### Zero padding (`border_mode = '0'`)

Out-of-bounds taps contribute `0`:

```
if px < 0 or px >= 160 or py < 0 or py >= 120:
    pixel = 0
```

This is the original behaviour and remains the default for the regression
tests.

### Replication padding (`border_mode = '1'`)

Out-of-bounds coordinates are clamped to the nearest valid pixel:

```
px = clamp(px, 0, width-1)
py = clamp(py, 0, height-1)
pixel = img[py * width + px]
```

This is implemented in hardware by clamping the RAM address in `FETCH`;
`MAC_WAIT` then uses the valid `ram_dout` directly. The same rule is used by
the VHDL golden model and the independent Python reference.

All 160 x 120 output pixels are produced in both modes, including the border
pixels. The original source skipped the outer rows/columns; this version
does not.

---

## 8. Sobel edge detection

Sobel edge detection is selected by `edge_enable = '1'` (it overrides
`filter_select`). The hardware reuses the existing single MAC sequentially:

1. **Gx pass** — accumulate the Gx kernel from `SOBEL_GX_BASE`.
2. Save the Gx accumulator in `gx_reg`.
3. **Gy pass** — accumulate the Gy kernel from `SOBEL_GY_BASE`.
4. Compute `magnitude = |Gx| + |Gy|` in `NORMALIZE`.
5. Saturate the magnitude to 0..255 and write it to the output RAM.

The `|Gx| + |Gy|` approximation avoids a square root while remaining a
standard, defensible edge-strength measure. The VHDL golden model and the
Python verifier implement the same approximation.

The border mode applies to both passes. Replication padding produces
different border responses from zero padding, which is visible in the
committed `results/output_edge.pgm` and `results/output_edge_repl.pgm`.

---

## 9. Normalization and saturation

Smoothening:

- The nine products are summed with coefficients equal to +1.
- The sum is non-negative and at most `9 * 255 = 2295`.
- Normalization is deterministic integer division by 9:
  `normalized = sum / 9`, truncating toward zero.
- Because the sum is non-negative, truncation is identical to floor.

Sharpening:

- No division is applied.
- The signed accumulator is passed directly to saturation.

Sobel:

- No division is applied.
- The gradient magnitude `|Gx| + |Gy|` is passed to saturation.

Saturation clamps the result to 0..255 in the `SATURATE` state. It is
essential for sharpening, where negative overshoot and values above 255 are
common near high-contrast edges, and for Sobel, where the magnitude can
exceed 255.

---

## 10. Testbenches and reference model

`tb/tb_Image_filter.vhd` is the original generic self-checking testbench. It:

1. Loads the input image from a `.hex` file.
2. Resets the design.
3. Writes all pixels into the input RAM through the load interface.
4. Runs the smoothening filter.
5. Waits for `ack`.
6. Reads every output pixel through the output read interface.
7. Compares every pixel against the golden model.
8. Repeats steps 4-7 for the sharpening filter.
9. Writes the actual output to `results/*.hex`.
10. Prints `TEST PASSED` or `TEST FAILED` and exits with status 0 or 1.

`tb/tb_features.vhd` is the Phase 3 self-checking testbench. It runs four
cases on the same loaded image:

1. Sobel edge detection, zero padding.
2. Sobel edge detection, replication padding.
3. Smoothening, replication padding.
4. Sharpening, replication padding.

It compares every pixel against the unified `ref_filter` golden model and
writes the actual outputs to `results/*.hex`.

The golden model is in `src/image_filter_pkg.vhd`:

- `ref_filter(img, width, height, x, y, mode, border_mode)` is the unified
  model for smooth/sharp/edge and both border modes.
- `ref_convolution(...)` remains as a backward-compatible wrapper for the
  original testbench.

An additional, fully independent Python implementation
(`scripts/verify_outputs.py`) re-checks all simulator output files,
including the new edge and replication cases.

Wrappers:

- `tb/tb_small.vhd` — 8x6 smooth/sharp regression.
- `tb/tb_qqvga.vhd` — 160x120 smooth/sharp regression.
- `tb/tb_features_small.vhd` — 8x6 edge/replication tests.
- `tb/tb_features_qqvga.vhd` — 160x120 edge/replication tests.

Test data is deterministic and generated by
`data/generate_test_images.py`. The full test image contains a gradient, a
bright block, a dark block, and a high-contrast checkerboard patch.

---

## 11. Running the simulation

### Option A: GHDL (free, recommended)

Install GHDL once:

```powershell
winget install ghdl.ghdl.ucrt64.mcode
```

Run from the repository root:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_sim_ghdl.ps1
```

The script analyzes the sources with VHDL-2008, runs `tb_small`,
`tb_qqvga`, `tb_features_small` and `tb_features_qqvga`, writes logs to
`results/`, and exits non-zero on failure.

### Option B: ModelSim / QuestaSim

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_sim.ps1
```

This requires a working ModelSim/QuestaSim license. If no license is
available, `vsim` cannot run; the GHDL flow above is the fallback. The
sources themselves compile cleanly with ModelSim `vcom` (see below).

### Manual GHDL commands

From the repository root:

```powershell
New-Item -ItemType Directory -Force sim\ghdlwork
ghdl -a --std=08 --workdir=sim\ghdlwork `
  src\image_filter_pkg.vhd src\RAM_64Kx8.vhd src\ROM_64x9.vhd `
  src\MAC.vhd src\Image_filter.vhd `
  tb\tb_pkg.vhd tb\tb_Image_filter.vhd tb\tb_small.vhd tb\tb_qqvga.vhd `
  tb\tb_features.vhd tb\tb_features_small.vhd tb\tb_features_qqvga.vhd

Push-Location sim
ghdl -e --std=08 --workdir=ghdlwork tb_qqvga
ghdl -r --std=08 --workdir=ghdlwork tb_qqvga
ghdl -e --std=08 --workdir=ghdlwork tb_features_qqvga
ghdl -r --std=08 --workdir=ghdlwork tb_features_qqvga
Pop-Location
```

The testbench uses paths relative to `sim/` (`../data/...`, `../results/...`),
so run it from the `sim/` directory as the scripts do.

### Regenerate test images

```powershell
python data\generate_test_images.py
```

### Check output files independently

```powershell
python scripts\verify_outputs.py
```

### Convert output to an image

```powershell
python scripts\hex_to_pgm.py results\output_smooth.hex results\output_smooth.pgm
python scripts\hex_to_pgm.py results\output_sharp.hex results\output_sharp.pgm
python scripts\hex_to_pgm.py results\output_edge.hex results\output_edge.pgm
python scripts\hex_to_pgm.py results\output_edge_repl.hex results\output_edge_repl.pgm
```

PGM files can be opened with most image viewers (GIMP, IrfanView, etc.).

---

## 12. Verification status

This section records what was actually executed in this workspace.

### VERIFIED BY STATIC ANALYSIS / COMPILATION

- All VHDL sources compile cleanly with ModelSim `vcom` 2020.4:
  `Errors: 0, Warnings: 0`.
- VHDL-2008 analysis with GHDL 6.0.0 succeeds.

### SIMULATION EXECUTED: YES (GHDL 6.0.0)

Commands: `scripts/run_sim_ghdl.ps1`

Results:

```
tb_small:
  Smoothening filter: 0 mismatches out of 48
  Sharpening  filter: 0 mismatches out of 48
  TEST PASSED: all 48 pixels matched for both filters

tb_qqvga:
  Smoothening filter: 0 mismatches out of 19200
  Sharpening  filter: 0 mismatches out of 19200
  TEST PASSED: all 19200 pixels matched for both filters

tb_features_small:
  edge / zero padding:        0 mismatches out of 48
  edge / replication padding: 0 mismatches out of 48
  smooth / replication:       0 mismatches out of 48
  sharp / replication:        0 mismatches out of 48
  TEST PASSED: all 48 pixels matched for edge and replication tests

tb_features_qqvga:
  edge / zero padding:        0 mismatches out of 19200
  edge / replication padding: 0 mismatches out of 19200
  smooth / replication:       0 mismatches out of 19200
  sharp / replication:        0 mismatches out of 19200
  TEST PASSED: all 19200 pixels matched for edge and replication tests
```

Independent Python reference check:

```
PASS output_small_smooth.hex:     0 mismatches out of 48     (mode=0, border=0)
PASS output_small_sharp.hex:      0 mismatches out of 48     (mode=1, border=0)
PASS output_smooth.hex:           0 mismatches out of 19200  (mode=0, border=0)
PASS output_sharp.hex:            0 mismatches out of 19200  (mode=1, border=0)
PASS output_small_edge.hex:       0 mismatches out of 48     (mode=2, border=0)
PASS output_edge.hex:             0 mismatches out of 19200  (mode=2, border=0)
PASS output_small_edge_repl.hex:  0 mismatches out of 48     (mode=2, border=1)
PASS output_edge_repl.hex:        0 mismatches out of 19200  (mode=2, border=1)
PASS output_small_smooth_repl.hex:0 mismatches out of 48     (mode=0, border=1)
PASS output_small_sharp_repl.hex: 0 mismatches out of 48     (mode=1, border=1)
PASS output_smooth_repl.hex:      0 mismatches out of 19200  (mode=0, border=1)
PASS output_sharp_repl.hex:       0 mismatches out of 19200  (mode=1, border=1)
INDEPENDENT REFERENCE CHECK: PASS
```

Generated artifacts (from the actual simulation):

- `results/output_smooth.hex`, `results/output_sharp.hex`
- `results/output_small_smooth.hex`, `results/output_small_sharp.hex`
- `results/output_edge.hex`, `results/output_edge_repl.hex`
- `results/output_small_edge.hex`, `results/output_small_edge_repl.hex`
- `results/output_smooth_repl.hex`, `results/output_sharp_repl.hex`
- `results/output_small_smooth_repl.hex`, `results/output_small_sharp_repl.hex`
- `results/tb_small_log.txt`, `results/tb_qqvga_log.txt`
- `results/tb_features_small_log.txt`, `results/tb_features_qqvga_log.txt`
- PGM images for the original and new outputs.

Measured border-mode impact (QQVGA, actual outputs):

| Comparison | Differing pixels | All at border? | Max difference |
|---|---:|---|---:|
| smooth zero vs replication | 556 | yes | 126 |
| sharp zero vs replication | 486 | yes | 166 |
| edge zero vs replication | 402 | yes | 225 |

Measured edge-mode distinctness (QQVGA, actual outputs):

| Comparison | Differing pixels | Max difference |
|---|---:|---:|
| edge vs smooth | 19,147 / 19,200 | 250 |
| edge vs sharp | 17,453 / 19,200 | 255 |

Measured processing time per QQVGA frame (GHDL timestamps, 100 MHz clock):

- smoothening or sharpening: about 4.4 ms per frame.
- Sobel edge detection: about 8.1 ms per frame (two 9-tap passes).

### ModelSim note

ModelSim `vcom` compiled the design and all testbenches successfully
(`Errors: 0, Warnings: 0`). `vsim` could not check out a license in this
environment (`Unable to checkout a license`). Therefore the ModelSim
simulation itself was **not** executed. The GHDL results above are the
actual simulation evidence for this project.

### Synthesis note

Synthesis was **not** run in this workspace. The RTL uses synthesizable
constructs, but no timing, area or resource numbers are claimed.

---

## 13. Original issues fixed in Phase 2

1. **MAC signal/width problems** — the MAC was rewritten with explicit
   unsigned pixels, signed coefficients, an 18-bit signed product and a
   24-bit signed accumulator.
2. **Uninitialized RAM/ROM** — RAM is initialized to zero; ROM is fully
   initialized with the coefficient banks.
3. **Image loading** — a dedicated `load_enable` / `load_address` /
   `load_data` interface loads pixels from a hex file.
4. **Real coefficients** — smoothening `1/9` and sharpening
   `0,-1,0,-1,5,-1,0,-1,0` are stored in ROM.
5. **Filter selection** — `filter_select` selects the ROM bank and is
   latched at the start of each operation.
6. **Border handling** — zero padding is applied and all 160x120 pixels are
   processed, unlike the original which skipped the border.
7. **Saturation** — hardware clipping was added after normalization.
8. **Verification** — a complete self-checking testbench, golden model,
   independent Python check and actual GHDL simulation were added.

## 14. Phase 3 innovations

1. **Sobel edge detection** — a third filter with two 9-tap passes, a saved
   Gx accumulator, and a hardware `|Gx| + |Gy|` magnitude stage. It is
   selected by the new `edge_enable` input and reuses the existing MAC,
   RAM and FSM instead of duplicating the datapath.
2. **Configurable border handling** — the new `border_mode` input selects
   zero padding or replication padding. The RTL clamps the RAM address for
   replication, and the golden model and Python verifier implement the same
   rule. Border-mode changes affect only border pixels, as measured above.

Both inputs are latched in `INIT`, preserving the existing start/ack flow
and preventing mid-operation changes from corrupting a frame.

---

## 15. Remaining limitations

- Sobel uses two sequential passes, so it is roughly 1.8x slower than a
  single smooth/sharp pass on the same hardware. A parallel dual-MAC version
  would be faster but would increase area.
- The gradient magnitude uses the `|Gx| + |Gy|` approximation rather than
  `sqrt(Gx^2 + Gy^2)`; this is a deliberate area/latency trade-off.
- No synthesis, timing closure or resource-utilization run was performed.
- ModelSim simulation was not run because of the license limitation; GHDL
  simulation and ModelSim compilation were performed.
- The design still processes one pixel at a time with a shared MAC; no
  line-buffer or streaming input path was added.
