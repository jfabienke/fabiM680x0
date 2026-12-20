# CPU persona

The advertised processor is a 68EC030. That is the 68030 programming model without a paged MMU. It is the model AmigaOS can probe without being lied to, and it is the model whose control registers fit in this design.

A core that mixes 68020 frames, 68030 `CACR` bits, and 68040 transparent-translation registers will fail `MOVEC` probe code and load the wrong CPU library. Pick this persona and trap everything else.

## Identification

| Item | Value |
| --- | --- |
| Name | 68EC030 |
| `MOVEC` implemented | `CACR`, `CAAR`, `VBR`, `SFC`, `DFC`, `USP` |
| `MOVEC` trapped | `ITT0`, `ITT1`, `DTT0`, `DTT1`, `PCR`, `MMUSR`, `TC`, `SRP`, `CRP`, `TT` registers of any later chip |
| PMMU instructions | `PMOVE`, `PFLUSH`, `PTEST`, `PLOAD` take the unimplemented-instruction or unimplemented-control exception a 68EC030 takes. They do not silently succeed |
| F-line | CpID 1 is unimplemented in the baseline. An F-line with a coprocessor ID takes the F-line emulator exception. No silent no-op |
| `CALLM` / `RTM` | Unimplemented, as on the 68030 |
| `MOVEP` | Implemented |
| `TAS` | Implemented in local Fast RAM. Trapped, or executed as a motherboard read-modify-write that the bridge actually locks, in motherboard space. A `TAS` that the bridge splits into an ordinary read and a later write is a bug |

Stack frames are 68030 format words. Format `$0` and format `$2` are the ones AmigaOS exception handlers see on this persona. Format `$A` and `$B` are not generated. A 14-byte 68000 frame mode is a compile-time or boot-time switch for WHDLoad slaves and games that inspect the frame. It is off in the default bitstream. Turning it on does not change `CACR` behavior.

`AttnFlags` and any CPU-library identification are consequences of the bits that stick. Do not patch them from the FPGA side.

## Cache control

`CACR` bit positions are the 68030 positions:

| Bits | Field | Baseline behavior |
| --- | --- | --- |
| 0 | EI | Enable instruction cache |
| 1 | FI | Freeze instruction cache |
| 2 | CEI | Clear entry. Address in `CAAR` |
| 3 | CI | Clear instruction cache. Epoch increment, plus predictor invalidation |
| 4 | IBE | Instruction burst enable. Honored if the SDRAM controller can burst |
| 8 | ED | Enable data cache |
| 9 | FD | Freeze data cache |
| 10 | CED | Clear data-cache entry |
| 11 | CD | Clear data cache |
| 12 | DBE | Data burst enable |
| 13 | WA | Write allocate. Ignored. Policy is no write allocate, always |

Reserved bits read as written or as zero, and the choice is tested. They do not alias onto 68040 fields.

Write policy is write-through, no write allocate, for every cacheable region. Copyback is out of scope for as long as the CPU shares a machine with Agnus. A dirty line and a DMA write the CPU cannot see are the failure mode.

Burst fill is a performance feature. Correctness does not depend on it. `IBE` and `DBE` may read as supported and still fill one longword at a time in the first cached bitstream.

## Instruction-cache coherency

Amiga software writes code and jumps to it. Imploder, PowerPacker, and `dos.library/LoadSeg` do this. They do not always call `CacheClearU` before the jump. The hardware treats a store to an instruction-cacheable page as a coherent event.

At store commit, not at the drain of a posted-write FIFO:

