# Building fabiM680x0 with Yosys + nextpnr-ecp5 (OSS CAD Suite)

`fabiM680x0` is fully buildable and verifiable with independently available open-source tools — no proprietary vendor software or external device databases are required inside this repository.

## Prerequisites

- **Yosys** (`>= 0.45`, verified on `Yosys 0.71+post`)
- **nextpnr-ecp5** + **Project Trellis** (`ecppack`) — e.g. via [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build)
- **Python 3** (for `constraints/check_lpf.py`)

## Build Steps

From the repository root:

```sh
# Synthesis + P&R + Bitstream (defaults to seed 5 and related 2:1 clock LPF)
bash toolchains/yosys-nextpnr/build_base64.sh

# Or run synthesis only:
mkdir -p build/ecp5
yosys -s toolchains/yosys-nextpnr/synth_ecp5.ys
```

## Expected LFE5U-25F Utilization (`reply-tag`)

| Resource | Used | LFE5U-25F Capacity | Utilization |
|---|---:|---:|---:|
| LUT4 / COMB | `~18,335 – 18,677` | `24,288` | `~76.9%` |
| Flip-Flops | `4,334` | `24,288` | `17.8%` |
| EBR (`DP16KD`) | `31` | `56` | `55.4%` |
| DSP (`MULT18X18D`) | `5` | `28` | `17.9%` |

> **Timing note:** The Base64 Rev C board targets `85.90 MHz` `bus_clk` / `42.95 MHz` `core_clk`. Current `reply-tag` timing closes cleanly at `~29.6 – 30.5 MHz` CPU (`93+ MHz` bus); closing full `42.95 MHz` Rev C board timing remains an active engineering objective (see [`../../docs/architecture-and-status.md`](../../docs/architecture-and-status.md)).
