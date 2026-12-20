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
# Check build integrity, resource limits and CI timing floors.
bash toolchains/yosys-nextpnr/build_base64.sh

# Also require the full Rev C clock targets. Expect this to fail on the preview.
bash toolchains/yosys-nextpnr/build_base64.sh --require-hw-qualified

# Explicit synthesis-only mode (when nextpnr-ecp5/ecppack are intentionally omitted):
bash toolchains/yosys-nextpnr/build_base64.sh --synth-only
```

Generated artifacts under `build/ecp5/`:
- `fabim68k_top.json` — Yosys ECP5-25F gate-level netlist (inline ABC9 cuts, equivalence checked)
- `fabim68k_top.config` — Project Trellis text configuration
- `fabim68k_top.bit` — Compressed ECP5-25F bitstream (`ecppack --compress`, LFE5U-25F sync + IDCODE verified locally; **not published in CI while `hardware_qualified == false`**)
- `build_report.json` — Machine-readable report separating **`build_passed`**, **`resource_budget_passed`** (`<= 18,950` COMB, `<= 6,000` FF, `<= 32` EBR, `<= 5` DSP), **`ci_timing_floor_passed`**, and **`hardware_qualified`** (`bus_clk >= 85.90 MHz` and `core_clk >= 42.95 MHz`)
- `ecp5_floorplan.html` — Self-contained interactive SVG tile utilization floorplan

## Expected LFE5U-25F Utilization (`reply-tag`, ABC9 cuts)

| Resource | Used (`reply-tag`) | Project Budget | LFE5U-25F Capacity | Utilization |
|---|---:|---:|---:|---:|
| LUT4 / COMB | `18,635` (Linux CI) | `<= 18,950` | `24,288` | `~76.7%` |
| Flip-Flops | `4,334` | `<= 6,000` | `24,288` | `17.8%` |
| EBR (`DP16KD`) | `31` | `<= 32` | `56` | `55.4%` |
| DSP (`MULT18X18D`) | `5` | `<= 5` | `28` | `17.9%` |

The [v0.1.0 Linux CI run](https://github.com/jfabienke/fabiM680x0/actions/runs/50690495028) with seed 5 produced 97.72 MHz bus and 31.62 MHz CPU using the pinned suite. The preview requires at least 85.90 MHz bus and 28 MHz CPU in CI. The Rev C timing check requires all reported clocks to pass, including the 42.95 MHz CPU clock. The report field `hardware_qualified` records this timing check only. Physical Amiga validation remains pending.

The [historical paired estimate](../../docs/architecture-and-status.md) combines fabiFPGA and nextpnr results on an earlier mapping. Compare the individual nextpnr clocks from this build separately.