- Invalidate the I-cache line (an epoch write of 0 into that set's way, or a global epoch increment if the store is a flush).
- Invalidate BTB entries whose target lies in that line.
- Invalidate the return stack if any entry can point at that line.
- Invalidate the loop buffer.

`CACR.CI` increments a generation count so every set misses on the next fetch, without a 512-cycle scrub. A background scrub may reclaim generation numbers. It is not on the flush path.

The loop buffer, the BTB, and the return stack are predictors. They are not caches with their own coherence protocol. When in doubt, invalidate the predictor. A stale return into a just-decrypted buffer is worse than a one-cycle refetch.

## Pipeline obligations

These apply to any pipeline depth, including a 7-stage one. They are how the persona stays a 68030 from the outside.

### Bypass

A register-file structure that remembers which bank holds the latest write does not forward a result that has not reached the register file. ALU, load, and address-register results still in DF, EX, or WB are muxed into the ID and AG operand inputs in the cycle the following instruction needs them.

`MOVE.L (A0)+, A0` writes A0 from the load, not from the pre-increment. That priority is architectural. The bypass has to preserve it.

### Flags

Address-register destinations do not update X, N, Z, V, or C. That covers `MOVEA`, `ADDA`, `SUBA`, `LEA`, `ADDQ`/`SUBQ` to an address register, and `CMPA` is the exception that does update N and Z and clears V and C. `CMPA` is a compare, not an address-register arithmetic result.

| Operation class | X | N | Z | V | C |
| --- | --- | --- | --- | --- | --- |
| `MOVE`, `MOVEQ`, logical (`AND`/`OR`/`EOR`/`NOT`), `CLR`, `TST` | unchanged | result | result | 0 | 0 |
| `ADD`, `SUB`, `NEG`, `CMP` to data registers | per the 68030 arithmetic rules | result | result | overflow | carry or borrow |
| `ADDX`, `SUBX`, `NEGX` | per the 68030 rules, including Z sticky-clear behavior | result | sticky | overflow | carry or borrow |
| `ABCD`, `SBCD`, `NBCD` | per the 68030 BCD rules | undefined on 68000, defined on 68020+ as the manual states | sticky | undefined or per manual | decimal carry |
| `MULU`/`MULS`, `DIVU`/`DIVS` | unchanged | result | result | 0, or 1 on divide overflow | 0 |
| `ASL`/`ASR`/`LSL`/`LSR`/`ROL`/`ROR`/`ROXL`/`ROXR` | per the 68030 shift/rotate table | result | result | 0 | per the table |
| Address-register arithmetic, `LEA`, `MOVEA` | unchanged | unchanged | unchanged | unchanged | unchanged |

`ROXL` and `ROXR` rotate a 33-bit, 17-bit, or 9-bit quantity: the operand plus X. A 32-bit rotate that ORs the two halves of a doubled word produces the wrong result and the wrong X. A DSP multiplier used as a rotator is acceptable for `LSL`, `LSR`, `ROL`, and `ROR`, where a one-hot multiplicand has disjoint partial products. It is not acceptable for `ROXL` or `ROXR` unless the X bit has its own tap and the flag table above is what the tests check.

BCD and `ADDX` Z-sticky behavior are the instructions most often wrong in a from-scratch ALU. They are in the first instruction-test list, not the last.

### Unaligned access

In local Fast RAM a 68030 may read a word or long at an odd address. The cache and SDRAM path splits that access. On the motherboard socket the same address is two byte cycles. The split is the bridge's job for motherboard space and the cache path's job for Fast RAM. Both exist.

### Exceptions

- Format words match MC68030UM.
- `VBR` relocates the vector table. Reset still fetches SSP and PC through the overlay at `$000000`, because reset clears `VBR`.
- Interrupt acknowledge is a bus cycle, specified in [04-bus-bridge.md](04-bus-bridge.md), not an internal vector ROM.
- Trace, privilege violation, illegal, and line-A / line-F use the vectors the manual assigns.

## What the earlier pipeline draft may still contribute

Kept as design input, not as a commitment to those module names:

- Predecode bits stored beside the instruction word are a legal way to shorten fetch. A wrong length tag is a functional bug, so the slow path (tag says "not fast") has to produce the architectural length. 68020/030 length depends on the mode and on extension words.
- A small microcode ROM for `MOVEM`, `DIVUL.L`/`DIVSL.L`, `CAS`/`CAS2`, and memory bitfields is appropriate. Those operations are rare and wide.
- Dual-issue, an 8-read register file, and a 68040 MMU walker are rejected on area and on persona grounds.
- A data-cache access split across an address stage and a data stage, using `DP16KD` `REGMODE=OUTREG`, is a legal timing structure. The hit signal still has to be a real path in the timing report. Replicating it is a source change. `syn_maxfan` will not do it under nextpnr.

None of these structures are required for the first bitstream that boots Kickstart. A correct 68EC030 at the shipping clock, with no cache, is a valid intermediate point. Caches land when the coherency rules in this document are tested.

## Tests that define "done"

Against a 68030 reference, flag-exact:

- The flag table above, including `ADDX` Z sticky, `NBCD`, `ROXL.B/W/L`, and `ASR` of a negative value.
- `MOVE.L (A0)+, A0` and `MOVE.L D0, (A7)+` followed by a read of that stack slot.
- `MOVEM` to and from an odd address in Fast RAM, and to motherboard space.
- A store of an instruction word, then a branch to it, with the store still not drained if the machine has a store queue. The fetched instruction is the stored one.
- `CACR.CI` then a fetch of a line that was cached. The fetch misses.
- `MOVEC` of `ITT0` takes the exception. `MOVEC` of `CACR` reads back the bits this document defines.
- `TAS` in motherboard space does not tear.
- Exception frame format word is `$0` or `$2` as the manual requires for that exception, and the return address is the one the manual requires.

A DSP rotator that passes `ROL` and fails `ROXL` is not done.
