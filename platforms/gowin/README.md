# Gowin GW2A / GW5A Platform (Planned)

Planned platform target under ADR-0008 (P5a) to evaluate `fabiM680x0` on affordable Gowin FPGAs (`GW2A-18` / `GW5A` boards).

## Architectural Fit

- **Core RTL (`rtl/cpu/`, `rtl/cache/`):** Pure portable Verilog-2005 with inferred dual-port block RAM (`BSRAM`) and `16×16` multipliers (`MULT18X18`) — requires zero changes to `cpu68ec030` or `m68k_cache_subsys`.
- **Expected Memory/DSP Needs:** `31` block RAMs (`8 KB` I$, `8 KB` D$, 4-port EBR register file, decode/state ROMs) and `5` `18×18` DSP multipliers, fitting comfortably on `GW2A-18` (`46` BSRAM, `48` DSP) and `GW5A` devices.
- **Provenance Policy:** External device databases (such as Project Apicula) are never vendored into `fabiM680x0`.
