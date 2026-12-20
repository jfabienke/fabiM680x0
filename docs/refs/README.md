# Reference material

Extracts and pointers used by [`../docs/`](../docs/00-index.md). An extract is a working copy of facts checked while the design was written. The upstream file remains the authority. Licenses are noted per file. Do not treat an extract as a redistribution of the upstream repository.

| File | What it is |
| --- | --- |
| [sources.md](sources.md) | Bibliography: manuals, datasheets, repositories, and what each one is cited for |
| [base64-revc-pins.md](base64-revc-pins.md) | Socket, clock, and SDRAM balls extracted from the shipping constraint file |
| [lfe5u-25f-resources.md](lfe5u-25f-resources.md) | Device resources and the counting rules that caught the rejected budget |
| [m68000-bus-notes.md](m68000-bus-notes.md) | Bus, IACK, E-clock, and overlay notes the bridge is written against |
| [shipping-gateware.md](shipping-gateware.md) | What the existing Base64 gateware already implements, so the new design does not reinvent the map |
| [base64-bridge-comparison.md](base64-bridge-comparison.md) | Side-by-side comparison of the upstream `TG68k` bridge, `fx68k` 6× bridge, and `fabim68k`'s `m68k_bus_bridge.sv` |

Schematic PDFs and Lattice datasheets are not vendored. They are large, they are someone else's distribution, and a stale PDF in-tree will be quoted as if it were current. Links and document numbers are in [sources.md](sources.md).
