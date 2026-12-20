# fabiM680x0 Bare-Metal Benchmarks & Workloads

All seven workloads are clean-room, freestanding C programs targeting the
Motorola 68030 integer ISA (`-m68030 -msoft-float -O2`) linked at Fast RAM
base `$0800_0000` (`link.ld`, `crt0.S`, `runtime.h`).

## Verified Golden Results (`reply-tag` core)

| Workload | Digest | U50C Cycles (1-cyc URAM) | Base64 Cycles (2:1 SDRAM) | U50C @ 195 MHz |
|---|---:|---:|---:|---:|
| **Boot ROM BIST** | `0xd7d882a3` | `280,110` | — | PASS (`172,153` bus ops) |
| **Dhrystone 2.1 (50k runs)** | `0xd210935a` | `50,950,609` (`0.465 IPC`) | `51,345,189` (`0.462 IPC`) | **`108.91 DMIPS`** (`0.5585 DMIPS/MHz`) |
| **CoreMark Suite (250 iters)** | `0x79edfed0` | `30,508,096` (`0.588 IPC`) | `30,543,758` (`0.587 IPC`) | **`1,598 it/s`** (`8.195 it/s/MHz`) |
| **Raytracer (128×64 RGB565)** | `0x31d5ffcd` | `32,815,257` | — | **`5.94 fps`** |
| **Crypto + LZ4** | `0x8dd65ec5` | `17,518,127` | — | PASS |
| **Forth VM** | `0xcc1354fa` | `16,118,198` | — | PASS |
| **ISA + Cache + SMC Torture** | `0x68030a11` | `332,043` (`8` SMC snoops) | — | PASS |
| **Monitor Shell** | `0x01100a5f` | `181,774` | — | PASS |

Machine-readable golden signatures are recorded in [`golden.json`](golden.json).

## Building

### 1. Host Reference Check (No Cross-Compiler Required)
```sh
make -C benchmarks host-check
```
Builds and runs the portable host reference executables (`dhrystone`, `coremark`, `raytracer`, `crypto_lz4`, `forth`) to verify algorithm digests natively on your workstation.

### 2. Cross-Compile Bare-Metal 68030 Payloads
Requires `m68k-elf-gcc` / `m68k-elf-binutils` on `PATH` (override via `M68K_PREFIX=...`):
```sh
make -C benchmarks m68k
```
Produces flat big-endian binaries under `benchmarks/build/*.bin`.

### 3. Execute Any Binary in Open-Source RTL Simulation
```sh
make -C sim u50c-boot
vvp sim/build/tb_u50c_boot.vvp +BIN=benchmarks/build/isa_cache_torture.bin +EXPECT_DIGEST=68030a11
```
