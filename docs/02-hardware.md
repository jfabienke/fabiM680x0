# Hardware: Base64 Rev C and iCESugar-pro

Facts in this document come from the Base64 Rev C README and schematic, the iCESugar-pro documentation, and `fpga/base64_icesugarpro.lpf` in `jbilander/base64_gateware`. The pin extract is [`../refs/base64-revc-pins.md`](../refs/base64-revc-pins.md). Where this document and the schematic disagree, the schematic wins.

## Carrier

Base64 Rev C is a 4-layer DIP-64 board that plugs into an MC68000 socket and takes an iCESugar-pro v1.3 module in a 200-pin DDR2 SODIMM socket (J1, TE 1473149-4). Layer 2 is a ground plane. Layer 3 is a 5 V plane.

Rev C relative to Rev B, from the carrier README:

- ICS501MLFT replaced by ICS570BLFT, which has a feedback pin and can phase-align its output to the host clock.
- 74AHCT1G17 (5 V) replaced by 74LVC1G17 (3.3 V, 5 V-tolerant input).
- TLV75533 added so the carrier has its own 3.3 V rail from the socket 5 V supply.
- 84 MHz routed to ball L1, `PCLKT6_1`.
- Series termination on clock branches.

| Ref | Part | Role |
| --- | --- | --- |
| U1 | ICS570BLFT | 12× zero-delay multiplier. S0 and S1 floating, CLK/2 fed back. CLK is the 12× output |
| U2–U8 | SN74CBTD3861DGVR | 10-bit FET bus switches. 5 V side toward the motherboard, diode-shifted side toward the FPGA |
| U9 | SN74LVC1G17DBVR | Schmitt buffer on socket pin 15. 5 V-tolerant input, powered from the local 3.3 V rail |
| U10 | TLV75533PDBVR | 3.3 V LDO, 500 mA, from socket 5 V |
| J2 | 3-pin header | Pin 1 `/CFGOUT`, pin 2 `/CFGIN` with a 10 kΩ pull-up, pin 3 GND |

J2 is required. With the pull-up and no shunt, the board waits for a `/CFGIN` that never comes and does not appear in autoconfig. No side expansion: shunt pin 2 to pin 3. An A590 or a Zorro card that should configure first: that card's `/CFGOUT` wires to pin 2.

The clock path is: socket pin 15 → U9 → both C7 and the ICS570 ICLK pin. The 570B CLK output → L1. The carrier README publishes about 300 ps skew between the host 7 MHz and the 84 MHz output. That is the 570B doing its job. It is not a bound on Gary's `/DTACK` delay.

## What the FET switches are, and are not

A CBTD3861 is a set of NMOS pass gates with a Schottky diode in the supply path so that a 5 V rail on the A side is dropped to about 3.3 V on the B side. That is why Rev C can connect an Amiga bus to an ECP5 without a `74LVC8T245`.

Properties that the gateware has to live with:

- There is no DIR pin. A switch that is enabled passes in both directions, including ringing.
- `/OE` is active-low, one per package. The shipping constraint file notes U5 and U6 `/OE` tied low, so those banks are always enabled. Output isolation on those signals is the FPGA tri-stating its pin, not the switch opening.
- Banks that do have FPGA-controlled `/OE` (`d_lo_oe`, `d_hi_oe`, `a_hi_oe`, `a_md_oe`, `a_lo_oe` in the LPF) open when another master owns the bus. The shipping gateware opens the switches for the whole passive-mode decision window so two boards never drive together.
- `/RESET` and `/HALT` are open-drain on a 68000, with pull-ups on the motherboard. The FPGA drives them through a switch bank. A production change to a `74LVC1G07` is justified by a measurement of substrate bias or of a failed release, not by a general preference for direction-controlled transceivers.
- ECP5 absolute maximum on an I/O pin is 3.63 V. The switches are what keep motherboard 5 V off the balls. Bypassing a switch, or enabling a bank while the B side is back-driven above the diode drop, is how that limit gets violated.

Socket signal count is 60, not 95. The 64-pin DIP has two VCC pins (14, 49) and two GND pins (16, 53). The spare SODIMM pins are whatever the LPF does not locate. HDMI was never assigned pins on this carrier. Adding it means a schematic change, differential pairs on a left or right ECP5 bank, and a level plan for DDC and HPD. It is not "11 leftover pins."

