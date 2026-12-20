# Design specification: fabim68k on Base64 Rev C

Status: Base64 Rev C architectural specification (implemented by the canonical `reply-tag` RTL in [`rtl/`](../rtl/cpu/cpu68ec030.v) and [`platforms/base64/`](../platforms/base64/fabim68k_top.v); see [architecture-and-status.md](architecture-and-status.md) for measured silicon and ECP5 numbers; physical Amiga 500 hardware bring-up remains pending).

The target is a 68EC030-class CPU on the existing Base64 Rev C carrier, talking to an Amiga 68000 socket through the carrier's FET switches, with Fast RAM in the windows the shipping gateware already advertises. The first bitstream that matters is one that cold-boots Kickstart the way `jbilander/base64_gateware` already does. A pipelined core, an FPU, and a display path are later projects on the same die, and the die cannot host all of them at once.

## 1. Hardware this spec is written against

| Item | Value |
| --- | --- |
| Carrier | Base64 Rev C, DIP-64, 200-pin SODIMM for the module |
| Module | iCESugar-pro v1.3 |
| FPGA | LFE5U-25F-6BG256C. One DSP row, one EBR row. See [06-fpga-budget.md](06-fpga-budget.md) |
| SDRAM | IS42S16160B, 32 MB, 16-bit. Speed grade is a marking on the chip, not a constant in this spec |
| Flash | W25Q256JV, 32 MB, configuration and optional ROM image |
| Clock, 7 MHz | Socket pin 15, buffered by U9 `74LVC1G17`, FPGA ball C7 (`PCLKT0_1`) |
| Clock, 12× | U1 ICS570BLFT, FPGA ball L1 (`PCLKT6_1`). PAL 85.125 MHz, NTSC about 85.9 MHz |
| Level translation | U2–U8, seven `SN74CBTD3861`. Already on the board |
| Local 3.3 V | U10 TLV75533, from the socket 5 V rail |

Pin sites for the socket, the clocks, and the SDRAM are extracted in [`refs/base64-revc-pins.md`](refs/base64-revc-pins.md) from the shipping `base64_icesugarpro.lpf`. That file is the pin list. This document does not invent a second one.

Programming the module while it is seated in a powered Amiga ties USB 5 V to the Amiga 5 V rail. The upstream gateware README forbids that. Program with the module out of the socket, or use a data-only USB cable. See [02-hardware.md](02-hardware.md).

## 2. What ships first

The baseline is a strict 68EC030 persona, the shipping memory map, and a motherboard bridge that is a pass-through for Chip RAM, Ranger RAM, the CIAs, and the custom chips.

| Item | Baseline |
| --- | --- |
| Advertised CPU | 68EC030. `CACR`, `CAAR`, `VBR`, `SFC`, `DFC`. Trap `ITT0`/`ITT1`/`DTT0`/`DTT1`, `PCR`, and PMMU operations |
| Exception frames | 68030 format words. A 14-byte 68000 frame mode is a separate switch, tested on its own, for titles that inspect the frame |
| Integer ISA | 68000 plus 68020 integer instructions that the 68030 implements, including `MOVEP`. `CALLM`/`RTM` are not implemented |
| Caches | Write-through, no write allocate. Chip, Ranger, CIA, and custom-chip space uncached and unbuffered |
| Bus | 16-bit socket. 32-bit CPU cycles to motherboard space split into beats. Odd byte and odd word split on that socket. `TAS` to motherboard space trapped |
| Reset | FPGA is the reset source and holds `/RESET` and `/HALT` through the power-up hold, as the shipping gateware does |
| Overlay | Until software clears CIA-A PRA `$BFE001` bit 0, reads of `$000000`–`$07FFFF` fetch the Kickstart image, not Chip RAM |
| Fast RAM | `$200000`–`$9FFFFF` up to 8 MB, Zorro II autoconfig. `$08000000` 16 MB, added by `AddMemList` from a `DiagArea` |
| Autoconfig | Manufacturer 5194. Product 13 Zorro II RAM, product 14 ROM/`DiagArea`, product 11 SD card. Chain `cfgin → fastmem → turbomem → SD → cfgout` |
| SD card | SPI on the module slot, SF2000-compatible autoconfig window, unmodified `sfsd.device` |
| Filesystem mask | `$001FFFFE`. DMA into the Zorro II window is not visible while the FET switches are open |
| Clock domain for bring-up | The existing ~85 MHz ICS570 output, or slower. A higher ratio is a later measurement, not a requirement of the first boot |
| FPU, GPU, HDMI, coprocessors | Out of the baseline. See section 8 |

