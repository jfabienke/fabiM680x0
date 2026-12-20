# Shipping gateware

What already runs on Base64 Rev C, so the fabim68k baseline extends it instead of replacing the map. Sources are the READMEs in [jbilander/base64_gateware](https://github.com/jbilander/base64_gateware), fetched November 2026. Behavior below is that repository's report of its own status. Re-read the README before relying on a status line.

## Two designs, one carrier

| Tree | CPU | Clock as described upstream | Status reported upstream |
| --- | --- | --- | --- |
| Parent (`rtl/`, TG68k, Alastair M. Robinson) | TG68k, Tobias Gubener | Does not use the 12× pin. Fast clock from the 25 MHz crystal on P6. Strobes mark 7 MHz edges | Builds with Diamond 3.11. nextpnr struggled with TG68k at the time of that README |
| `fx68k/` | Jorge Cwik's fx68k, via Frédéric Requin's rework, plus three Amiga boot fixes | ICS570 12× as the core clock. Effective 6×, about 42.5 MHz. Phase aligner locks motherboard cycles to the 7 MHz edge | Boots Kickstart 1.3 and later from SD, with both Fast RAM windows, from a cold start |

Fabim68k does not vendor either tree. The 68EC030 persona is new. The socket behavior, the autoconfig IDs, and the RAM windows are inherited from the fx68k README because that is the map existing diagnostic tools and `sfsd.device` expect.

## Memory map, fx68k tree

| Range | What it is |
| --- | --- |
| `$200000`–`$9FFFFF` | Zorro II Fast RAM, up to 8 MB, autoconfig product 13 |
| `$08000000` | 16 MB Fast RAM, added by `AddMemList` from product 14's `DiagArea` |
| autoconfig-assigned | 64 KB turbomem ROM window |
| autoconfig-assigned | 64 KB SD card window, product 11 |

Manufacturer 5194 (OAHR). Products 13 and 14 assigned to Base64. Product 11 reused from the SF2000 so unmodified `sfsd.device` binds. Chain: `cfgin → fastmem → turbomem → SD → cfgout`. J2 must be shunted or daisy-chained.

`$08000000` cannot be an `ERTF_MEMLIST` board. It is outside the Zorro II region. The `DiagArea` has `DAC_CONFIGTIME` set. expansion.library copies it and calls `DiagPoint`. Replacing this with a hard-wired window drops that ROM.

## Reset

The FPGA drives `/RESET` and `/HALT` through the power-up hold. A double bus fault retries, up to 15 times. Boot statistics are four read-only words at offset `$F000` of the turbomem window, printed by `cfgdump`: resets needed, time after the power-up hold, phase slip, `boot_ok`, core halted, passive.

Upstream reports that cold start consistently needs exactly one extra reset, and that the cause is not understood. The fabim68k bridge keeps a retry and records the count. It does not claim the overlay fix removes it.

Passive mode: if `/BR` is still held about 1.5 ms after the power-up hold, outputs tri-state and the CBT switches stay open. Written so an SF2000 on the side expansion can own the bus. Upstream: implemented, not tested on hardware.

## Limitations that are requirements until they are fixed upstream-style

- DMA into the Zorro II window is not supported. Switches are open while another master owns the bus, so the master gets no `/DTACK` for that range. Mountlist `Mask` `$001FFFFE`.
- Timing margin on −6 is thin. The fx68k README cites about +0.06 ns at the 85.9 MHz NTSC constraint on a good placement, with run-to-run variance larger than that. A −7 FPGA would change the margin. The module is −6.
- MapROM is not implemented.
- Path-based placement in Diamond was catastrophic on that design (the microcode address path). The README's strategy list is the starting point for a Diamond build, not a default GUI preset.

## Build failures worth recognizing

From the fx68k README, because they look like hardware bugs:

- `$readmemh` resolves against the synthesis directory. Diamond's Clean deletes `.mem` files from `impl1/`. A missing file constant-folds to zero. The board enumerates and serves zeros. `CG371` in the log must be 0.
- A parameter indexing past the end of a counter once produced a 29-slice bitstream that held `/RESET` low. Slice count and EBR count are the checks. That design is about 5,000 slices and 21 of 56 EBRs when it has actually been built.

## Programming

Bitstreams are dropped on the iCELink virtual disk. The module is out of the Amiga when USB is attached. USB 5 V and Amiga 5 V are unprotected against each other on the module. A data-only cable is the alternative if USB must stay attached while seated. Details in the parent README and in [`02-hardware.md`](../02-hardware.md).

## What fabim68k changes, and what it does not

| Inherited | Changed |
| --- | --- |
| Pinout, FET switches, clocks on C7 and L1 | New CPU persona, 68EC030 |
| Autoconfig IDs and chain | Explicit IACK, OVL, and serialized custom-chip rules in the docs, to be implemented and tested |
| 8 MB + 16 MB RAM advertisement | Leftover 8 MB of SDRAM left unadvertised until a feature is specified |
| SD card via product 11 | No writable filesystem on the W25Q256JV |
| Reset source and retry | Retry count compared with the shipping image, not assumed away |
| Diamond or nextpnr, whichever can build the new CPU | No 4-cycle multicycle inherited from the TG68k LPF lines |

The TG68k parent is the reference for "this carrier boots at all" if the fx68k image is not the one on the module under test. Its address decoder is not the map to copy. The fx68k README's map is. For a detailed RTL comparison between both upstream bridges (`rtl/m68k_bridge.sv` and `rtl/base64_fx68k/base64_top.sv`) and `fabim68k`'s [`m68k_bus_bridge.v`](../../platforms/base64/m68k_bus_bridge.v), see [base64-bridge-comparison.md](base64-bridge-comparison.md).
