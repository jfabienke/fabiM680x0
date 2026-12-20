# Base64 Rev C pin extract

Extracted from `jbilander/base64_gateware` (`fpga/base64_icesugarpro.lpf` and `fx68k/constraints/base64.lpf`) and verified ball-by-ball against `Base64_revC_schematic.pdf` / `KiCad/Base64.kicad_pcb` (`jbilander/Base64`) and `iCESugar-Pro-v1.3.pdf` (`wuxx/icesugar-pro`). Comments naming U2–U8 match the seven `SN74CBTD3861` packages. Ball names are ECP5 caBGA256.

Two discrepancies in the earlier TG68k `fpga/base64_icesugarpro.lpf` were caught by the schematic/PCB diff and corrected in [`../../constraints/base64_revc.lpf`](../../constraints/base64_revc.lpf):
1. **`a_md_oe` (U7 `/OE`, `A[17:8]`):** Carrier net `PR47D` routes to SODIMM pin 44, which on `iCESugar-Pro v1.3` connects to ECP5 ball **`P12`** (`fx68k/constraints/base64.lpf`: `cbt_oe_a8_17_n` on `P12`). Ball `M11` (`PR47A`, listed in the older TG68k LPF) is not wired to the SODIMM connector.
2. **Module RGB LED (`D3`, balls `B11`/`A11`/`A12`):** Common-cathode (`R-`/`G-`/`B-` through `R10`/`R11`/`R12` to `GND`), so the LED pads are **active-high** (`1` = lit, `0` = dark).

## Clocks

| Port | Ball | LPF note | Standard in the LPF |
| --- | --- | --- | --- |
| `clk_7m_revc` | C7 | PT27A, `PCLKT0_1`. Buffered 7 MHz on Rev C | `LVCMOS33`, no pull. Frequency constraint 7.2 MHz |
| `clk_12x_revc` | L1 | PL26A, `PCLKT6_1`. ICS570 12× | `LVCMOS33`, no pull |
| `clk_i` | P6 | Module 25 MHz | `LVCMOS33`, pull-up. Frequency constraint 25 MHz |
| `clk_7m_revb` | J1 | Rev B 7 MHz | Unused by a Rev C build |
| `clk_2x_revb` | C7 | Rev B 2×. Same ball as `clk_7m_revc` | Unused by a Rev C build. Do not bind both ports |

The frequency constraint on the 12× clock is attached to the name `clk_12x`, not `clk_12x_revc`:

```
FREQUENCY PORT "clk_12x" 86.000000 MHz ;
```

The locate uses `clk_12x_revc`. A constraint that does not match the port name constrains nothing. A new LPF should use one name in both lines. 86 MHz is the NTSC-side ceiling the shipping design targets (about 85.9 MHz). PAL 12× is 85.125 MHz.

## Socket data, U2 and U3

U2 is D[7:0] plus `d_lo_oe`. U3 is D[15:8] plus `d_hi_oe`. Data pins have pull-ups.

| Port | Ball | Note |
| --- | --- | --- |
| `d_lo_oe` | K3 | PL20D |
| `d[0]` | K4 | PL29A |
| `d[1]` | J3 | PL20C |
| `d[2]` | J4 | PL17C |
| `d[3]` | H3 | PL14D |
| `d[4]` | G3 | PL14C |
| `d[5]` | G4 | PL11B |
| `d[6]` | F3 | PL5D |
| `d[7]` | F4 | PL8C |
| `d_hi_oe` | E3 | PL5C |
| `d[8]` | E4 | PT9A |
| `d[9]` | C3 | PL2C |
| `d[10]` | D4 | PT9B |
| `d[11]` | C4 | PT11A |
| `d[12]` | D5 | PT13B |
| `d[13]` | C5 | PT15A |
| `d[14]` | D6 | PT20B |
| `d[15]` | C6 | PT22A |

Standard: `LVTTL33`. Pull-up on `d[15:0]`. No pull noted on the `/OE` ports.

## Socket address and strobes, U4, U7, U8

| Port | Ball | Note |
| --- | --- | --- |
| `a_hi_oe` | C8 | PT35A. U4 |
| `rw` | D9 | PT40A |
| `lds` | C9 | PT38B |
| `uds` | D10 | PT47A |
| `as` | C10 | PT44B |
| `a[23]` | D11 | PT51A |
| `a[22]` | C11 | PT49B |
| `a[21]` | D12 | PT58A |
| `a[20]` | C12 | PT58D |
| `a[19]` | D13 | PT62A |
| `a[18]` | C13 | PT62D |
| `a_md_oe` | P12 | PR47D, SODIMM 44. U7 (TG68k LPF had `M11`, which is unbonded `PR47A`) |
| `a[17]` | P11 | PR47C |
| `a[16]` | N12 | PR44D |
| `a[15]` | B3 | PT4B |
| `a[14]` | A3 | PT6A |
| `a[13]` | B4 | PT11B |
| `a[12]` | A4 | PT6B |
| `a[11]` | P13 | PR41A |
| `a[10]` | N13 | PR38A |
| `a[9]` | J14 | PR20C |
| `a[8]` | J13 | PR17C |
| `a_lo_oe` | B5 | PT15B. U8 |
| `a[7]` | A8 | PT29B |
| `a[6]` | B8 | PT35B |
| `a[5]` | A7 | PT29A |
| `a[4]` | B7 | PT27B |
| `a[3]` | A6 | PT18B |
| `a[2]` | B6 | PT22B |
| `a[1]` | A5 | PT18A |

There is no A0. The 68000 socket does not have one. Byte selection is `/UDS` and `/LDS`.

Standard: `LVTTL33`. The LPF does not put pull-ups on the address pins.

## Control, U5 and U6

