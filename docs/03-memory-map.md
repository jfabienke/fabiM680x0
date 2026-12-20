# Memory map

Two maps are in force: the Amiga address space the CPU and the operating system see, and the 32 MB physical SDRAM behind the windows that are local to the module. They are not the same size and they are not fully populated.

The Amiga windows below are the ones the shipping fx68k gateware advertises and boots. A new decoder that moves them will not boot existing `DiagArea` images or `sfsd.device`.

## Amiga address space

Motherboard cycles ignore A31–A24. The 68000 socket has A23–A1.

| Range | Size | Target | Cache | Notes |
| --- | --- | --- | --- | --- |
| `$000000`–`$1FFFFF` | 2 MB | Motherboard Chip RAM, unless OVL | Uncached, no store buffer | OVL remaps reads to Kickstart. See below |
| `$200000`–`$9FFFFF` | 8 MB | On-module SDRAM, Zorro II Fast RAM | Write-through, no write allocate | Autoconfig product 13, manufacturer 5194. Size advertised by the board, up to 8 MB |
| `$A00000`–`$BEFFFF` | | Motherboard, reserved / expansion | Uncached | Not Fast RAM |
| `$BFD000`–`$BFFFFF` | mirrors | Motherboard CIAs | Uncached, serialized, no posted writes | CIA-A at `$BFE001`, CIA-B at `$BFD000`. Reads can have side effects |
| `$C00000`–`$D7FFFF` | 1.5 MB | Motherboard Ranger / slow RAM | Uncached, no store buffer | Real DRAM on the trapdoor bus. Not a hole, and not a custom-chip alias |
| `$DFF000`–`$DFF1FF` and mirrors | | Motherboard custom chips | Uncached, serialized, no posted writes | Live registers. `VHPOSR` is not a snapshot |
| `$E00000`–`$E7FFFF` | 512 KB | Motherboard extended ROM, or a later MapROM | Uncached until a shadow exists | Not allocated by this baseline |
| `$E80000`–`$E8FFFF` | 64 KB | Autoconfig | Uncached, serialized | Board must answer when `/CFGIN` is asserted |
| `$E90000`–`$EFFFFF` | | Motherboard | Uncached | Secondary autoconfig and I/O |
| `$F80000`–`$FFFFFF` | 512 KB | Motherboard Kickstart, or a later MapROM | I-cacheable only when the target is RAM | Reset fetch does not use this window. It uses `$000000` while OVL is set |
| `$08000000`–`$08FFFFFF` | 16 MB | On-module SDRAM | Write-through, no write allocate | Not autoconfig memory. Product 14 `DiagArea` calls `AddMemList` |
| Product 14 window | 64 KB | ROM / `DiagArea` | — | Assigned by autoconfig |
| Product 11 window | 64 KB | SD card registers | Uncached, serialized | Byte-identical to the SF2000 window so unmodified `sfsd.device` binds |

Ranges not listed in the 24-bit space fall through to the motherboard bus and wait for `/DTACK` or `/VPA`. A cycle that no one answers is a hang. Do not answer it from a default SDRAM alias.

### Overlay

CIA-A PRA `$BFE001` bit 0 is OVL. It is set at reset. While it is set, CPU reads of `$000000`–`$07FFFF` return the Kickstart image: motherboard ROM in the baseline, a shadowed copy once MapROM exists. Writes in that window while OVL is set follow the 68000 overlay rules the motherboard already implements. The gateware must not answer those reads from an uninitialized SDRAM page.

The first two longwords are the initial supervisor stack pointer and program counter. If they come from uninitialized memory, nothing after that point is diagnostic.

Clearing OVL is software's job, from ROM, after the vectors have been copied. The decoder watches the CIA write that clears the bit. It does not clear OVL on a timer.

### Why Chip RAM is not mirrored

On an Amiga 500 the custom chips reach Chip RAM without a cycle on the 68000 socket. A write by the blitter is invisible to the FPGA. A CPU read of `$000000` after that write has to be a motherboard cycle, or the CPU observes stale data. The same is true of copper list updates, bitplane pointers the CPU polls, and floppy DMA.

A capture path for a later framebuffer is a one-way copy with its own buffer and its own address. It is not the CPU's Chip RAM mapping.

### Why custom chips and CIAs are not shadowed

`VHPOSR` changes every color clock. A LUT-RAM copy is stale immediately. CIA ICR reads clear interrupt flags. A posted write to a custom register lands after the copper has already passed the wait that write was supposed to release. These regions bypass every buffer: store queue, write-combining FIFO, and cache.

