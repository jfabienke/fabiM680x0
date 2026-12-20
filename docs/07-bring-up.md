# Bring-up

Each step has an artifact that exists before the next step starts. A later step that is easier to write — a DSP rotator, a tile budget, a PLL ratio — waits.

The shipping gateware is the known-good image for the carrier. When a new bitstream fails to configure the Amiga, the shipping image is what distinguishes a gateware bug from a seating or power bug.

## 0. Carrier checkout

Artifact: the module enumerates as a USB disk, accepts a known-good `.bit` with the module **out of the Amiga**, and the seated board autoconfigs with J2 shunted or daisy-chained.

Record:

- Rev C silkscreen, not Rev B. C7 is 7 MHz on Rev C and 2× on Rev B.
- ICS570BLFT installed, not ICS501.
- SDRAM marking, including the speed-grade suffix.
- Whether cold start of the shipping fx68k image still takes one extra reset. That is the baseline the new bridge is compared against.

Do not program the module over USB while it is seated on a powered Amiga. See [02-hardware.md](02-hardware.md).

## 1. Pin and clock lock

Artifact: [`../constraints/base64_revc.lpf`](../constraints/base64_revc.lpf), derived from [`refs/base64-revc-pins.md`](refs/base64-revc-pins.md). Rev B clock locations are unbound. The shipping LPF attached `FREQUENCY` to `clk_12x` while `LOCATE` used `clk_12x_revc`. This file uses `clk_12x_revc` in both, at 85.9 MHz. That is the requested Fmax for the 12× domain.

Verified ball-by-ball against `Base64_revC_schematic.pdf` / `KiCad/Base64.kicad_pcb` (`jbilander/Base64`), `iCESugar-Pro-v1.3.pdf` (`wuxx/icesugar-pro`), and `fx68k/constraints/base64.lpf`. That diff caught two defects in the older TG68k `fpga/base64_icesugarpro.lpf`: `a_md_oe` (U7 `/OE`, SODIMM pin 44, net `PR47D`) is ball `P12` rather than unbonded `M11`, and the module RGB LED `D3` (`B11`/`A11`/`A12`) is common-cathode active-high (`led`, `1` = lit).

- `clk_7m_revc` on C7, `clk_12x_revc` on L1, `clk_i` on P6.
- Socket pins at `LVTTL33` with the shipping pull-ups (including `PULLMODE=UP` on all five CBT `/OE` balls `K3`, `E3`, `C8`, `P12`, `B5`). Active-low names in this LPF use an `_n` suffix (`as_n`, `dtack_n`, `ipl_n`).
- SDRAM pins at `LVCMOS33`, drive 4, fast slew, clock on R15.
- Heartbeat: [`../platforms/base64/clk_heartbeat.v`](../platforms/base64/clk_heartbeat.v) and [`../platforms/base64/clk_heartbeat_top.sv`](../platforms/base64/clk_heartbeat_top.sv). The top binds only the three clocks and `led` (A12, active high). It does not drive the socket. `make -C sim check` runs the simulation. A bench pass is still a scope or ILA on C7 and L1 showing 7 MHz and 12×, with `ratio` in 11..13 and `lock` high. The LED blinking is the coarse version of that check.
- Physical Base64 Rev C bench bring-up has not yet been performed on an Amiga motherboard. Do not program a heartbeat or accelerator image into a module while it is seated in a powered Amiga.

An EHXPLLL, if brought up here, uses L1 divided down so the phase detector is at or above 10 MHz. C7 is not a PLL input. The heartbeat does not instantiate a PLL.

## 2. Bridge against a bus functional model

Artifact: [`../rtl/memory/amiga_addr_decode.v`](../rtl/memory/amiga_addr_decode.v), [`../platforms/base64/m68k_bus_bridge.v`](../platforms/base64/m68k_bus_bridge.v), and [`../sim/tb_m68k_bus_bridge.sv`](../sim/tb_m68k_bus_bridge.sv), verified by `make -C sim check` for every row in the table in [04-bus-bridge.md](04-bus-bridge.md).

The order inside that table is the order implemented and tested: reset and OVL, then beat splitting, then E and `/VPA`, then IACK, then `/BR`, plus live `$DFF006` reads, ordered custom-chip writes, `/HALT`+`/BERR` bus retry, `TAS` trapping in motherboard space, external warm reset, and unmapped 32-bit alias guards. IACK is not a polish item. It is the cycle that makes the first vertical blank return.

No SDRAM is required for this step. A ROM image in simulation memory, overlaid at `$000000`, is enough.

## 3. SDRAM and a ROM fetch

Artifact: [`../rtl/memory/sdram_ctrl.v`](../rtl/memory/sdram_ctrl.v), [`../platforms/base64/step3_sdram_rom_bist.sv`](../platforms/base64/step3_sdram_rom_bist.sv), [`../platforms/base64/step3_sdram_rom_top.sv`](../platforms/base64/step3_sdram_rom_top.sv), and [`../sim/tb_step3_sdram_rom.sv`](../sim/tb_step3_sdram_rom.sv), verified in simulation by `make -C sim check` (`step3` target) against a timing-enforcing JEDEC IS42S16160B model and a 68000 motherboard Kickstart ROM + CBT3861 bus-switch model. On-hardware execution awaits a seated Amiga bench run.

