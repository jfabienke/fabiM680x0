# Building fabiM680x0 with fabiFPGA

`fabiFPGA` is developed on an independent repository and release lifecycle and consumes pinned releases of `fabiM680x0` as multi-architecture P&R regression fixtures (ADR-0008).

**Zero vendor or device databases (`.fabidev`, segbits, or chipdbs) are stored in this repository.** Provide your locally generated `.fabidev` path via environment variables when invoking `fabiFPGA`.

## Targets

1. **Lattice ECP5-25F (`fabim68k_top`, Base64 Rev C):**
   ```sh
   FABIFPGA_ECP5_DB=/path/to/lfe5u25f_cabga256_s6.fabidev \
   FABIFPGA_BIN=/path/to/fabifpga \
   bash toolchains/fabifpga/build_ecp5_fabifpga.sh
   ```
   Reference baseline (`reply-tag`, Seed 5): `29.581 MHz` paired STA, `0` overuse, `18,335` LUT4, `4,334` FF, `31` EBR, `5` DSP.

2. **AMD/Xilinx Alveo U50C (`mxrt_personality`, UltraScale+):**
   ```sh
   mkdir -p build/u50c
   yosys -s toolchains/fabifpga/synth_u50c.ys
   ```
   Reference baseline (`reply-tag`, Seed 2): `156.25 MHz` STA, `100%` certified `INT` PIPs, `0` Row-0 lines, verified **`3 × 7/7` bare-metal workloads PASS at `195.0 MHz` (`108.91 DMIPS`)** on live Alveo U50C silicon.