`$08000000` is CPU-local Fast RAM. It is not a Zorro III slot. Do not rename it.

## 3. Clocking

Two clocks enter the FPGA, and they have different jobs.

- C7 is the buffered 7.09 MHz (NTSC 7.16 MHz). The phase counter samples this pin. `/DTACK`, `/VPA`, `/BERR`, `/BR`, `/BGACK`, and `/IPL[2:0]` are synchronized in this domain. They are outputs of Gary, Agnus, or another master. Locking a PLL does not make them synchronous.
- L1 is the ICS570 12× output, phase-aligned to the host clock by the 570B feedback pin, with about 300 ps skew as published by the carrier README. An on-chip EHXPLLL, if used, locks to L1. `CLKI_DIV` must keep the phase-detector frequency at or above 10 MHz. L1 at 85 MHz divided by 2 or by 4 satisfies that. The PLL input minimum is 8 MHz. The raw 7 MHz pin does not.

The shipping TG68k gateware does not use the 12× clock. It generates a fast internal clock from the module's 25 MHz crystal on P6 and marks 7 MHz edges with strobes. Either scheme can bring the board up. A new core that claims to be phase-locked to the motherboard uses C7 as the sampling clock and L1 as the PLL reference. It does not treat P6 as a substitute for either.

PAL and NTSC are both in scope. The timing constraint on the shipping design targets the NTSC 12× rate, about 85.9 MHz, because that is the faster of the two. A design that only closes at 85.125 MHz is not done.

Do not specify 141.88 MHz or 212.81 MHz as operating points. The −6 grade is the slowest commercial ECP5 in this package. The shipping fx68k build meets 85.9 MHz by about +0.06 ns on a good placement, and placement variance is larger than that slack. The SDRAM speed grade on a given module has to be read off the package before any controller clock above the shipping domain is a requirement. IS42S16160B-7 is 143 MHz CL=3. CL=2 at 106 MHz is a different grade.

PLL ratios that are legal on paper, and not part of this baseline:

| Mode | VCO | CPU | SDRAM | Why it is deferred |
| --- | --- | --- | --- | --- |
| 12×, 1:1 | not required for bring-up | 85.13 MHz PAL | same domain | This is the bring-up clock |
| 20×, 1:1 | 567.5 MHz | 141.88 MHz | 141.88 MHz CL=3 | At the −7 SDRAM ceiling. Needs a timing report and a confirmed speed grade |
| 30×, 2:1 | 638.4 MHz | 212.81 MHz | 106.41 MHz | CPU period is 4.70 ns on −6. SDRAM bandwidth does not support 720p60 plus a writer |
| 30×, 3:2 | 425.6 MHz | 212.81 MHz | 141.88 MHz | Same CPU problem. The mid-edge phase gate spends a 2.35 ns window that PLL error will eat |

VCO numbers assume a 7.09379 MHz PAL reference and an integer divider that keeps the phase detector in range. They are arithmetic, not measured lock.

## 4. Memory map

The full decode is in [03-memory-map.md](03-memory-map.md). The rules that the rest of the design depends on:

- CPU reads and writes of `$000000`–`$1FFFFF` (Chip RAM, subject to overlay), `$C00000`–`$D7FFFF` (Ranger/slow RAM), `$BFD000`/`$BFE001` and their mirrors, and `$DFF000`–`$DFF1FF` (custom chips, plus the usual incomplete-decode mirrors) execute on the motherboard bus.
- There is no SDRAM mirror of Chip RAM. Agnus, the blitter, the copper, and Paula DMA write Chip RAM on the chip bus, on the far side of the motherboard's buffers. The FPGA cannot see those writes. A local mirror is incoherent on the first DMA cycle.
- There is no shadow of `VHPOSR` or any other custom-chip or CIA register. `VHPOSR` is a live beam counter. CIA interrupt-control reads have side effects. Those regions bypass the store queue and any posted-write FIFO.
- Zorro II Fast RAM at `$200000` and CPU Fast RAM at `$08000000` are the shipping windows. MapROM, if added, occupies leftover physical SDRAM and remaps `$F80000` (and `$E00000` when that image is the one in use). It does not steal the `AddMemList` window.
- `$E80000` is autoconfig. The board waits on J2 `/CFGIN`. A shunt to GND is the normal configuration when no earlier autoconfig device is present.
- Address bits above A23 are ignored for motherboard cycles. Software with garbage in A31–A24 still expects 24-bit wrapping onto the socket.

