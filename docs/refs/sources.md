# Sources

Checked while the design corpus was written, November 2026. Versions move. When a number in `docs/` matters to a bitstream, confirm it against the current upstream file, not against this list.

## Hardware

| Source | Use |
| --- | --- |
| Jörgen Bilander, [github.com/jbilander/Base64](https://github.com/jbilander/Base64) | Carrier README, BOM, clock architecture, Rev C changes. License CC-BY-SA-4.0 |
| `Base64_revC_schematic.pdf` in that repository | Authority for nets, `/OE` ties, and the ICS570 wiring. Not vendored here |
| KiCad sources in `KiCad/` of that repository | Same board, editable form |
| Muse Lab, [github.com/wuxx/icesugar-pro](https://github.com/wuxx/icesugar-pro) | Module schematic, SODIMM pin table, SDRAM and flash part numbers |
| ISSI IS42S16160B datasheet | 32 MB × 16 SDRAM timing. Speed grade is the package marking. −7 is 143 MHz CL=3 |
| Winbond W25Q256JV datasheet | Quad SPI command set and maximum clock. Configuration flash, not a writable volume |
| TI SN74CBTD3861 datasheet | FET switch behavior: no DIR, diode level shift, `/OE` per package |
| TI SN74LVC1G17 datasheet | 5 V-tolerant Schmitt buffer on socket pin 15 |
| ICS570B datasheet | 12× mode with S0/S1 open and CLK/2 feedback. No `/OE` on this part |
| Lattice FPGA-TN-02032 | sysI/O. Absolute maximum 3.63 V. LVCMOS33 frequency characterization |

## Gateware already running on this carrier

| Source | Use |
| --- | --- |
| [github.com/jbilander/base64_gateware](https://github.com/jbilander/base64_gateware) | Alastair M. Robinson's TG68k gateware. Parent README: clock recovery, bus state machine, programming hazard |
| `fpga/base64_icesugarpro.lpf` in that repository | Pin locations used by [base64-revc-pins.md](base64-revc-pins.md). Extracted November 2026 |
| `fx68k/README.md` in that repository | Shipping memory map, autoconfig IDs, reset behavior, Diamond strategy, timing margin on −6 |
| Jorge Cwik, [ijor/fx68k](https://github.com/ijor/fx68k) | Cycle-accurate 68000 the shipping fast path is built on |
| Frédéric Requin, fx68k PR 6 | The size and Fmax rework that shipping path uses |
| Tobias Gubener, TG68k | The other CPU already used on this carrier |
| Open Amiga Hardware Repository | Manufacturer 5194, product IDs 13 and 14 |

The gateware repository does not carry a LICENSE file that this survey could fetch. Treat it as all-rights-reserved apart from what its README credits, and link to it rather than copying RTL into this tree.

## FPGA

| Source | Use |
| --- | --- |
| Lattice FPGA-DS-02012, ECP5 and ECP5-5G Family Data Sheet | LUT, EBR, DSP, PLL, and I/O limits. Section 2 for the row structure: LFE5U-25 has one DSP row and one EBR row |
| Lattice FPGA-TN-02200 | EHXPLLL. fVCO 400–800 MHz, fIN min 8 MHz, fPFD min 10 MHz |
| Lattice FPGA-TN-02204 | sysMEM and distributed RAM. 16×4 pseudo-dual-port slice cost |
| Lattice FPGA-TN-02205 | sysDSP. `MULT18X18D` register modes |
| Project Trellis LFE5U-25F database | Grid 50×72. DSP tiles in row 13. EBR tiles in row 25. [prjtrellis.readthedocs.io](https://prjtrellis.readthedocs.io/en/latest/architecture/tiles.html) |
| YosysHQ nextpnr `ecp5/pack.cc` `pack_dram()` | `TRELLIS_DPR16X4` packs as 4 RAM LUT4s plus `TRELLIS_RAMW` |
| nextpnr ECP5 primitives documentation | Primitive names used in the budget document |

Register-to-register fMAX tables in the family datasheet are often −8 only. This module is −6. Use a timing report on this part, not the −8 column.

## Processor and Amiga

| Source | Use |
| --- | --- |
| Motorola MC68000UM | Bus states, E clock (6 low, 4 high), `/VPA`/`/VMA`, autovector IACK, FC = 111, pinout |
| Motorola MC68020UM | Integer ISA this persona keeps. `CALLM`/`RTM` and format `$A`/`$B` are not the target |
| Motorola MC68030UM | `CACR` bit positions, 68EC030 exception frames, `MOVEC` register set |
| Motorola MC68881/68882UM | FPU programming model, deferred. `FSAVE` idle frame is the `SetPatch` check |
| Amiga Hardware Reference Manual | Chip RAM, CIA addresses, custom-chip base `$DFF000`, autoconfig at `$E80000`, OVL in CIA-A PRA |
| Commodore Amiga ROM Kernel Reference Manual: Libraries | expansion.library autoconfig and `DiagArea` / `AddMemList` |

## Instruction tests, when the CPU exists

| Source | Use |
| --- | --- |
| [SingleStepTests/m68000](https://github.com/SingleStepTests/m68000) | The suite the shipping fx68k path used for flag and bus parity. A 68030 suite is still required for `CACR`, frames, and 32-bit multiply |

## Not sources

The rejected full-SoC draft is not a source. Its claims are recorded in [`../docs/08-rejected-claims.md`](../docs/08-rejected-claims.md) so they are not reused. Module names from that draft are not files in this workspace.