### Fast RAM and DMA

The Zorro II window is decoded on the CPU's internal address bus. While an external master owns the socket, the CBT switches are open, so that master cannot see the window and will not get `/DTACK` if it addresses it. The shipping gateware documents this and requires mountlist `Mask` `$001FFFFE`, which is also what Kickstart 1.3 needs for the 32-bit Fast RAM because that Kickstart has no `MEMF_24BITDMA`.

Supporting DMA into the Zorro II window means the switches stay closed for those cycles, the pins reverse, and a slave state machine answers. The shipping repository lists that as planned and untested. It is not part of the baseline.

`$08000000` is outside the Zorro II autoconfig region, so no `ERTF_MEMLIST` board can advertise it. The 64 KB product-14 board carries a `DiagArea` with `DAC_CONFIGTIME` set. expansion.library copies it to RAM and calls `DiagPoint`, which calls `AddMemList`. Replacing this with a hard-wired 20 MB region at a new base drops every existing diagnostic ROM.

### Autoconfig chain

`cfgin → fastmem (product 13) → turbomem (product 14) → SD (product 11) → cfgout`.

Manufacturer 5194 was assigned to Base64 by the Open Amiga Hardware Repository. Products 13 and 14 were assigned to this board. Product 11 is reused from the SF2000 (Niklas Ekström and Matt Harlum) on purpose. Allocating a new product ID for the SD card forks the driver.

## Physical SDRAM

The IS42S16160B is 32 MB at module-local addresses `$00000000`–`$01FFFFFF`, 16-bit data, 13-bit row address.

| Physical SDRAM range | Size | Amiga window | State in the baseline |
| --- | --- | --- | --- |
| `$00000000`–`$007FFFFF` | 8 MB | `$200000`–`$9FFFFF` | In use. Zorro II Fast RAM |
| `$00800000`–`$00FFFFFF` | 8 MB | none | Unadvertised. Available for a Kickstart shadow, a rescue image, or a later framebuffer |
| `$01000000`–`$01FFFFFF` | 16 MB | `$08000000`–`$08FFFFFF` | In use. `AddMemList` Fast RAM (`{1'b1, addr[23:0]}`, zero carry chain) |

8 + 16 + 8 = 32. A design that also wants a 2 MB chip mirror, a 2 MB MapROM, a 1 MB rescue image, and a 4 MB framebuffer is allocating about 9 MB that this device does not have on top of a 24 MB advertisement. The leftover 8 MB can hold a 512 KB Kickstart shadow and a small diagnostic image. It cannot hold all of those and a double-buffered 720p framebuffer (about 3.5 MB) plus an 8 MB Zorro II increase.

When a shadow is added, its physical base is written into this table before the RTL is. The Amiga-side addresses stay `$F80000` and the OVL window. The physical base is an implementation detail of the decoder.

### SDRAM controller

Bring-up clock is the shipping domain: at or below the ICS570 output, CL=3, until the marking on the installed chip is recorded. A −7 grade is 143 MHz CL=3. It is not a license to run CL=2 at 106 MHz.

The controller initializes the device before the CPU is released from reset. Refresh runs during the reset clamp if a shadow is supposed to survive a warm reboot. Burst length is 4 or 8 words, matching the shipping controller's stated modes. A cache line, when a cache exists, is an integer number of those bursts.

Bandwidth arithmetic, for later features, at a 16-bit port:

| Controller clock | Peak, before refresh | What fits |
| --- | --- | --- |
| 85 MHz | about 170 MB/s | CPU Fast RAM. Not 720p60 plus a writer |
| 106 MHz | about 213 MB/s | 720p60 RGB565 scanout is about 111 MB/s. Scanout plus a full-frame writer is about 222 MB/s and does not fit |
| 142 MHz | about 284 MB/s | Scanout plus one writer fits only with refresh and CPU refill counted, and only after the grade is confirmed |

Library rates above the peak of the clock in use are datapath issue rates. They are not `z.library` or `amissl.library` throughput.

## Decoder requirements

- One address decoder, used by the CPU and by any later DMA, so the two cannot disagree about which window is motherboard space.
- OVL is a decoder input, sampled from the CIA write path, not from a CPU general-purpose register.
- Motherboard cycles are identified before cache lookup. A Chip RAM address must not allocate a cache line.
- A31–A24 are masked for the motherboard decision and are significant for `$08000000`.
- Unmapped 32-bit addresses above the Fast RAM window do not alias into `$200000`. They bus-error, or they are left unmapped and documented. Silent aliasing will be found by the first buggy program, in the form of corrupted Fast RAM.
