# Motherboard bus bridge

The bridge is the part that makes an Amiga accept the FPGA as a 68000. The shipping gateware already does this with fx68k and with TG68k. A new core replaces that bridge only by matching its external behavior. Internal pipelining is invisible to Gary and Agnus. A missing IACK cycle is not.

This document is the requirement, implemented in [`../rtl/memory/amiga_addr_decode.v`](../rtl/memory/amiga_addr_decode.v) and [`../platforms/base64/m68k_bus_bridge.v`](../platforms/base64/m68k_bus_bridge.v) and verified against [`../sim/tb_m68k_bus_bridge.sv`](../sim/tb_m68k_bus_bridge.sv). For a detailed comparison with the upstream `TG68k` and `fx68k` 6× bridges and the empirical hardware fixes incorporated from `base64_top.sv`, see [`refs/base64-bridge-comparison.md`](refs/base64-bridge-comparison.md).

## Signals

Socket side, after the CBTD3861 banks. Active-low names follow the 68000 convention.

| Direction from the FPGA | Signals |
| --- | --- |
| Output, tri-stated on grant | A[23:1], FC[2:0], `/AS`, `/UDS`, `/LDS`, R/W, `/VMA`, E, `/BG` |
| Bidirectional, tri-stated on read and on grant | D[15:0] |
| Open-drain, released high | `/RESET`, `/HALT` |
| Input, synchronized | `/DTACK`, `/VPA`, `/BERR`, `/BR`, `/BGACK`, `/IPL[2:0]` |
| Input, level | `/CFGIN` |
| Output | `/CFGOUT`, per-bank `/OE` where the carrier routes them |

E is an output of a 68000. The bridge generates it. It does not sample an E pin from the motherboard.

`/IPL`, `/DTACK`, `/VPA`, `/BERR`, and `/BR` are produced by logic with its own delay. Two flip-flops synchronize each of them. The synchronizer clock is the clock used to decide the next 68000 state relative to C7. A third flop is warranted only if the first silicon shows metastability failures, not in advance as a substitute for a placement constraint.

## Phase

The 68000 bus is defined against its CLK pin. On this carrier CLK is the host 7 MHz, observed at C7.

- Even states S0, S2, S4, S6 begin on the rising edge.
- Odd states S1, S3, S5, S7 begin on the falling edge.
- A minimum cycle is four clocks: S0 through S7, with `/DTACK` sampled in S4. Wait states insert pairs of clocks while `/DTACK` is high.
- A 32-bit CPU transfer to a 16-bit motherboard address is beat 0 at address, upper 16 bits, then beat 1 at address+2, lower 16 bits. `/UDS` and `/LDS` follow the byte enables of each beat. The CPU-side ack pulses after beat 1 completes.
- A word at an odd address, or a byte, is one beat with the matching `/UDS` or `/LDS`. A 68020-legal word at address 1 in Fast RAM that misses to the motherboard becomes two byte beats. The socket has no A0.

Staggering the launch of addresses, data, and strobes across successive phases is allowed and is the preferred way to limit ground bounce on DIP pins 16 and 53. The stagger has to land `/AS` where Gary expects it relative to the 7 MHz edge. A stagger that moves `/AS` into the wrong half-clock is a broken cycle, not a signal-integrity fix.

## Reset and overlay

The FPGA is the reset source. It drives `/RESET` and `/HALT` low through the power-up hold so the motherboard comes out of reset with a CPU already present. Both pins release together. A double bus fault retries, up to the shipping limit of 15 attempts.

On release, the first CPU cycles are read cycles at `$000000` and `$000004` with FC indicating supervisor program or supervisor data, and with OVL still set. The decoder returns the Kickstart SSP and PC. See [03-memory-map.md](03-memory-map.md).

The shipping fx68k gateware consistently takes one extra reset after the power-up hold. The upstream README records the cause as unknown. A new bridge copies the retry. Removing the retry requires a measurement that names the cause. OVL handling is necessary and may not be sufficient.

`/HALT` asserted alone by the motherboard is a retry of the current bus cycle, as on a 68000. The bridge implements that or documents that it resets instead. Silent ignore is not an option.

## Interrupt acknowledge

This cycle is why the machine locks up on the first vertical blank if it is missing.

1. Synchronized `/IPL[2:0]` is lower than the current mask. The CPU starts an interrupt exception.
2. The bridge starts a bus cycle with FC[2:0] = `111`.
3. A[3:1] carries the acknowledged level. A[23:4] are high for an autovector cycle.
4. Gary responds by asserting `/VPA`, not `/DTACK`.
5. The bridge asserts `/VMA` in the E window defined for a 6800-style cycle, and completes the cycle at the end of E high.
6. The vector is `$60 + 4×level` through `$7C`. Level 2 and level 6 are CIA. Level 3 is the vertical blank / blitter / copper group. The bridge does not invent vectors.