Physical SDRAM is 32 MB at local `$00000000`–`$01FFFFFF`. The shipping advertisement uses 8 MB plus 16 MB. The rest is available for a Kickstart shadow, a diagnostic image, and later a framebuffer. Those uses are assigned when the feature is designed, inside the leftover pages, and written into [03-memory-map.md](03-memory-map.md) at that time. They are not pre-allocated on top of the 24 MB.

## 5. Motherboard bridge

Specified in [04-bus-bridge.md](04-bus-bridge.md). The obligations, in the order they fail a boot:

1. Hold `/RESET` and `/HALT` through power-up. Release them together. The shipping fx68k gateware still needs one extra reset on cold start, for a reason that repository records as unknown. Do not claim the overlay alone removes that retry. Measure it.
2. While OVL is set, the first eight bytes fetched at `$000000` are the initial SSP and PC from the shadowed Kickstart, or from motherboard ROM if no shadow is enabled.
3. Even 68000 states start on the rising edge of the 7 MHz clock. Odd states start on the falling edge. A 32-bit transfer to the socket is two 16-bit beats, upper word then lower word, before the CPU-side ack.
4. Autovectored interrupt acknowledge: FC = `111`, the interrupt level on A[3:1], wait for `/VPA`, assert `/VMA` in the E window, vector through `$60`–`$7C`. Without this, the first vertical blank or CIA timer interrupt locks the machine.
5. E is generated locally. A CIA access (`/VPA` in S4, FC not an interrupt acknowledge) waits for the defined E phase before `/VMA`, and latches data at the end of E high. The 68000 duty is 6 clocks low, 4 clocks high, at CLK/10.
6. `/BR` → `/BG` → `/BGACK`. While an external master owns the bus, `pin_oe` is deasserted and the CBT switches are open. The CPU may continue from caches and local SDRAM. Cycles to motherboard space stall.
7. Agnus chip-bus contention is not `/BR`. Do not model it as a Zorro grant.
8. Asynchronous inputs are synchronized with two flip-flops before they affect state. The synchronizer clock is the clock that samples them against the 7 MHz edge, not an unrelated PLL output.

The FET switches have no DIR pin. `/OE` is per bank, and several banks on Rev C have `/OE` tied in the carrier. Output enables in the FPGA still have to tri-state data when the socket is driving a read, and tri-state the whole bus on `/BGACK`. Direction-controlled `74LVC8T245` parts are not the Rev C design. A `74LVC1G07` for `/RESET` and `/HALT` is a candidate only if a measurement shows the existing open-drain path biasing a CBTD3861 substrate. That measurement is not in hand.

## 6. CPU

Specified in [05-cpu-persona.md](05-cpu-persona.md).

The architectural choices worth keeping from the earlier pipeline draft, as requirements on whatever microarchitecture is written:

- Write-through, no-write-allocate L1. Copyback plus Agnus DMA corrupts chipset state the moment a line is dirty.
- Instruction-cache invalidation by epoch, so `CACR.CI` does not scrub 512 sets. The same event invalidates the branch target buffer, the return stack, and any loop buffer.
- Self-modifying-code snoop at store commit, not at posted-write drain. A packer branches to the code it just wrote while the last stores are still in a store queue.
- A live-value table that picks a register-file bank is not an operand bypass. Results in DF, EX, and WB forward into ID and AG in the same cycle a following instruction needs them.
- Address-register operations do not update CCR. Logical, move, multiply, and divide update N and Z, clear V and C, and leave X. Shifts and rotates write X and C. `ROXL` and `ROXR` rotate through X and are not a 32-bit rotate. `ADDX`, `SUBX`, `NEGX`, and the BCD operations have their own carry rules. These are a table in the persona document, checked against a 68030 test suite, before a DSP rotator is trusted.
- `TAS` to motherboard space traps. `MOVEP` executes. It is still live in Amiga peripheral code.

Persona probe is part of bring-up. AmigaOS looks at which `MOVEC` control bits stick and then loads a CPU library. A core that implements a 68040 transparent-translation register in a 68030 persona will be identified as the wrong chip.

A 7-stage folding pipeline is a legal way to meet this persona. It is not a requirement of the first boot. A smaller core that passes the same bus and instruction tests is a valid step 4. The shipping fx68k and TG68k builds are the reference behavior for the socket, not the microarchitecture to copy.

