# Base64 bus bridge comparison (`TG68k` vs `fx68k` 6× vs `fabim68k`)

Technical comparison of the two 68000-socket bridge implementations in [jbilander/base64_gateware](https://github.com/jbilander/base64_gateware) against the `fabim68k` 68EC030 bridge ([`../../rtl/memory/amiga_addr_decode.v`](../../rtl/memory/amiga_addr_decode.v) and [`../../platforms/base64/m68k_bus_bridge.v`](../../platforms/base64/m68k_bus_bridge.v)).

Upstream sources inspected (not vendored; see [sources.md](sources.md)):
- **Upstream #1 (`TG68k` tree):** `rtl/m68k_bridge.sv`, `rtl/hostclocks.sv`, `rtl/base64_m68k_pkg.sv` (Alastair M. Robinson).
- **Upstream #2 (`fx68k` 6× tree):** `rtl/base64_fx68k/base64_top.sv`, `fx68k/docs/clocking.md`, `fx68k/docs/fx68k_integration_map.md` (Jörgen Bilander, building on Jorge Cwik's `fx68k` and Frédéric Requin's rework).

---

## 1. Architectural comparison

| Subsystem / Requirement | Upstream #1: `TG68k` (`rtl/m68k_bridge.sv` + `hostclocks.sv`) | Upstream #2: `fx68k` 6× (`rtl/base64_fx68k/base64_top.sv`) | `fabim68k` (`rtl/m68k_bus_bridge.sv` + `amiga_addr_decode.sv`) |
| --- | --- | --- | --- |
| **Target CPU persona** | 16-bit bus `TG68KdotC_Kernel` (68000/010/020 on 16-bit bus) | Cycle-accurate 16-bit `fx68k` (strictly 68000 microcode) | 32-bit **68EC030** with decoupled request/response, I/D caches, and 32-bit internal datapath |
| **Master clock domain** | PLL off the module's asynchronous **25 MHz** crystal (`P6` / `clk_i`), ignoring the Rev C `clk_12x` | Single master clock on `clk_12x` (`L1`, `85.13 MHz` PAL / `85.91 MHz` NTSC from ICS570B) | Single master clock on `clk_12x_revc` (`L1`, `85.13 MHz` PAL / `85.91 MHz` NTSC) |
| **7 MHz edge capture & phase lock** | Samples `clk7` in the asynchronous PLL domain and computes a moving-average divider (`hostclocks.sv`) to synthesize `clk7_en_p` / `clk7_en_n` | Samples `clk_7m` on **`negedge clk_12x`** first (`5.86 ns` away from the ICS570B zero-delay rising edge), then 2-FFs on `posedge` into a glitch-immune Modulo-12 counter (`SLIP_TOL = 3`) | Adopts the `fx68k` **`negedge clk_12x_revc`** first-stage capture + 2-FF synchronizer + Modulo-12 phase counter (`SLIP_TOL = 3`, unlocked during `RST_HOLD` while ICS570B settles) |
| **Motherboard bus timing mode** | Explicit `S0..S7` state machine stepped by `clk7_en_p`/`clk7_en_n` | Two compile-time modes:<br>• `RETIME = 0`: Explicit `ST_S0..ST_S7` BIU<br>• `RETIME = 1` (default): Retimes `fx68k`'s native 68000 `/AS`, `/UDS`, `/LDS` onto `tick_r`/`tick_f` | Explicit `B_S0..B_S7` state machine (`RETIME = 1` is impossible for a cached 32-bit 68EC030 whose internal cycles do not map 1:1 to 16-bit 7 MHz socket states) |
| **32-bit / unaligned beat splitting** | None in bridge (`TG68K` wrapper generates 16-bit cycles) | None (`fx68k` is natively 16-bit and traps on odd word/long accesses) | Full 32-bit → 16-bit beat splitter:<br>• 1 beat: byte / even word<br>• 2 beats: even long (`A`, `A+2`) or odd word (`A` via `/LDS`, `A+1` via `/UDS`)<br>• 3 beats: odd long (`1B + 2B + 1B`) |
| **Async input synchronizers** | **Missing** on `dtack`, `berr`, `vpa` (read raw in combinational logic); `br`/`bgack` sampled once on `clk7_en_n` | Full 2-FF synchronizers (`*_m -> *_s`) on `/DTACK`, `/VPA`, `/BERR`, `/BR`, `/BGACK`, `/RESET`, `/HALT`, `/IPL[2:0]` | Full 2-FF synchronizers on all 10 asynchronous socket inputs |
| **`/DTACK` sample offset (`DTACK_LAT`)** | Samples raw `m_misc_in.dtack` at `S4 -> S5` | `DTACK_LAT = 4`: samples `dtack_n_s` 4 master clocks (~`47 ns`) past the `S4 -> S5` falling 7 MHz edge to absorb the ~`35 ns` `SN74CBTD3861` `/AS` turn-on + 2-FF sync delay without adding a dead wait-state | Parameterized `DTACK_LAT = 4` sampling at `phase == 5 + DTACK_LAT` inside `B_S5` |
| **Read data latch point (`EARLY_ACK`)** | Latches in `S6` (`clk7_en_n`) | Tested `EARLY_ACK` (returning data in `S5`) and **explicitly disabled it** (`EARLY_ACK = 0`) because Amiga slaves assert `/DTACK` before read data settles, requiring the `S5 -> S7` window | Latches read data at the end of `B_S6` (`S6 -> S7` falling 7 MHz edge) and pulses `resp_valid` in `B_S7` — never early-terminating in `S4`/`S5` |
| **`E` clock & `/VPA` → `/VMA` hold (`VMA_HOLD`)** | 10-cycle `E` counter (6 low, 4 high); releases `/VMA` and `/AS` immediately on `E` falling edge (`P6 -> S7`) | Added `VMA_HOLD = 1` (`ST_VPAH -> ST_VPAX`) holding `/VMA`, `/AS`, `/UDS`, `/LDS`, `R/W`, and write data past the `E` falling edge. Fixes **AmigaTestKit CIA Timer IRQ failures** on remake A500+/A500++ boards where Gary gates CIA `/CS` with `/VMA` | Incorporates `B_VPA_HOLD`: latches CIA read data at the `E` falling edge (`e_cnt == 9`), then holds `/VMA`, `/AS`, `/UDS`, `/LDS`, `R/W`, and write data across `B_VPA_HOLD` before negating strobes in `B_S6` |
| **Spurious interrupt & `/BERR` termination** | Terminates on `!m_misc_in.berr` in `S4`, `P5`, `P6` | Terminates on `~berr_n_s` in `ST_S4` (`RETIME=0`) or passes `berr_n_s` to `fx68k` (`RETIME=1`) | Checks `/BERR` across both normal (`B_S5`) and `/VPA` (`B_VPA_SYNC`/`B_VPA_ACTIVE`) cycles, and translates IACK `/BERR` or level-0 IACK into **Vector 24 (`$60`)** |
| **`/HALT` + `/BERR` cycle retry** | Not implemented | Handled internally by `fx68k` microcode in `RETIME = 1`, not in `RETIME = 0` BIU | Explicitly handled in `B_RETRY_WAIT`: waits for `/BERR` and `/HALT` to negate and re-runs the current 16-bit socket beat transparently to the 68EC030 |
| **Reset handling & `RESET` instruction** | Only monitors external `reset_i`; does not drive `/RESET` or `/HALT` on cold boot | Separates power-up hold (`/RESET` + `/HALT` driven low together for ~200 ms), external warm reset (`~reset_n_s & ~halt_n_s`), and CPU `RESET` instruction (`reset_n_oe` stretched to $\ge 132$ `7 MHz` clocks + `slave_reset` for Zorro II cards while CPU keeps running) | Implements all four reset paths:<br>1. Cold-boot simultaneous `/RESET`+`/HALT` hold & release<br>2. External warm reset (`!reset_n_s && !rst_instr_active`) restoring `OVL = 1`<br>3. `cpu_reset_instr` stretching `/RESET` & `slave_reset` for 132 `7 MHz` clocks without resetting the CPU<br>4. Bounded retry (`MAX_RESET_RETRIES = 15`) on double bus fault |
| **68000 bus arbitration (`/BR`, `/BG`, `/BGACK`)** | **Buggy `B1 -> B2` FSM**: asserts `/BG` in `B1`, then waits for `/BR` to negate *before* checking `bgack_i` in `B2` (violates 68000 protocol where `/BGACK` asserts while `/BR` is still low) | Uses `fx68k`'s internal 68000 bus arbiter (`core_bg_n`), gating `bus_avail` and `cbt_bus_en` on `core_bg_n & bgack_n_s & ~passive_mode` | Full 3-wire 68000 arbiter (`ARB_IDLE`, `ARB_BG_ASSERTED`, `ARB_GRANTED`, `ARB_PASSIVE`) that transitions to `ARB_GRANTED` and negates `/BG` immediately when `/BGACK` asserts, even if `/BR` stays low or overlaps |
| **Local Fast RAM execution during DMA grant** | Stalls CPU during bus grant | `fx68k` halts all execution whenever its 68000 bus is granted | **Non-blocking**: local Zorro II Fast RAM, `$08000000` CPU Fast RAM, and local ROM bursts execute at full 32-bit `clk_12x_revc` speed while the 68000 socket is granted (`ARB_GRANTED`) with `d_lo_oe`/`d_hi_oe` isolated |
| **Gary `OVL` tracking & `TAS` protection** | Not tracked in bridge | Not needed (uses motherboard ROM & 16-bit `fx68k` bus) | Tracks `OVL = 1` on cold/warm reset and clears `OVL` when CIA-A PRA (`$BFE001` bit 0) is written (while still running the real socket cycle so Gary's own `OVL` latch stays in sync); traps `TAS` (`req_rmw`) in motherboard space (`resp_tas_trap`) |

---

## 2. Why `fabim68k` cannot use `RETIME = 1` from `base64_top.sv`

In `rtl/base64_fx68k/base64_top.sv`, the default `RETIME = 1` path does not run a standalone `S0..S7` state machine; instead, it gates `fx68k`'s internal 68000 strobes (`core_as_n`, `core_uds_n`, `core_lds_n`, `core_vma_n`) onto `tick_r` and `tick_f` of the 7 MHz clock when `mobo_sel` is true.

That shortcut works **only** because `fx68k` is an uncached, strictly 16-bit 68000 microcode engine that already steps through 68000 states `S0..S7` internally and stalls its own microcode sequencer via `phi1`/`phi2` clock enables until `core_dtack_n` asserts.

In `fabim68k`:
1. The CPU is a **32-bit 68EC030** with instruction and data caches and a decoupled 32-bit request/response bus (`req_valid`/`req_ready` → `resp_valid`).
2. A single 32-bit CPU request to motherboard space decomposes into **1, 2, or 3** 16-bit 68000 socket cycles depending on size (`SZ_BYTE`, `SZ_WORD`, `SZ_LONG`) and byte alignment (`addr[0]`).
3. While the 68000 socket is granted to an external DMA master (`/BR` + `/BGACK`), the 68EC030 continues executing out of its caches and local SDRAM (`$200000`–`$9FFFFF` and `$08000000`–`$08FFFFFF`).

Consequently, [`m68k_bus_bridge.v`](../../platforms/base64/m68k_bus_bridge.v) owns the full `B_S0..B_S7` state machine, beat decomposition, and local-vs-socket routing while incorporating the empirical hardware fixes from `base64_top.sv`.

---

## 3. Empirical hardware lessons adopted from `base64_top.sv`

Five hardware behaviors discovered during real-board bring-up on A500 Rev 6A and A500+/A500++ remake motherboards in `rtl/base64_fx68k/base64_top.sv` are incorporated into [`platforms/base64/m68k_bus_bridge.v`](../../platforms/base64/m68k_bus_bridge.v):

1. **`negedge clk_12x_revc` first-stage capture of `clk_7m_revc` (`clk_7m_neg`)**
   - *Hardware cause:* On Base64 Rev C, the ICS570B zero-delay multiplier aligns its rising `12×` edge to the rising edge of the motherboard `7 MHz` clock (`C7`). Sampling `clk_7m_revc` directly on `posedge clk_12x_revc` risks sampling inside the 7 MHz transition window.
   - *Fix in [`m68k_bus_bridge.v`](../../platforms/base64/m68k_bus_bridge.v):* `clk_7m_revc` is captured first on `negedge clk_12x_revc` (`5.86 ns` away from the rising edge), then synchronized through two `posedge clk_12x_revc` flip-flops (`clk_7m_m -> clk_7m_s`).

2. **Glitch-tolerant Modulo-12 phase alignment (`SLIP_TOL = 3`)**
   - *Hardware cause:* Single-cycle ringing or jitter on the motherboard 7 MHz line would cause an unconditional phase reset to snap `phase` mid-transfer (`S2`/`S4`), corrupting active socket strobes.
   - *Fix in [`m68k_bus_bridge.v`](../../platforms/base64/m68k_bus_bridge.v):* During `RST_HOLD` (while the ICS570B PLL stabilizes), `phase` locks immediately to every `clk_7m_rise_s`. Once in `RST_RUN` (`phase_aligned = 1`), the bridge requires `SLIP_TOL = 3` consecutive off-grid 7 MHz rising edges before snapping `phase` and incrementing `phase_slip_cnt`.

3. **Post-`E`-falling-edge hold (`B_VPA_HOLD`) for 8520 CIA writes**
   - *Hardware cause:* On Amiga motherboards (especially remake A500+/A500++ boards), Gary generates the 8520 CIA chip-select (`/CS`) by gating address decode with `/VMA`. When the bridge dropped `/VMA`, `/AS`, and write data on the same master clock tick that `E` fell (`e_cnt == 9`), `/CS` deasserted before the 8520's internal `E`-falling-edge write latch closed, causing lost CIA timer writes and failed AmigaTestKit CIA Timer IRQ tests.
   - *Fix in [`m68k_bus_bridge.v`](../../platforms/base64/m68k_bus_bridge.v):* At the `E` falling edge (`(e_cnt == 9) && end_odd_half`), the bridge latches CIA read data and transitions from `B_VPA_ACTIVE` into `B_VPA_HOLD`, keeping `/VMA = 0`, `/AS = 0`, `/UDS`/`/LDS`, `R/W`, and `D[15:0]` driven across `B_VPA_HOLD` before negating strobes in `B_S6`.

4. **`DTACK_LAT = 4` sampling offset in `B_S5`**
   - *Hardware cause:* Launching `/AS` through the `SN74CBTD3861` FET switches (~`35 ns` turn-on/propagation) and synchronizing `/DTACK` through two `clk_12x_revc` flip-flops (~`23 ns`) shifts the internal `dtack_n_s` assertion past the `S4 -> S5` falling 7 MHz edge (`phase == 5`). Sampling strictly at `phase == 5` misses zero-wait-state motherboard `/DTACK` assertions and forces an unnecessary 2-clock (`280 ns`) wait state on every cycle.
   - *Fix in [`m68k_bus_bridge.v`](../../platforms/base64/m68k_bus_bridge.v):* `sample_dtack_tick` is placed at `phase == 5 + DTACK_LAT` (`phase == 9` inside `B_S5`, ~`47 ns` after the `S4 -> S5` falling edge), while read data is still latched at the end of `B_S6` (`S6 -> S7` falling edge) after data has settled.

5. **`SN74CBTD3861` data switch isolation during local cycles & passive-mode check**
   - *Hardware cause:* Leaving `d_lo_oe` and `d_hi_oe` closed (`1'b0`) during local SDRAM/ROM cycles couples motherboard data-bus capacitance and noise onto the shared FPGA data pins, and closing the switches during the post-reset passive-mode window when `/BR` is already asserted contends with an external expansion master.
   - *Fix in [`m68k_bus_bridge.v`](../../platforms/base64/m68k_bus_bridge.v):* `cbt_bus_en` stays deasserted while `!passive_check_done && !br_n_s`, and `d_lo_oe`/`d_hi_oe` open (`1'b1`) whenever `local_cycle_active` is true.
