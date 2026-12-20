# fabiM680x0

An open-source, performance-oriented **Motorola 68EC030-class softcore processor** (`fabim68k`) with tightly coupled **8 KB instruction + 8 KB data caches**, hardware self-modifying-code snooping, and full platform wrappers for the **Amiga 500 Base64 Rev C** (Lattice ECP5-25F) and **Alveo U50C** (UltraScale+).

> **Live Silicon Proof (`reply-tag`):** Verified **`3 × 7/7` bare-metal workloads PASS at `195.0 MHz`** on Alveo U50C (`108.91 DMIPS`, `0.5585 DMIPS/MHz`, `1,598 CoreMark it/s`, `5.94 fps` raytracer).
> **Base64 Rev C (ECP5-25F):** `18,335 – 18,677` LUT4 (`76.9%`), `4,334` FF (`17.8%`), `31` EBR (`55.4%`), `5` DSP (`17.9%`), `29.581 MHz` paired STA (`0` routing overuse). **Physical Amiga 500 hardware bring-up and full `42.95 MHz` Rev C timing closure remain pending.**

## Repository Layout

```text
fabiM680x0/
├── rtl/
│   ├── cpu/              # Canonical reply-tag 68EC030 CPU, ALU, 5-DSP mul/div, EBR RF & decode ROMs
│   ├── cache/            # 8 KB I$ + 8 KB write-through/no-write-alloc D$ + hardware SMC snooping
│   └── memory/           # Amiga address decoder, CL=3 16-bit SDRAM controller, 128 KB URAM Fast RAM
├── platforms/
│   ├── base64/           # Amiga 500 Base64 Rev C + iCESugar-Pro (ECP5-25F) top, bus bridge, Zorro II, SPI SD
│   ├── u50c/             # Alveo U50C silicon validation wrapper & 4 KB loadable Boot ROM
│   ├── gowin/            # Planned Gowin GW2A / GW5A platform target
│   └── mister/           # Planned Intel Cyclone V / MiSTer DE10-Nano target
├── sim/                  # Self-contained Icarus Verilog testbenches (boot, cache, 512 races, U50C BIST)
├── benchmarks/           # 7 clean-room bare-metal 68030 C workloads + verified golden signatures
├── constraints/          # Base64 Rev C 115-ball LPF files + automated port/ball consistency checker
├── toolchains/
│   ├── yosys-nextpnr/    # Independent public OSS CAD Suite build scripts (yosys + nextpnr-ecp5 + ecppack)
│   └── fabifpga/         # fabiFPGA multi-backend synthesis & P&R scripts
└── docs/                 # Hardware design corpus, pin references, verification & performance status
```

## Quick Start (No Proprietary Tools Required)

```sh
# 1. Run full local verification: docs link check + build-gate unit tests + 9 RTL sims + host digests
make check

# 2. Synthesize & validate the full Base64 Rev C ECP5-25F top-level with Yosys
make synth-ecp5

# 3. Full fail-closed ECP5 P&R + bitstream + HTML floorplan (requires nextpnr-ecp5 & ecppack)
make build-ecp5

# 4. Synthesize & verify UltraScale+ (Alveo U50C) macro counts
make synth-u50c

# 5. Cross-compile all 7 bare-metal 68030 payloads (requires m68k-elf-gcc or gcc-m68k-linux-gnu)
make bench-m68k
```

Automated Linux CI ([`.github/workflows/ci.yml`](.github/workflows/ci.yml)) runs all five stages on pinned OSS CAD Suite (`2026-12-20`, SHA-256 verified) and publishes ECP5 routing/bitstream/floorplan and U50C synthesis artifacts on every push and pull request.

## Provenance & Licensing

Dual-licensed under **Apache-2.0** ([`LICENSE-APACHE`](LICENSE-APACHE)) or **MIT** ([`LICENSE-MIT`](LICENSE-MIT)) at your option. See [`NOTICE`](NOTICE).

This repository contains **zero** external FPGA vendor/device databases, **zero** proprietary tool outputs, and **zero** copyrighted ROM images.

## Further Reading

- [`docs/architecture-and-status.md`](docs/architecture-and-status.md) — Architecture summary, silicon/ECP5 numbers, and comparative benchmarks
- [`docs/verification.md`](docs/verification.md) — Simulation suites, 512 cache-race matrix, 184k WinUAE rounds, and `3 × 7/7` silicon proof
- [`docs/00-index.md`](docs/00-index.md) — Full Base64 Rev C hardware & Amiga bus specification corpus