The LPF marks U5 and U6 `/OE` as tied low on the carrier. The FPGA cannot open those switches. Isolation is tri-state at the ball.

| Port | Ball | Note |
| --- | --- | --- |
| `bgack` | E12 | PT58B. Pull-up |
| `bg` | E13 | PT62B |
| `br` | E14 | PR5C. Pull-up |
| `dtack` | F13 | PR8C. Pull-up |
| `vma` | F14 | PR5D |
| `e` | G13 | PR11B |
| `vpa` | G14 | PR14C. Pull-up |
| `halt` | H13 | PR17B. Pull-up |
| `reset` | H14 | PR14D. Pull-up |
| `berr` | K13 | PR29A. Pull-up |
| `ipl[2]` | K14 | PR20D. Pull-up |
| `ipl[1]` | L13 | PR29C. Pull-up |
| `ipl[0]` | L14 | PR32C. Pull-up |
| `fc[0]` | M13 | PR35C |
| `fc[1]` | M12 | PR44C |
| `fc[2]` | P14 | PR38B |
| `cfgout` | B2 | PL2B |
| `cfgin` | B1 | PL2A. Pull-up |
| `clk_7m_revb` | J1 | Not used on Rev C |

`clk_2x_revb` is also listed on C7 in the LPF, for Rev B builds. See clocks above.

## Module peripherals

| Port | Ball | Note |
| --- | --- | --- |
| `txd` | B9 | iCELink UART |
| `rxd` | A9 | iCELink UART |
| `led_red` | B11 | PT49A (`D3` common-cathode RGB, active high) |
| `led_green` | A11 | PT53A (`D3` common-cathode RGB, active high) |
| `led_blue` | A12 | PT53B (`D3` common-cathode RGB, active high) |
| `spisdcard_clk` | J12 | PR17D. Fast slew |
| `spisdcard_mosi` | H12 | PR17A. Pull-up, fast slew |
| `spisdcard_cs_n` | G12 | PR11A. Pull-up, fast slew |
| `spisdcard_miso` | K12 | PR29B. Pull-up, fast slew |

The 4-bit SDIO locations are comments in the LPF, not active locates:

| Commented port | Ball |
| --- | --- |
| `sd_d0` | K12 |
| `sd_d1` | L12 |
| `sd_d2` | F12 |
| `sd_d3` | G12 |
| `sd_cmd` | H12 |
| `sd_clk` | J12 |

K12, H12, G12, and J12 are already the SPI pins. A 4-bit SDIO design reassigns those balls. It does not add a second controller beside SPI.

## SDRAM

All `LVCMOS33`, `DRIVE=4`, `SLEWRATE=FAST`, no pull. Clock ball R15.

| Port | Ball |
| --- | --- |
| `sdram_clk` | R15 |
| `sdram_a[0]` | H15 |
| `sdram_a[1]` | B13 |
| `sdram_a[2]` | B12 |
| `sdram_a[3]` | J16 |
| `sdram_a[4]` | J15 |
| `sdram_a[5]` | R12 |
| `sdram_a[6]` | K16 |
| `sdram_a[7]` | R13 |
| `sdram_a[8]` | T13 |
| `sdram_a[9]` | K15 |
| `sdram_a[10]` | A13 |
| `sdram_a[11]` | R14 |
| `sdram_a[12]` | T14 |
| `sdram_dq[0]` | F16 |
| `sdram_dq[1]` | E15 |
| `sdram_dq[2]` | F15 |
| `sdram_dq[3]` | D14 |
| `sdram_dq[4]` | E16 |
| `sdram_dq[5]` | C15 |
| `sdram_dq[6]` | D16 |
| `sdram_dq[7]` | B15 |
| `sdram_dq[8]` | R16 |
| `sdram_dq[9]` | P16 |
| `sdram_dq[10]` | P15 |
| `sdram_dq[11]` | N16 |
| `sdram_dq[12]` | N14 |
| `sdram_dq[13]` | M16 |
| `sdram_dq[14]` | M15 |
| `sdram_dq[15]` | L15 |
| `sdram_we_n` | A15 |
| `sdram_ras_n` | B16 |
| `sdram_cas_n` | G16 |
| `sdram_cs_n` | A14 |
| `sdram_cke` | L16 |
| `sdram_ba[0]` | G15 |
| `sdram_ba[1]` | B14 |
| `sdram_dqm[0]` | C16 |
| `sdram_dqm[1]` | T15 |

39 SDRAM ports: 13 address, 16 data, 2 bank, 2 DQM, clock, CKE, `/CS`, `/RAS`, `/CAS`, `/WE`. That matches the module. It does not match a 32-bit SDRAM.

## Multicyle constraints in the same file

The LPF ends with `MULTICYCLE` exceptions for `project/cpuwrapper/tg68/*` and its register-file EBR, 4 cycles. Those exceptions belong to the TG68k netlist. A new CPU that inherits the LPF unchanged will have neither the exception nor the paths it describes. Delete them in the new project. Do not "fix" a 68EC030 timing report by leaving a 4-cycle multicycle on cells that do not exist.

## Pin budget

Counted from this extract, Rev C ports that a bitstream actually binds:

| Group | Ports |
| --- | --- |
| Data and data `/OE` | 18 |
| Address A[23:1], strobes, address `/OE` | 23 + 5 `/OE` = 28 |
| Control, FC, autoconfig | 16, plus the Rev B clock port left unbound |
| Clocks (7 MHz, 12×, 25 MHz) | 3 |
| UART, LEDs | 5 |
| SPI SD | 4 |
| SDRAM | 39 |

The socket-facing group is the 60 68000 signals plus `/OE` and autoconfig, not 95 data-path pins. Spare SODIMM I/O exists. Assigning it to HDMI is a carrier respin, not a leftover in this LPF.