- Controller clock is the shipping domain (`clk_12x_revc`, CL=3, sequential `BL=4` reads, `M[9]=1` single-location writes, 4-bank open-row with `bank = addr[11:10]`) until the SDRAM marking is written down next to a passing test at a higher clock.
- Refresh runs before `/RESET` is released (`sdram_ctrl` resets only on `!ext_por_n`, completes `>= 200 us` pause + `PRECHARGE ALL` + `8×` init `AUTO REFRESH` + `MRS` + 1st post-MRS `AUTO REFRESH` before asserting `init_done`, and continues refreshing across warm `/RESET` clamps).
- The 8 MB at the Zorro II window (`$00200000`–`$009FFFFF` → physical `$00000000`–`$007FFFFF`) and the 16 MB at `$08000000` (`$08000000`–`$08FFFFFF` → physical `$01000000`–`$01FFFFFF`) are the only advertised RAM. Leftover physical pages (`$00800000`–`$00FFFFFF`) stay unadvertised and untouched.
- MapROM is not this step. Motherboard ROM through the overlay (`local_rom_en = 0`, fetching `$00000000` SSP and `$00000004` PC over 4 socket beats) is this step.

QSPI shadowing of Kickstart is a later addition inside the leftover 8 MB. Its duration is measured at a flash clock the W25Q256JV actually accepts. It is not budgeted at 36 ms for 2 MB.

## 4. CPU that boots

Artifact: [`../rtl/cpu/cpu68ec030_alu.v`](../rtl/cpu/cpu68ec030_alu.v), [`../rtl/cpu/cpu68ec030.v`](../rtl/cpu/cpu68ec030.v), [`../platforms/base64/turbomem_diag_rom.v`](../platforms/base64/turbomem_diag_rom.v), [`../platforms/base64/spisd_periph.v`](../platforms/base64/spisd_periph.v), [`../platforms/base64/zorro2_subsys.v`](../platforms/base64/zorro2_subsys.v), and [`../platforms/base64/fabim68k_top.v`](../platforms/base64/fabim68k_top.v), verified in simulation by `make -C sim check` across [`../sim/tb_zorro2_autoconfig.sv`](../sim/tb_zorro2_autoconfig.sv) (`zorro2`, 34 checks), [`../sim/tb_cpu68ec030.sv`](../sim/tb_cpu68ec030.sv) (`cpu`, 63 checks), and [`../sim/tb_step4_boot.sv`](../sim/tb_step4_boot.sv) (`step4`, 32 checks) plus [`../constraints/check_lpf.py`](../constraints/check_lpf.py) against all 115 balls in [`../constraints/base64_revc.lpf`](../constraints/base64_revc.lpf). On-hardware bench sign-off awaits closing full `42.95 MHz` Rev C board timing and a seated Amiga run where `cfgdump` shows manufacturer 5194, products 13, 14, and 11, both Fast RAM ranges appear, a vertical-blank handler returns, and the cold-start reset count is recorded beside the shipping image's count.

The original Step 4 baseline targeted an uncached, multi-cycle, 0-DSP 68EC030 as defined in [05-cpu-persona.md](05-cpu-persona.md) and [06-fpga-budget.md](06-fpga-budget.md); the current canonical `reply-tag` core keeps the exact same 68EC030 programming model while adding instruction overlap, 5 DSP multipliers, and EBR-backed register file/decode tables (see [architecture-and-status.md](architecture-and-status.md)). Full 68000 + 68020/68030 integer ISA (brief/full scaled-index and memory-indirect effective addresses, `MULU.L`/`MULS.L`, 64/32 `DIVU.L`/`DIVS.L`, `BF*` bitfields, `CAS`, `CMP2`/`CHK2`, `PACK`/`UNPK`, `MOVEP`, `MOVES`, `RTD`, `TRAPcc`, `Bcc.L`, `LINK.L`, `EXTB.L`), exact 68EC030 `MOVEC` register set (`SFC`, `DFC`, `CACR` mask `$00003313` + self-clearing `CI`/`CEI`/`CD`/`CED` pulses, `USP`, `VBR`, `CAAR`, `MSP`, `ISP`), trapped MMU/68040/68060 `MOVEC` registers (Vector 4) and Line-F PMMU/FPU opcodes (Vector 11), atomic local Fast RAM `TAS` vs trapped motherboard/Zorro II `TAS`, and Format `$0`, `$1`, and `$2` exception frames are verified across the simulation and silicon suites.

