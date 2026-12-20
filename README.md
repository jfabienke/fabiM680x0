# fabiM680x0

**Developer preview · v0.1.0**

fabiM680x0 is a 68EC030-class integer softcore with 8 KB instruction and data caches, hardware snooping for self-modifying code, and platform wrappers for the Amiga 500 Base64 Rev C and Alveo U50C. It implements a [subset of the instruction set](docs/architecture-and-status.md) without an MMU or FPU.

**Start with simulation.** This release provides source and testbenches for developers. The Base64 design still needs timing closure at 42.95 MHz CPU and 85.90 MHz bus, followed by testing on a physical Amiga 500. No FPGA programming image is included in the release.

The U50C `reply-tag` reference passed all seven bare-metal workloads in three consecutive runs at 195 MHz. It achieved 108.91 DMIPS and 1,598 iterations/s on the [project’s CoreMark-class workload](benchmarks/README.md). These measurements use local UltraRAM. The Base64 wrapper uses SDRAM and has separate [timing and resource results](toolchains/yosys-nextpnr/README.md).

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

## Quick Start

Run `make check` with GNU Make, Python 3.10+, Icarus Verilog and a host C compiler. It requires no FPGA board or device database. The synthesis and routing targets require [additional tools](toolchains/yosys-nextpnr/README.md).

```sh
# 1. Run full local verification: docs link check + build-gate unit tests + 9 RTL sims + host digests
make check

# 2. Synthesize & validate the full Base64 Rev C ECP5-25F top-level with Yosys
make synth-ecp5

# 3. Generate an experimental ECP5 build and HTML floorplan locally
make build-ecp5

# 4. Synthesize & verify UltraScale+ (Alveo U50C) macro counts
make synth-u50c

# 5. Cross-compile all seven payloads with m68k-elf-gcc and binutils
make bench-m68k

# Alternatively, use the Ubuntu 24.04 cross-toolchain from CI
make bench-m68k M68K_PREFIX=m68k-linux-gnu- M68K_GCC=m68k-linux-gnu-gcc-14
```

[Linux CI](.github/workflows/ci.yml) runs simulations, builds the workloads, runs the ISA torture binary in RTL, routes the ECP5 design and checks U50C synthesis. Download the ECP5 diagnostics artifact to inspect `build_report.json` and `ecp5_floorplan.html`. A successful CI run checks the resource budget and timing floors. The report lists the stricter board timing result separately.

## Provenance & Licensing

Dual-licensed under **Apache-2.0** ([`LICENSE-APACHE`](LICENSE-APACHE)) or **MIT** ([`LICENSE-MIT`](LICENSE-MIT)) at your option. See [`NOTICE`](NOTICE).

The repository includes project-authored test ROMs. It excludes Kickstart, Workbench, external device databases and proprietary FPGA tool outputs.

## Further Reading

- [`docs/architecture-and-status.md`](docs/architecture-and-status.md) — Architecture summary, silicon/ECP5 numbers, and comparative benchmarks
- [`docs/verification.md`](docs/verification.md) — Simulation suites, 512 cache-race matrix, 184k WinUAE rounds, and `3 × 7/7` silicon proof
- [`docs/00-index.md`](docs/00-index.md) — Full Base64 Rev C hardware & Amiga bus specification corpus
