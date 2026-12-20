# fabiM680x0 Architecture, Performance & Engineering Status

## 1. Processor Summary (`reply-tag` Canonical Core)

`fabiM680x0` (`fabim68k`) implements a **68EC030-class 32-bit integer processor** built around a pipelined finite-state machine with instruction overlap, EBR-backed register file and decode ROMs, a 5-DSP `32×32→64` / `64÷32` multiply-divide unit, and tightly coupled **8 KB instruction + 8 KB write-through / no-write-allocate data caches** with hardware self-modifying-code (SMC) store snooping.

| Feature | Specification |
|---|---|
| **ISA Persona** | Motorola 68EC030 integer subset (68020 addressing modes, bitfield ISA `BF*`, 32/64-bit `MULU.L`/`MULS.L`/`DIVU.L`/`DIVS.L`, `VBR`, `CACR`/`CAAR`, `MOVEC`, `CAS`, `LINK.L`, `EXTB.L`) |
| **MMU / FPU** | None (integer-only 68EC030; optional future expansion on larger FPGAs) |
| **Register File** | 4-read-port EBR/BRAM (`m68k_regfile_ebr.v`), zero distributed RAM |
| **Decode / Control** | EBR/BRAM state-control & instruction decode ROMs (`m68k_decode_rom.v`) |
| **Instruction Cache** | 8 KB, 16-byte burst lines, 68030 `CACR` (`EI`/`FI`/`CI`/`CEI`/`IBE`) + hardware store-commit SMC snooping |
| **Data Cache** | 8 KB, write-through / no-write-allocate, 68030 `CACR` (`ED`/`FD`/`CD`/`CED`/`DBE`), uncached Chip/IO bypass |
| **Amiga Fast RAM** | 8 MB Zorro II (`$00200000–$009FFFFF`) + 16 MB CPU Fast RAM (`$08000000–$08FFFFFF`) via 16-bit CL=3 SDRAM |
| **Bus Concurrency** | Continues executing from caches and local Fast RAM while an external bus master holds `/BGACK` on the motherboard socket |

## 2. Reference measurements

These results predate the standalone extraction. The U50C figures describe the routed reference image. The Base64 pair used both routers. For the developer preview’s ABC9 mapping and independent nextpnr checks, see the [ECP5 build guide](../toolchains/yosys-nextpnr/README.md).

| Platform / Target | Clock | Logic | Flip-Flops | Block RAM | DSP | Dhrystone | CoreMark | Status |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| **Alveo U50C (`xcu50`)** | **`195.0 MHz` live silicon** (`156.25 MHz` STA) | `14,110` LUT6 | `3,756` | `27` BRAM + `4` URAM | `5` DSP48E2 | **`108.91 DMIPS`** (`0.5585 / MHz`, `0.465 IPC`) | **`1,598 it/s`** (`0.588 IPC`) | **Silicon verified (`3 × 7/7` PASS)** |
| **Base64 Rev C (`LFE5U-25F-6`)** | **`29.581 MHz` paired STA** (`reply-tag` s5; `30.400 MHz` experimental `close-snoop` s6) | `18,335 – 18,677` LUT4 (`76.9%`) | `4,334` (`17.8%`) | `31` DP16KD (`55.4%`) | `5` MULT18X18D (`17.9%`) | `~16.40 DMIPS` projected (`0.554 / MHz`, `0.462 IPC`) | `0.587 IPC` (2:1 SDRAM sim) | Simulation verified; Rev C `42.95 MHz` timing closure & physical Amiga boot pending |

## 3. Matched-Binary Comparative Benchmarks (Simulation, Equal Clock)

Measured using identical GCC 68030 bare-metal payloads (`dhrystone.bin` `0xd210935a`, `coremark.bin` `0x79edfed0`) across each core's native memory system:

| Core | Dhrystone Cycles | IPC | DMIPS/MHz | CoreMark Cycles | IPC | Iter/s/MHz |
|---|---:|---:|---:|---:|---:|---:|
| **`fabiM680x0` (`reply-tag`, U50C URAM)** | `50,950,609` | **`0.4652`** | **`0.5585`** | `30,508,096` | **`0.5881`** | **`8.195`** |
| **`fabiM680x0` (`reply-tag`, Base64 2:1 SDRAM)** | `51,345,189` | `0.4616` | `0.5542` | `30,543,758` | `0.5874` | `8.185` |
| `AP68030` (synchronous 32-bit pin bus) | `116,750,082` | `0.2030` | `0.2437` | `59,409,412` | `0.3020` | `4.208` |
| `AP68040` (default bus slave) | `123,150,988` | `0.1924` | `0.2311` | `41,578,234` | `0.4315` | `6.013` |

## 4. Open Engineering Priorities

1. **ECP5-25F Timing Closure:** Close `core_clk` from `~29.6–30.4 MHz` toward `33–42.95 MHz` (Base64 Rev C `bus_clk` already clears `85.90 MHz` at `93+ MHz`).
2. **Physical Base64 Rev C / Amiga 500 Bring-Up:** Hardware bring-up following [`07-bring-up.md`](07-bring-up.md), Kickstart / AmigaOS / WHDLoad compatibility, and SysInfo / AIBB hardware benchmarking.
3. **Expanded Differential Verification:** Extend WinUAE differential coverage to memory-operand addressing modes, privilege transitions, and exception stack frames.
4. **Additional Platforms:** Gowin `GW2A`/`GW5A` and Cyclone V / MiSTer `5CSEBA6U23I7` native builds.
