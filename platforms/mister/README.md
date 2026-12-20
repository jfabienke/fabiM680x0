# Intel Cyclone V / MiSTer DE10-Nano Platform (Planned)

Planned platform target under ADR-0008 (P5b) for Intel Cyclone V (`5CSEBA6U23I7`, Terasic DE10-Nano / MiSTer ecosystem).

## Objectives

1. **Same-Silicon 68k Comparative Benchmarking:** Synthesize and place-and-route `fabiM680x0` natively on `5CSEBA6U23I7` to measure ALM, register, M10K, DSP, and Fmax side-by-side against open 68k cores (`AP68020`, `AP68030`, `AP68040`, `AP68060`, `TG68K.C`, `fx68k`).
2. **Future MiSTer / Minimig-AGA Exploration:** Evaluate wrapping `cpu68ec030` + `m68k_cache_subsys` behind the Minimig-AGA memory/DMA interface with verified DMA write snooping.
3. **Provenance Policy:** External device databases (such as Mistral) and proprietary Quartus outputs are never vendored into `fabiM680x0`.
