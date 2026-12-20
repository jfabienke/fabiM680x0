# fabim68k documentation

Design corpus for a 68EC030-class accelerator on the [Base64 Rev C](https://github.com/jbilander/Base64) carrier and a Muse Lab iCESugar-pro module (Lattice LFE5U-25F-6BG256C).

The baseline is the machine that carrier can host and that the shipping gateware already boots. It is not the rejected full-SoC specification reviewed in this repository's design history. That specification assigned DSP and EBR rows this part does not have, over-allocated the 32 MB SDRAM, and treated hand-computed slack as a timing sign-off.

## Read order

| Doc | What it decides |
| --- | --- |
| [01-design.md](01-design.md) | The specification. Persona, map, bus, clocks, bring-up order, and what is out of scope. |
| [02-hardware.md](02-hardware.md) | Carrier facts: clocks, FET switches, socket pins, programming hazard. |
| [03-memory-map.md](03-memory-map.md) | Addresses the existing software expects, and the physical pages underneath them. |
| [04-bus-bridge.md](04-bus-bridge.md) | Motherboard cycle rules, including overlay, IACK, and the regions that must not be cached or shadowed. |
| [05-cpu-persona.md](05-cpu-persona.md) | 68EC030 programming model, flag rules, and the pipeline obligations that follow from them. |
| [06-fpga-budget.md](06-fpga-budget.md) | What the LFE5U-25F actually contains, and how to count it. |
| [07-bring-up.md](07-bring-up.md) | Order of work and the checks that gate the next step. |
| [08-rejected-claims.md](08-rejected-claims.md) | Claims from the earlier full-SoC draft, and why they are not requirements. |

Reference extracts and source pointers live in [`refs/`](refs/README.md).

## Status

These numbered documents form the original Base64 Rev C hardware and bus specification. The canonical `reply-tag` RTL, 115-ball pin constraints, nine open-source simulation suites, bare-metal benchmarks, U50C `195 MHz` silicon proof, and ECP5 synthesis/P&R scripts now live in this repository; see [architecture-and-status.md](architecture-and-status.md) and [verification.md](verification.md) for current measured numbers. Physical Amiga 500 hardware bring-up and full `42.95 MHz` Base64 Rev C timing closure remain pending.

## Sources

Hardware and the shipping gateware are other people's work. Cite them. Do not treat a paraphrase here as a substitute for the upstream file.

- Jörgen Bilander, [Base64](https://github.com/jbilander/Base64), Rev C. Schematic `Base64_revC_schematic.pdf`. License CC-BY-SA-4.0.
- Alastair M. Robinson, [base64_gateware](https://github.com/jbilander/base64_gateware). TG68k path and `fpga/base64_icesugarpro.lpf`.
- fx68k path in the same repository: Jorge Cwik's core, Frédéric Requin's rework, Amiga boot fixes in that tree. See `fx68k/README.md`.
- Muse Lab, [iCESugar-pro](https://github.com/wuxx/icesugar-pro). Module schematic and pin tables.
- Lattice, FPGA-DS-02012 (ECP5 family data sheet), FPGA-TN-02200 (sysCLOCK), FPGA-TN-02204 (memory), FPGA-TN-02205 (sysDSP), FPGA-TN-02032 (sysI/O).
- Project Trellis device database for LFE5U-25F.
- Motorola MC68000UM, MC68030UM, MC68881/68882UM.
