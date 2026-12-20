# fabiM680x0 Verification Evidence

## 1. Self-Contained Open-Source Regression Suite (`make -C sim check`)

Every commit in this repository is verifiable locally using only **Icarus Verilog** and **Python 3**:

| Suite | Target | Checks | What It Proves |
|---|---|---:|---|
| `lpf` | `constraints/check_lpf.py` | 115 balls | Exact pinout, CBT3861 `/OE` balls, Rev C clock sites, zero duplicates, and 100% port parity with `fabim68k_top.v` and `step3_sdram_rom_top.sv`. |
| `heartbeat` | `tb_clk_heartbeat.sv` | — | Step 1 clock lock detection & LED cadence. |
| `bridge` | `tb_m68k_bus_bridge.sv` | 32 cycles | 68000 socket S-state timing, CBT3861 isolation, E-clock / VPA / VMA, zero 7 MHz phase slips. |
| `step3` | `tb_step3_sdram_rom.sv` | — | `CL=3` SDRAM init, 24 MB sweep, Kickstart `OVL` ROM fetch, warm-reset retention. |
| `zorro2` | `tb_zorro2_autoconfig.sv` | 34 | 3-board OAHR Autoconfig chain (8 MB Fast + Product 14 Diag + Product 11 SPI SD). |
| `cpu` | `tb_cpu68ec030.sv` | 63 | Standalone 68EC030 ISA, addressing modes, bitfields, 64-bit mul/div, VBR/exceptions, CACR/CAAR. |
| `step4` | `tb_step4_boot.sv` | 32 | Full Base64 Rev C cold + warm Amiga boot, `AddMemList`, SPI SD CMD0, VBlank IRQ, SDRAM refresh across warm `/RESET`. |
| `step5` | `tb_step5_cache.sv` | 19 | 8 KB I$/D$, intra-line & cross-line SMC invalidation, packer/`LoadSeg`, `CACR`/`CAAR` epoch scrub, Fast RAM execution during `/BGACK`. |
| `cache-races` | `tb_cache_races.v` | 512 | Concurrent 2-beat refill vs byte/longword CPU store snoops and `CI`/`CD`/`CEI`/`CED` clears across all 4 longword lanes and 16 cycle offsets. |
| `u50c-boot` | `tb_u50c_boot.v` | Exact CRC | Full `mxrt_personality` + `fabim68k_u50_sys` Boot ROM self-test matching the live `195 MHz` silicon signature (`280,110` cycles, `172,153` bus ops, digest `0xd7d882a3`, PC CRC `0x160c28dd`, store CRC `0xc8f26af4`). |

## 2. Extended Verification Record

- **Live Silicon (`Alveo U50C`, `195.000 MHz`):** `3` consecutive fresh partial-reconfiguration passes of all `7/7` bare-metal workloads (`21/21` workload runs) matching simulated cycle counts, digests, PC CRCs, store CRCs, SMC snoop counters, and all `16,384` raytracer RGB565 framebuffer bytes (`CRC-32 0x31d5ffcd`).
- **WinUAE v24 Differential Verification:**
  - `46,592` register-operand rounds across 728 opcodes (`ADD.L`, `SUB.L`, `EXG.L`, `SWAP.W`, `NOT.L`, `NEG.W`, `ASR.L`, `LSL.W`, `ROL.W`, `ROR.B`) — `0` mismatches.
  - `137,920` compare/test rounds (`CMP`/`CMPI`/`CMPA`/`TST` `.B`/`.W`/`.L` with immediate & register sources) — `0` mismatches (`184,512` total WinUAE comparisons).
- **Ordered Full-Trace Verification:** `41,960,518` PC/opcode issue records and `7,226,501` stores verified across boot, ISA torture, Dhrystone, and CoreMark under both 1-cycle URAM and 2:1 SDRAM models.