## Module

iCESugar-pro v1.3:

- LFE5U-25F-6BG256C.
- 32 MB SDRAM, IS42S16160B, 16-bit, clock ball R15 on the module FPGA. The speed-grade suffix is not in the module schematic. Read it off the package before raising the controller clock.
- 32 MB SPI NOR, W25Q256JV. Configuration bitstream and, later, an optional ROM image. Not a writable Amiga volume.
- 25 MHz crystal on ball P6.
- MicroSD slot. The shipping gateware bit-bangs SPI on J12, H12, G12, K12. The 4-bit SDIO sites are in the LPF as comments and are not the shipping pinout.
- RGB LED on B11, A11, A12.
- iCELink USB-C programmer. The module enumerates as a disk. A `.bit` dropped on that disk is written to SPI flash.

The module's own 5 V pins on the SODIMM are power, not FPGA I/O. Banks on the module are 3.3 V for the SDRAM and the SODIMM GPIO.

## Clocks at the balls

| Net in the shipping LPF | Ball | Function | Constraint in that file |
| --- | --- | --- | --- |
| `clk_7m_revc` | C7 | Buffered 7 MHz, `PCLKT0_1` | 7.2 MHz, `LVCMOS33`, no pull |
| `clk_12x_revc` | L1 | ICS570 12×, `PCLKT6_1` | Named 86 MHz in the frequency line `clk_12x` |
| `clk_i` | P6 | Module 25 MHz | 25 MHz |
| `clk_7m_revb` | J1 | Rev B 7 MHz | Present so one LPF covers both revs |
| `clk_2x_revb` | C7 | Rev B 2× | Same ball as Rev C 7 MHz. A bitstream is built for one rev |

C7 cannot be both the Rev B 2× clock and the Rev C 7 MHz clock in one running design. Fabim68k targets Rev C. The Rev B locations stay in the extract so a port is a deliberate choice.

Inside the FPGA:

- Sample motherboard asynchronous inputs against the 7 MHz edge on C7, after a two-flip-flop synchronizer.
- If an EHXPLLL is used, its reference is L1. Phase-detector minimum is 10 MHz, input minimum is 8 MHz, VCO is 400–800 MHz. L1 divided by 2 is a legal phase-detector frequency. C7 is not a legal PLL input.
- The TG68k tree's current choice — fast clock from P6, strobes from the 7 MHz pin — remains a valid bring-up clock. It is not phase-locked in the sense the 570B output is.

## Programming hazard

From the gateware README, unchanged here because it is a hardware fact:

The module has no protection between its 5 V rail and USB 5 V. Programming over USB while the module is seated ties the host 5 V to the Amiga 5 V rail. Whichever supply is higher back-drives the other. Program with the module out of the SODIMM socket. If USB has to remain connected while the module is installed, use a data-only cable with the 5 V conductor cut.

## Electrical rules for new pins

Inherited from the shipping LPF, and kept until a measurement says otherwise:

- Socket-facing pins: `LVTTL33` as in the LPF, pull-up on inputs that are open-drain or may be undriven (`/DTACK`, `/VPA`, `/BR`, `/BERR`, `/IPL`, `/HALT`, `/RESET`, data).
- SDRAM pins: `LVCMOS33`, `DRIVE=4`, `SLEWRATE=FAST`, no pull, clock forwarded with a hard output register.
- Do not set `DRIVE=8` on socket pins. The shipping design does not, and the DIP ground pins are pins 16 and 53 only.
- Staggering address, data, and strobe launches across 7 MHz phases is a legal way to cut ground bounce. It is a bridge-timing choice, specified in [04-bus-bridge.md](04-bus-bridge.md), not a reason to change the I/O standard.

## What this board cannot see

Agnus DMA, blitter cycles, and copper writes to Chip RAM happen on the chip bus. The 68000 socket sees them only as contention or as data the CPU later reads back through a motherboard cycle. No FPGA pin on this carrier observes those writes. Any design that mirrors Chip RAM into SDRAM is incoherent by construction. That constraint is architectural and it comes from the socket, not from the FPGA.
