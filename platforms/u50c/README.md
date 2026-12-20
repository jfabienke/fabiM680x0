# AMD/Xilinx Alveo U50C Validation Platform (`xcu50`)

High-frequency silicon validation harness pairing the identical canonical `cpu68ec030` + `m68k_cache_subsys` core with a single-cycle 128 KB URAM Fast RAM (`m68k_fastram_uram128k.v`) and a 4 KB host-loadable Boot ROM inside the `mxrt_personality` wrapper.

## Modules & Artifacts

| File | Role |
|---|---|
| [`fabim68k_u50_sys.v`](fabim68k_u50_sys.v) | System wrapper: 4 KB loadable Boot ROM (`boot_rom_{even,odd}.hex`), 4 KB uncached Chip RAM, 128 KB single-cycle URAM Fast RAM, cycle/cache/SMC counters, and hardware PC/store CRC-32 telemetry. |
| [`mxrt_personality.v`](mxrt_personality.v) | BAR0 register & Fast RAM upload/readback wrapper with hardware frequency counter. |
| [`boot_rom_even.hex`](boot_rom_even.hex), [`boot_rom_odd.hex`](boot_rom_odd.hex) | 4 KB loadable Boot ROM supporting built-in self-test (`boot_mode = 0`) and host-uploaded bare-metal 68030 payloads at `$0800_0000` (`boot_mode = 1`). |

## Live Silicon Verification Record (`reply-tag`, Seed 2)

- **Post-route STA (`fabiFPGA`):** `156.25 MHz`, `100%` certified `INT` PIPs, `0` overuse, `0` Row-0 lines.
- **Utilization (full wrapper):** `14,110` LUT6 (post-phys-opt), `3,756` FF, `27` BRAM (`24` RAMB18 + `3` RAMB36), `4` URAM288, `5` DSP48E2.
- **Verified Live Clock:** **`195.000 MHz`** (`3 × 7/7` consecutive full workload passes, `29.3 °C`, `13.1 W`).
- **Peak Measured Integer Performance:** **`108.91 DMIPS`** (`0.5585 DMIPS/MHz`, `0.465 IPC`), **`1,598 CoreMark it/s`** (`0.588 IPC`), **`5.94 fps`** 128×64 raytracer.

## Open-Source Simulation

No Xilinx tools or device files are needed to simulate the full U50C system wrapper:
```sh
make -C sim u50c-boot
```
Verifies the exact `195 MHz` silicon Boot ROM signature (`280,110` cycles, `172,153` bus ops, digest `0xd7d882a3`, PC CRC `0x160c28dd`, store CRC `0xc8f26af4`).
