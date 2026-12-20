# 68000 bus notes for the bridge

Condensed from MC68000UM for the cycles [`../docs/04-bus-bridge.md`](../docs/04-bus-bridge.md) requires. The manual is the authority for timing numbers. This note is the checklist of which cycles exist.

## Pinout facts used by the design

DIP-64. Signals the bridge drives or samples:

- A1–A23. No A0. Byte lanes are `/UDS` (pin 7) and `/LDS` (pin 8).
- D0–D15.
- `/AS`, R/W, `/DTACK`, `/BERR`.
- `/BR`, `/BG`, `/BGACK`.
- `/IPL0`, `/IPL1`, `/IPL2`.
- FC0, FC1, FC2.
- E, `/VPA`, `/VMA`.
- `/RESET`, `/HALT`. Open-drain. Both asserted is reset. `/HALT` alone is a bus retry.
- CLK on pin 15. VCC on 14 and 49. GND on 16 and 53.

Two ground pins are why a simultaneous launch of address, data, and strobes through the DIP is an inductive event. Staggering those launches is legitimate. Moving `/AS` relative to the 7 MHz edge by a half clock is not.

## Function codes

| FC[2:0] | Cycle |
| --- | --- |
| 001 | User data |
| 010 | User program |
| 101 | Supervisor data |
| 110 | Supervisor program |
| 111 | Interrupt acknowledge |
| 011, 000, 100 | Reserved. CPU space on later chips. Not generated as IACK |

IACK is FC = `111`, not a data cycle with a flag on the side. A[3:1] is the level being acknowledged. A[23:4] are driven high on an autovector cycle. Gary answers with `/VPA`. The vector is internal: `$60 + 4 × level`.

| Level | Vector | Amiga source, typical |
| --- | --- | --- |
| 1 | `$64` | External / soft |
| 2 | `$68` | CIA |
| 3 | `$6C` | Vertical blank, blitter, copper |
| 4 | `$70` | Audio, disk |
| 5 | `$74` | Disk sync / serial |
| 6 | `$78` | CIA (the other one) |
| 7 | `$7C` | External, non-maskable |
| spurious | `$60` | Level gone by the time IACK samples it |

## Asynchronous cycle

States alternate on rising and falling CLK.

- S0 rising: idle, address and FC may be presented.
- S1 falling: address out.
- S2 rising: `/AS` and the data strobes assert. R/W is already valid.
- S3 falling: data setup window begins for a write.
- S4 rising: sample `/DTACK`. If negated, insert wait states.
- S5 falling: data is latched on a read in the following edge's setup.
- S6 rising: strobes negate.
- S7 falling: address and data hold, then the next S0.

A 32-bit CPU transaction on this socket is two of these cycles, word-aligned, upper word at the even address first, then the lower word at address+2. `/UDS` and `/LDS` are both asserted for a word. A byte asserts one of them.

`/BERR` sampled with `/DTACK` timing ends the cycle in a bus-error exception. `/HALT` with `/BERR` is a retry. The bridge either implements both or documents the reset it performs instead.

## E clock and `/VPA`

E = CLK/10, free-running, 6 clocks low and 4 clocks high. It is a 68000 output. The bridge generates it. It does not sample it.

When `/VPA` is asserted during S4 and the cycle is not IACK:

- The processor waits for a defined point in E low, asserts `/VMA`, and completes at the end of E high.
- CIA accesses on the Amiga use this. Answering them with a normal `/DTACK` cycle mis-samples the 8520.

IACK with `/VPA` is the autovector case above. It also uses `/VMA` and E. It is not the same state as a CIA cycle, because FC and A[3:1] are different and the data bus is not the vector source.

## Reset and overlay

On reset release the 68000 fetches the supervisor stack pointer from `$000000` and the program counter from `$000004`, supervisor data and supervisor program respectively. Those addresses must contain the ROM image.

On the Amiga, CIA-A port A bit 0 (OVL), at `$BFE001`, selects that overlay. It is set coming out of reset. ROM startup clears it after copying vectors. The decoder's job is to honor the bit. The bridge's job is to make the CIA write that clears it a real CIA write, so the bit in the decoder and the bit in the 8520 do not diverge.

Reset clears `VBR` on a 68010/020/030. A relocated vector table does not affect the reset fetch.

## What a 68000 does not do

These show up in software and have to be answered by the persona document rather than by the bus:

- No 32-bit address on the socket. A31–A24 are a decoder concern. Motherboard cycles wrap at 24 bits.
- No `CACR`. Cache control is the 68EC030 side. The socket never sees it.
- `TAS` is a read-modify-write that holds the bus. Gary on many Amigas does not complete `TAS` to chip RAM the way a 68000 textbook cycle would. Trapping `TAS` in motherboard space is the accelerator-compatible behavior. Splitting it into a read and a write is not.
- `MOVEP` is a series of byte cycles on this socket. It still has to happen. Amiga peripheral code uses it.

## Grant

`/BR` requests the bus. The CPU finishes its current cycle, tri-states, asserts `/BG`. The master asserts `/BGACK` and then drives. The CPU stays off the bus until `/BGACK` negates.

On this carrier the CBT switches open while the master owns the bus, so the master cannot see on-module SDRAM. That is a property of the shipping gateware and of the switch wiring, not of the 68000 protocol. A master that addresses the Zorro II Fast RAM window will not get `/DTACK` from the FPGA. Filesystems use `Mask` `$001FFFFE` so DMA stays in Chip RAM.

Agnus holding the chip bus does not assert `/BR`. It stalls `/DTACK` on chip-RAM cycles, or it runs internal cycles the socket does not see. Treating that as a grant tri-states the CPU in the middle of a chip-RAM access the CPU was having.
