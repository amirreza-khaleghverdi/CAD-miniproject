# Digital Image Filter in VHDL (Phase 2)

QQVGA (160x120) 8-bit grayscale image filter implemented in synthesizable
VHDL. The design uses a 3x3 sliding window, a coefficient ROM, a signed
multiply-accumulate unit, a control FSM, zero padding, smoothening and
sharpening filters, and a Phase 2 output saturation/clipping stage.

The project is based on the original
[Digital-Image-Filter-in-VHDL](https://github.com/abhistranger/Digital-Image-Filter-in-VHDL)
source, with the architecture corrected and completed.

---

## 1. Directory layout

```
Digital-Image-Filter-in-VHDL/
├── src/
│   ├── image_filter_pkg.vhd   constants + golden reference model
│   ├── RAM_64Kx8.vhd          64K x 8 synchronous image RAM
│   ├── ROM_32x9.vhd           32 x 9 coefficient ROM
│   ├── MAC.vhd                signed multiply-accumulate unit
│   └── Image_filter.vhd       top-level FSM + datapath
├── tb/
│   ├── tb_pkg.vhd             hex I/O + reference comparison + filter runner
│   ├── tb_Image_filter.vhd    generic self-checking testbench
│   ├── tb_small.vhd           8x6 smoke-test wrapper
│   └── tb_qqvga.vhd           160x120 full verification wrapper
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
                 |  zero padding        |                    |
                 +----------+-----------+                    |
                            | pixel                          |
                            v                                |
                 +----------------------+   +----------------+
                 |         MAC          |<--| ROM_32x9       |
                 |  pixel * coeff + acc |   | smooth/sharp   |
                 +----------+-----------+   +----------------+
                            | accumulator
                            v
                 +----------------------+
                 |    NORMALIZE         |
                 |  /9 for smoothening  |
                 +----------+-----------+
                            |
                            v
                 +----------------------+
                 | SATURATE / CLIP      |  <-- Phase 2 innovation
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
| `INPUT_BASE` | 0 |
| `OUTPUT_BASE` | 32768 |
| `SMOOTH_BASE` | 0 |
| `SHARP_BASE` | 16 |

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
(9 x 255 x 256 = 587,520, which fits in 21 signed bits) to leave headroom and
to keep the datapath simple.

---

## 4. ROM coefficients (`src/ROM_32x9.vhd`)

Coefficients are 9-bit two's-complement values.

### Smoothening bank — base address 0

```
1 1 1
1 1 1
1 1 1
```

| Address | Tap | Value | Encoding |
|---|---|---|---|
| 0 | top-left | +1 | `000000001` |
| 1 | top-middle | +1 | `000000001` |
| 2 | top-right | +1 | `000000001` |
| 3 | middle-left | +1 | `000000001` |
| 4 | center | +1 | `000000001` |
| 5 | middle-right | +1 | `000000001` |
| 6 | bottom-left | +1 | `000000001` |
| 7 | bottom-middle | +1 | `000000001` |
| 8 | bottom-right | +1 | `000000001` |

### Sharpening bank — base address 16

```
 0 -1  0
-1  5 -1
 0 -1  0
```

| Address | Tap | Value | Encoding |
|---|---|---|---|
| 16 | top-left | 0 | `000000000` |
| 17 | top-middle | -1 | `111111111` |
| 18 | top-right | 0 | `000000000` |
| 19 | middle-left | -1 | `111111111` |
| 20 | center | +5 | `000000101` |
| 21 | middle-right | -1 | `111111111` |
| 22 | bottom-left | 0 | `000000000` |
| 23 | bottom-middle | -1 | `111111111` |
| 24 | bottom-right | 0 | `000000000` |

Addresses 9..15 and 25..31 are zero. The FSM selects the base address from
`filter_select`:

- `filter_select = '0'` -> `SMOOTH_BASE = 0`
- `filter_select = '1'` -> `SHARP_BASE = 16`

The selected base is latched at the start of an operation, so changing the
switch mid-operation does not corrupt the current result.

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
| `INIT` | Clear `ack`, reset coordinates, latch `filter_select` and coefficient base. |
| `FETCH` | Drive the RAM address and ROM coefficient address for the current tap. |
| `MAC_WAIT` | RAM/ROM data is valid; apply zero padding and accumulate the product. |
| `NORMALIZE` | Divide by 9 for smoothening; pass through for sharpening. |
| `SATURATE` | Clamp the normalized value to 0..255 (Phase 2 innovation). |
| `WRITE` | Write the saturated byte to the output region of RAM. |
| `NEXT_PIXEL` | Advance x/y; wrap rows; finish after the last pixel. |
| `DONE` | Assert `ack` and return to `IDLE`. |

Each pixel uses 9 taps x 2 cycles (fetch + MAC) plus 4 control cycles, i.e.
22 clock cycles per pixel. At 100 MHz this is about 4.2 ms for 19,200 pixels
per filter.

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

## 7. 3x3 window and boundary handling

For output pixel `(x, y)` the taps are read in row-major order:

```
(x-1,y-1) (x,y-1) (x+1,y-1)
(x-1,y)   (x,y)   (x+1,y)
(x-1,y+1) (x,y+1) (x+1,y+1)
```

Zero padding is used:

```
if px < 0 or px >= 160 or py < 0 or py >= 120:
    pixel = 0
```

The out-of-bounds pixel still consumes its coefficient slot, but its
contribution is `0 * coefficient = 0`. The same rule is used by the RTL, the
VHDL golden model, and the independent Python reference.

All 160 x 120 output pixels are produced, including the border pixels. The
original source skipped the outer rows/columns; this version does not.

---

## 8. Normalization

Smoothening:

- The nine products are summed with coefficients equal to +1.
- The sum is non-negative and at most `9 * 255 = 2295`.
- Normalization is deterministic integer division by 9:
  `normalized = sum / 9`, truncating toward zero.
- Because the sum is non-negative, truncation is identical to floor.

Sharpening:

- No division is applied.
- The signed accumulator is passed directly to saturation.

---

## 9. Phase 2 innovation: saturation / clipping

After normalization the result is clamped in hardware in the `SATURATE`
state:

```vhdl
if norm_reg < 0 then
    sat_reg <= (others => '0');
elsif norm_reg > 255 then
    sat_reg <= (others => '1');
else
    sat_reg <= unsigned(norm_reg(PIXEL_WIDTH-1 downto 0));
end if;
```

This is real VHDL logic in the datapath, not a testbench-only operation. It
is essential for sharpening, where negative overshoot and values above 255
are common near high-contrast edges. The test image deliberately contains
bright/dark blocks and a checkerboard patch to exercise both clipping
directions.

---

## 10. Testbench and reference model

`tb/tb_Image_filter.vhd` is a generic self-checking testbench. It:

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

The golden model is `ref_convolution` in `src/image_filter_pkg.vhd`. It uses
the same coefficients, zero padding, division by 9 and saturation as the RTL.
An additional, fully independent Python implementation
(`scripts/verify_outputs.py`) re-checks the simulator output files.

Wrappers:

- `tb/tb_small.vhd` — 8x6 image, quick waveform debugging.
- `tb/tb_qqvga.vhd` — 160x120 image, full 19,200-pixel verification.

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

The script analyzes the sources with VHDL-2008, runs `tb_small` and
`tb_qqvga`, writes logs to `results/`, and exits non-zero on failure.

### Option B: ModelSim / QuestaSim

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run_sim.ps1
```

This requires a working ModelSim/QuestaSim license. If no license is
available, `vsim` cannot run; the GHDL flow above is the fallback.

### Manual GHDL commands

From the repository root:

```powershell
New-Item -ItemType Directory -Force sim\ghdlwork
ghdl -a --std=08 --workdir=sim\ghdlwork `
  src\image_filter_pkg.vhd src\RAM_64Kx8.vhd src\ROM_32x9.vhd `
  src\MAC.vhd src\Image_filter.vhd `
  tb\tb_pkg.vhd tb\tb_Image_filter.vhd tb\tb_small.vhd tb\tb_qqvga.vhd

Push-Location sim
ghdl -e --std=08 --workdir=ghdlwork tb_qqvga
ghdl -r --std=08 --workdir=ghdlwork tb_qqvga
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
```

PGM files can be opened with most image viewers (GIMP, IrfanView, etc.).

---

## 12. Verification status

This section records what was actually executed in this workspace.

### VERIFIED BY STATIC ANALYSIS / COMPILATION

- All VHDL sources compile cleanly with ModelSim `vcom` 2020.4:
  `Errors: 0, Warnings: 0`.
- VHDL-2008 analysis with GHDL 6.0.0 succeeds.
- Entity/architecture consistency, port widths, signed/unsigned conversions,
  RAM/ROM addressing, FSM transitions, zero padding, normalization and
  saturation were reviewed against the reference model.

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
```

Independent Python reference check:

```
PASS output_small_smooth.hex: 0 mismatches out of 48
PASS output_small_sharp.hex:  0 mismatches out of 48
PASS output_smooth.hex:       0 mismatches out of 19200
PASS output_sharp.hex:        0 mismatches out of 19200
INDEPENDENT REFERENCE CHECK: PASS
```

Generated artifacts (from the actual simulation):

- `results/output_smooth.hex`, `results/output_sharp.hex`
- `results/output_small_smooth.hex`, `results/output_small_sharp.hex`
- `results/tb_small_log.txt`, `results/tb_qqvga_log.txt`
- `results/input_qqvga.pgm`, `results/output_smooth.pgm`,
  `results/output_sharp.pgm`

### ModelSim note

ModelSim `vcom` compiled the design successfully, but `vsim` could not check
out a license in this environment (`Unable to checkout a license`). Therefore
the ModelSim simulation itself was **not** executed. The GHDL results above
are the actual simulation evidence for this project.

---

## 13. Original issues fixed

1. **MAC signal/width problems** — the MAC was rewritten with explicit
   unsigned pixels, signed coefficients, an 18-bit signed product and a
   24-bit signed accumulator.
2. **Uninitialized RAM/ROM** — RAM is initialized to zero; ROM is fully
   initialized with the coefficient banks.
3. **Image loading** — a dedicated `load_enable` / `load_address` /
   `load_data` interface loads pixels from a hex file.
4. **Real coefficients** — smoothening `1/9` and sharpening
   `0,-1,0,-1,5,-1,0,-1,0` are stored in ROM.
5. **Filter selection** — `filter_select` selects the ROM bank (`0` or `16`)
   and is latched at the start of each operation.
6. **Border handling** — zero padding is applied and all 160x120 pixels are
   processed, unlike the original which skipped the border.
7. **Phase 2 innovation** — hardware saturation/clipping was added after
   normalization.
8. **Verification** — a complete self-checking testbench, golden model,
   independent Python check and actual GHDL simulation were added.