## 7. Boot and storage

Kickstart is fetched from motherboard ROM until a shadow is implemented. A shadow, when added, is a copy into leftover SDRAM, mapped at `$F80000` and overlaid at `$000000` while OVL is set. Warm reboot may keep that copy only if SDRAM refresh continues through the reset clamp. The shipping gateware does not implement MapROM. Adding it is a feature with its own test, not a precondition of the first boot.

Do not run a writable Amiga filesystem on the W25Q256JV. A 4 KB sector erase stalls the CPU for tens to hundreds of milliseconds, and the part has no wear leveling for root or bitmap blocks. The writable volume is the microSD card, through the existing product-11 window.

The module's QSPI pins go through `USRMCLK` after configuration. A shadow DMA, when written, clocks the flash at a rate the W25Q256JV timing table allows (133 MHz Quad I/O on the JW/JV family, less on older FV silicon, and less again if the board has not been timed at that rate). The shipping practical range is well below that. A boot-time number is a measurement of that DMA, not a budget.

## 8. Out of scope until the baseline boots

These were in the rejected full-SoC draft. They are not deleted as ideas. They are deleted as sign-off requirements, and each one has a gate.

| Idea | Gate before it is designed again |
| --- | --- |
| On-chip FPU, CpID 1 | Baseline boots. `FSAVE`/`FRESTORE` idle frame matches the 68882 frame AmigaOS `SetPatch` checks. IEEE add, sub, mul, div, and sqrt have a stated ulp bound. Transcendentals are labeled with their actual accuracy. The 8 multipliers come from the single DSP row and are not also a GPU |
| 720p HDMI | Baseline boots. A differential pin pair list on a left or right bank that the carrier actually routes. TMDS at 742.5 Mbit/s through a SODIMM is an experiment, not a constraint named `LVCMOS33D`. Scanout bandwidth fits the SDRAM clock that has been measured |
| Tile GPU, CpID 2 | FPU and GPU do not each have a private DSP row. Sharing the 28 multipliers over time is the only topology this die has. Tile height divides the display height |
| Crypto, inflate, SID/OPL, Mode-7, neural MAC | An EBR budget written after the caches are placed. A Deflate window is 32 KB, which is 16 `DP16KD`, and this part has 56 total. Library throughput is bounded by the SDRAM port, not by the issue rate of a datapath |
| 141 MHz or 212 MHz | A `nextpnr-ecp5` or Diamond timing report on this design, at that constraint, with the SDRAM speed grade recorded |

`syn_maxfan` is a Diamond attribute. nextpnr will not honor it. Replication of a stall or hit signal is written in the source.

## 9. Verification

A claim that the bridge or the CPU works cites one of these, and not a cycle-count estimate:

- A bus functional model covering S-states, beat splitting, E and `/VPA`/`/VMA`, autovector IACK, `/BR`/`/BG`/`/BGACK`, OVL fetch, and a serialized `$DFF000` read that is not answered from a shadow.
- Instruction tests against a 68030 (or a 68000 subset, for the frame-mode switch) with flag-exact results, including `ROXL`/`ROXR`, `ADDX`/`SUBX`, and BCD.
- On hardware: the shipping `cfgdump` path. One or more resets as measured, `boot_ok`, both Fast RAM ranges visible to expansion.library, and an interrupt that returns.
- For any clock above the shipping domain: the timing report, the SDRAM marking, and a memory test at that clock.

The fx68k repository's build checks are the right shape for a Diamond flow and are recorded in [07-bring-up.md](07-bring-up.md): a missing `$readmemh` file fails silently, and a collapsed slice count is the symptom.

## 10. Document map

| Topic | Document |
| --- | --- |
| Carrier, clocks, programming hazard | [02-hardware.md](02-hardware.md) |
| Address map | [03-memory-map.md](03-memory-map.md) |
| Bus cycles | [04-bus-bridge.md](04-bus-bridge.md) |
| Persona and pipeline obligations | [05-cpu-persona.md](05-cpu-persona.md) |
| Die resources and counting rules | [06-fpga-budget.md](06-fpga-budget.md) |
| Order of work | [07-bring-up.md](07-bring-up.md) |
| Retired claims | [08-rejected-claims.md](08-rejected-claims.md) |
| Pin extract and bibliography | [`refs/`](refs/README.md) |
