# Building fabiM680x0 with Yosys + nextpnr-ecp5 (OSS CAD Suite)

`fabiM680x0` builds and verifies cleanly with independently available open-source tools — no proprietary vendor software or external device databases are required inside this repository.

## Pinned CI Toolchain

Reproducible Linux CI ([`.github/workflows/ci.yml`](../../.github/workflows/ci.yml)) pins:

- **OSS CAD Suite:** `2026-12-20` (`oss-cad-suite-linux-x64-20261220.tgz`, SHA-256 verified via [`../versions.env`](../versions.env)), bundling `yosys`, `nextpnr-ecp5`, `ecppack`, and `iverilog`.
- **68030 Cross-Compiler:** Ubuntu 24.04 `gcc-14-m68k-linux-gnu` + `binutils-m68k-linux-gnu` (or any `m68k-elf-gcc` on `PATH`).

## Build Steps

From the repository root:

```sh
# Full fail-closed build: LPF -> Yosys -> nextpnr-ecp5 (router2) -> ecppack -> report + HTML floorplan
# Exits non-zero if any required tool or output artifact is missing or any gate fails.
bash toolchains/yosys-nextpnr/build_base64.sh

# Explicit synthesis-only mode (when nextpnr-ecp5/ecppack are intentionally omitted):
bash toolchains/yosys-nextpnr/build_base64.sh --synth-only
```

Generated artifacts under `build/ecp5/`:
- `fabim68k_top.json` — Yosys ECP5-25F gate-level netlist (`ecp5_cuts.abc`, ABC9 equivalence checked)
- `fabim68k_top.config` — Project Trellis text configuration
- `fabim68k_top.bit` — Compressed ECP5-25F bitstream (`ecppack --compress`, LFE5U-25F sync + IDCODE verified locally; **not published in CI while `hardware_qualified == false`**)
- `build_report.json` — Machine-readable report separating **`build_passed`**, **`resource_budget_passed`** (`<= 18,950` COMB, `<= 6,000` FF, `<= 32` EBR, `<= 5` DSP), **`ci_timing_floor_passed`**, and **`hardware_qualified`** (`bus_clk >= 85.90 MHz` and `core_clk >= 42.95 MHz`)
- `ecp5_floorplan.html` — Self-contained interactive SVG tile utilization floorplan

## Expected LFE5U-25F Utilization (`reply-tag`, ABC9 cuts)

| Resource | Used (`reply-tag`) | Project Budget | LFE5U-25F Capacity | Utilization |
|---|---:|---:|---:|---:|
| LUT4 / COMB | `~18,617` | `<= 18,950` | `24,288` | `~76.7%` |
| Flip-Flops | `4,334` | `<= 6,000` | `24,288` | `17.8%` |
| EBR (`DP16KD`) | `31` | `<= 32` | `56` | `55.4%` |
| DSP (`MULT18X18D`) | `5` | `<= 5` | `28` | `17.9%` |

> **Timing & Hardware Note:** The Base64 Rev C board targets `85.90 MHz` `bus_clk` / `42.95 MHz` `core_clk`. Current `reply-tag` timing closes cleanly at `~29.6 – 30.5 MHz` CPU (`93+ MHz` bus); closing full `42.95 MHz` Rev C timing and physical Amiga 500 hardware compatibility testing remain pending (see [`../../docs/architecture-and-status.md`](../../docs/architecture-and-status.md)).