Autoconfig ROM contents match the shipping `DiagArea` behavior without external `.mem` files (`turbomem_diag_rom.sv` encodes the 160-byte `DiagArea` + position-independent `DiagPoint` directly as SystemVerilog constants): Product 13 offers 8 MB Zorro II Fast RAM with `8M → 4M → 2M (+4M split) → 1M → shutup` fallback and dense 1 MB SDRAM slot packing; Product 14 probes 7 non-aliasing offsets across `$08000000`–`$08FFFFFF`, calls `exec.library/AddMemList` (`LVO -618`) for 16 MB `"turbo memory"` (`MEMF_FAST|MEMF_PUBLIC`, priority `-5`), and serves `cfgdump` boot stats at `+$F000..+$F006` plus `$5A`-keyed MapROM control at `+$F008`; Product 11 implements the clean-room SPI Mode 0 peripheral and odd-byte boot-ROM overlay contract expected by `sfsd.device`. Mountlist `Mask` remains `$001FFFFE`.

Diamond build hygiene, inherited from the fx68k tree, if that flow is used:

- `.mem` files are members of the project. A missing `$readmemh` constant-folds to zero and the board enumerates while serving zeros.
- After place-and-route, slice count and EBR count are in the expected range. A collapsed design that holds `/RESET` low has been seen upstream from a bad parameter. Check the counts.
- Upstream Diamond strategy notes (path-based placement off, iterations high enough to see slack variance) are the starting point, not a new invention.

## 5. Caches, only after step 4

Artifact: [`../rtl/cache/m68k_cache_subsys.v`](../rtl/cache/m68k_cache_subsys.v) (integrated into [`../platforms/base64/fabim68k_top.v`](../platforms/base64/fabim68k_top.v)) and [`../sim/tb_step5_cache.sv`](../sim/tb_step5_cache.sv) (`step5` target in `make -C sim check`, 19 checks) plus [`../sim/tb_cache_races.v`](../sim/tb_cache_races.v) (`512` concurrent refill/snoop/clear race cases), verifying every coherency rule in [05-cpu-persona.md](05-cpu-persona.md) in simulation across an 8 KB direct-mapped I-cache and 8 KB direct-mapped D-cache. On-hardware sign-off with a real packer or `dos.library/LoadSeg` awaits a seated Amiga bench run.

- Write-through, no write allocate (`CACR.WA` reads back architecturally but never allocates on write misses; 16-byte `2× BL=4` SDRAM burst fill when `IBE`/`DBE` is set, single-longword fill otherwise).
- Snoop at store commit: every Fast RAM store (aligned or cross-line unaligned, any `FC`/`DFC`) drops the 16-byte instruction line buffer and invalidates matching I-cache line(s) before the CPU advances; writes to `$F80000`–`$FFFFFF` pass through to the motherboard socket and invalidate cached ROM lines.
- `CACR.CI` (and `CACR.CD`) increments a 13-bit generation/epoch counter in 1 clock and invalidates the instruction line buffer, backed by idle-cycle generation reclamation and wrap-around scrub safety; `CAAR` + `CEI`/`CED` clears individual longword valid bits while preserving sibling longwords, and `FI`/`FD` freeze allocation while keeping valid entries coherent.
- Authoritative `amiga_addr_decode` runs before cache lookup: Chip RAM, Ranger RAM, 8520 CIAs, custom-chip registers (e.g., live `$DFF006` `VHPOSR`), Autoconfig, Zorro II I/O, and IACK never hit or allocate, while cached/local Fast RAM execution continues unimpeded during `/BR` + `/BGACK` motherboard bus grants.

A cache that cannot pass the store-then-branch test is left disabled. `CACR` bits still read back as the persona document says.

## 6. Clock increase, only with a report

Artifact: a timing report at the new constraint, the SDRAM marking, and a memory test at that clock. Placement is run more than once. The shipping experience is that variance exceeds a few tens of picoseconds of slack.

141.88 MHz and 212.81 MHz are not scheduled. They become candidates when step 6 has passed at something between 85 MHz and those rates, and when the carry chains in the design are split to fit the period. See [06-fpga-budget.md](06-fpga-budget.md).

## 7. FPU, display, coprocessors

Not scheduled as a block. Each one reopens [06-fpga-budget.md](06-fpga-budget.md) and takes multipliers and EBRs from a single row.

FPU gate, before any transcendental work: `FSAVE` idle frame matches the 68882 frame `SetPatch` checks, and add/sub/mul/div/sqrt have a written ulp bound against IEEE. A degree-7 polynomial is a 24-bit approximation. It is not an 80-bit `FSIN`. The shift path keeps a bit window. It does not collapse a product half into a sticky flag and then try to use that path as a shifter.

Display gate: a carrier schematic change that names differential pairs, a measured SDRAM clock whose peak exceeds scanout plus the writer plus refresh, and a tile height that divides the display height. 720 divided by 32 is 22.5. That tile is rejected.

Coprocessor gate: an EBR budget written after the caches. A feature whose advertised throughput exceeds the SDRAM port is redescribed as a datapath peak, or it is cut.

## Stop conditions

Stop and fix the current step if:

- The shipping image boots and the new image does not, and the difference is not explained by a named, tested delta.
- A timing change is justified by a hand-computed slack table.
- A memory window moves without a new `DiagArea` and a `cfgdump` log.
- A 5 V signal is connected to an ECP5 ball without the existing FET switch in the path.
- DSP or EBR floorplan constraints name row 19 or row 37.