A spurious interrupt (level sampled as 0 by the time IACK starts) follows the 68000 rule and takes vector `$60`. Do not hang waiting for a `/VPA` that Gary will not assert for a level it is no longer requesting.

## CIA and 6800 cycles

E is CLK/10, 6 clocks low, 4 clocks high, free-running. On a non-IACK cycle where `/VPA` is asserted in S4:

- Wait until the defined point in the E low period, then assert `/VMA`.
- Latch read data at the end of E high.
- Negate `/VMA` with the end of the cycle.

The 8520s are the devices that need this. A CIA cycle answered with `/DTACK` timing will mis-sample. A CIA cycle absorbed by a posted-write FIFO will fire the wrong register a dozen instructions late.

## Bus grant

1. Synchronized `/BR` asserts.
2. The bridge finishes the current motherboard cycle, tri-states socket outputs, opens any `/OE` it controls, and asserts `/BG`.
3. It waits for `/BGACK`, then negates `/BG`.
4. It stays off the socket until `/BGACK` negates.
5. The CPU may run from instruction cache, data cache, and local SDRAM during the grant. A CPU access to motherboard space waits.

Passive mode, from the shipping gateware: if `/BR` is still held about 1.5 ms after the power-up hold, the board tri-states and opens the switches for good. That path exists so an SF2000 on the side expansion can own the bus. It is implemented upstream and was not tested on hardware there. Keep the hook. Do not claim it tested.

Agnus holding the chip bus is not this protocol. Modeling chip-RAM slowdown as `/BR` will grant the socket away at the wrong time.

## Cache and buffer policy at the bridge

| Space | Policy |
| --- | --- |
| Chip RAM, Ranger RAM | Motherboard cycle. No cache allocate. No store-buffer merge |
| CIA, custom chips, autoconfig | Motherboard cycle. Serialized. Bypass store queue and write FIFO. No prefetch |
| Zorro II Fast RAM, `$08000000` Fast RAM | Local SDRAM. Write-through cache allowed |
| Kickstart ROM | Motherboard ROM cycle, cacheable as instructions once the line is known to be ROM. A write to ROM space is a motherboard cycle and invalidates any cached line |
| Interrupt acknowledge, `/VPA` cycles | Never cached, never buffered |

Write-through means a write to a cached Fast RAM line updates SDRAM as well as the line. It does not mean a write to `$DFF096` updates a local copy.

## Self-modifying code, from the bridge's side

The bridge does not own the I-cache. It does own the moment a store becomes visible in memory. The snoop fires at that commit, with the physical line address, while the store is still in the CPU's store queue if the queue has not drained. Draining into SDRAM and snooping the FIFO output is late: `LoadSeg` and packers branch to the code they just wrote.

On that snoop, and on `CACR.CI`:

- the I-cache line is invalidated (epoch write is acceptable)
- the branch target buffer invalidates any entry whose target falls in that line
- the return stack is invalidated if it can hold a target in that line
- the loop buffer is invalidated

Invalidating only the I-cache leaves a predicted return into decrypted code.

## What the bridge test has to cover

A simulation against a 68000 bus functional model, before any Amiga is powered:

| Case | Pass condition |
| --- | --- |
| Reset release | `/RESET` and `/HALT` rise together. First cycle is a supervisor read of `$000000` |
| OVL set | That read returns the ROM image, not the SDRAM power-up value |
| OVL clear | A write to `$BFE001` that clears bit 0, then a read of `$000000`, reaches the motherboard |
| Word and long to Chip RAM | Correct `/UDS` `/LDS` sequence, upper word first, address+2 on beat 1 |
| Odd word to motherboard space | Two byte cycles |
| CIA | `/VPA` produces `/VMA` in the E window. Data latched at end of E high |
| IACK level 3 | FC = `111`, A[3:1] = 3, `/VMA` after `/VPA`, vector `$6C` |
| `/BR` during a Fast RAM burst | Socket stays tri-stated. SDRAM burst may finish. `/BG` asserts. `/BGACK` holds the grant |
| `$DFF006` read | Cycle appears on the socket. No local register answers it |
| Back-to-back custom writes | Each write is its own socket cycle, in program order |

Hardware pass, after the simulation is green: `cfgdump` shows products 13, 14, and 11, both Fast RAM ranges are visible, and a vertical-blank interrupt handler returns. The cold-start reset count is recorded, not assumed to be one.
