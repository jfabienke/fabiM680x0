# Base64 Rev C Platform (Lattice ECP5-25F / iCESugar-Pro)

Targets the **Base64 Rev C** Amiga 500 68000-socket accelerator carrier fitted with a Muse Lab **iCESugar-Pro v1.3** module (`LFE5U-25F-6BG256C`, 32 MB IS42S16160B SDRAM, SPI SD header).

## Modules in this Directory

| Module | Role |
|---|---|
| [`fabim68k_top.v`](fabim68k_top.v) | Full-chip Base64 Rev C top-level integrating `cpu68ec030` + `m68k_cache_subsys` (at `core_clk`) with `sdram_ctrl`, `m68k_bus_bridge`, and `zorro2_subsys` (at `bus_clk` via 2:1 `DCCA` clock bridge). |
| [`m68k_bus_bridge.v`](m68k_bus_bridge.v) | 68000 socket S-state master, CBT3861 `/OE` level-shifter isolation, E-clock / `/VPA` / `/VMA` 6800 peripheral cycles, `/BR` / `/BG` / `/BGACK` arbitration, and Kickstart `OVL` tracking. |
| [`zorro2_subsys.v`](zorro2_subsys.v) | 3-board Zorro II Autoconfig chain (8 MB Zorro II Fast RAM + Product 14 DiagArea/telemetry + Product 11 SPI SD). |
| [`turbomem_diag_rom.v`](turbomem_diag_rom.v) | Product 14 64 KB DiagArea ROM (`AddMemList` for 16 MB `$08000000` CPU Fast RAM) and runtime telemetry registers. |
| [`spisd_periph.v`](spisd_periph.v) | Product 11 SPI SD host controller with 64-byte TX/RX FIFOs. |
| [`clk_heartbeat.v`](clk_heartbeat.v), [`clk_heartbeat_top.sv`](clk_heartbeat_top.sv) | Step 1 minimal clock detector and LED heartbeat bring-up image. |
| [`step3_sdram_rom_bist.sv`](step3_sdram_rom_bist.sv), [`step3_sdram_rom_top.sv`](step3_sdram_rom_top.sv) | Step 3 SDRAM `CL=3` + Kickstart `OVL` ROM-fetch bring-up exerciser. |

## Constraints & Verification

- Pinout constraints: [`../../constraints/base64_revc.lpf`](../../constraints/base64_revc.lpf) and [`../../constraints/base64_revc_related.lpf`](../../constraints/base64_revc_related.lpf) (verified by `python3 constraints/check_lpf.py`).
- Full simulation: `make -C sim check` (covers heartbeat, 68000 socket bridge, Step 3 SDRAM+ROM, Zorro II Autoconfig, standalone CPU, cold/warm Amiga boot, and Step 5 cache/SMC/BGACK).
- Synthesis & P&R: see [`../../toolchains/yosys-nextpnr/README.md`](../../toolchains/yosys-nextpnr/README.md) and [`../../toolchains/fabifpga/README.md`](../../toolchains/fabifpga/README.md).
