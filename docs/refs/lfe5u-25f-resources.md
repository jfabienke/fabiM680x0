# LFE5U-25F resource notes

Working notes for [`../docs/06-fpga-budget.md`](../docs/06-fpga-budget.md). Confirm against FPGA-DS-02012 and the Trellis chipdb before a floorplan constraint is written. Datasheet revisions have moved the DSP fMAX table once already (the 2017 update).

## Device

| Item | Value | Source |
| --- | --- | --- |
| Part on the module | LFE5U-25F-6BG256C | iCESugar-pro, Base64 README |
| Speed grade | −6, slowest commercial | Part number. Derate any −8-only table |
| LUT4 | 24,288 | Family data sheet. Some Lattice pages round this to 24K |
| PFU | 3,036 | 4 slices each, 2 LUT4 + 2 FF per slice |
| Slice FFs | 24,288 | |
| Distributed RAM | 194,304 bits | PFU RAM mode, not a separate block |
| EBR | 56 × 18 Kb `DP16KD` = 1,008 Kb | One row |
| DSP | 28 × 18×18 `MULT18X18D` | One row. 14 sysDSP slices × 2 multipliers |
| PLL / DLL | 2 / 2 | |
| SERDES | none | LFE5U. LFE5UM is a different part and a different package |

## Floorplan

Project Trellis `devices.json` for this device: `max_row` 50, `max_col` 72.

| Structure | Devices that have it | This part |
| --- | --- | --- |
| DSP rows | LFE5-12 and LFE5-25: 1. LFE5-45: 2. LFE5-85: 3 | Trellis row 13. Tiles `MIB_DSP*` / `MIB2_DSP*` |
| EBR rows | One on this density | Trellis row 25. Tiles `MIB_EBR*` |
| Rows 19 and 37 | The LFE5U-45 grid | Do not appear in a legal LPF for this part |

All 28 multipliers share the routing into row 13. All 56 EBRs share the routing into row 25. A utilization report that shows 50% LUT4 free does not mean the design will route once those two rows are full.

## Distributed RAM cost

Lattice memory usage guide, 16×4:

| Mode | Datasheet slice cost |
| --- | --- |
| Single-port 16×4 | 3 slices |
| Pseudo-dual-port 16×4 | 6 slices |

`TRELLIS_DPR16X4` is the pseudo-dual-port primitive. 16×4 = 64 bits. A LUT4 stores 16 bits, so storage alone is 4 LUT4s (2 slices). nextpnr `pack_dram()` adds one `TRELLIS_RAMW` and two dummy COMB sites as placement blockers, clustered in the same PFU. Utilization accounting in that flow is 4 RAM LUT4s plus the RAMW sites, about 6 LUT sites, 3 slices. One slice of the PFU remains available for unrelated logic.

Budget used in the design docs: 6 LUT sites per `DPR16X4` when quoting nextpnr, 6 slices when quoting the datasheet. Never 3 LUT4s.

Worked example from the rejected spec: 504 blocks.

| Model | Cost |
| --- | --- |
| Rejected (3 LUT4 each) | 1,512 LUT4 |
| nextpnr site model (about 6) | about 3,024 LUT sites |
| Datasheet PDPR (6 slices) | 3,024 slices, which is 6,048 LUT4 sites if the whole slice is consumed |

The nextpnr model still fits in 24,288 LUT4s. It does not leave the "uncongested 50%" the rejected roll-up claimed, and LUT count is not the binding limit anyway.

## PLL

From FPGA-TN-02200, family-wide, not speed-grade dependent:

| Parameter | Limit |
| --- | --- |
| fVCO | 400–800 MHz |
| fIN | 8–400 MHz |
| fPFD | 10–400 MHz |
| fOUT | 3.125–400 MHz |

Socket 7.09 MHz is below fIN minimum. It is not a PLL reference. The ICS570 12× output on L1 (about 85–86 MHz) is a legal reference. Divide it if the phase detector would otherwise sit under 10 MHz. With `CLKI_DIV` = 2, 85 MHz / 2 = 42.5 MHz, which is inside the fPFD window.

A 20× or 30× VCO built by multiplying L1 further is arithmetic on top of the ICS570. It is legal only if every intermediate frequency is inside these limits and a timing report exists for the fabric. See the deferred table in [`../docs/01-design.md`](../docs/01-design.md).

## DSP and carry

| Fact | Consequence |
| --- | --- |
| −6 18×18 multiply, all pipeline registers, about 225 MHz in the updated family table | A multiplier-only path can be fast. A path that exits into fabric is a different constraint |
| `REG_INPUTA/B_CLK` and `REG_PIPELINE_CLK` | Use them. A mux in front of the input register is paid in the previous cycle |
| 103-bit `CCU2C` add | About 52 carry slices. On −6 this is a multi-cycle add above the shipping clock. Split at the midpoint |
| `DP16KD` `REGMODE=OUTREG` | Cuts clock-to-out versus unregistered output. Costs a stage. Does not move the EBR row closer to the logic |

## I/O

| Fact | Consequence |
| --- | --- |
| Absolute maximum on I/O and VCCIO, −0.5 V to 3.63 V | Not 5 V tolerant. The carrier's CBTD3861 is the protection |
| LVCMOS33 output characterization, about 150 MHz | Not a 371 MHz DDR HDMI bit clock |
| No SERDES on LFE5U | No CML HDMI PHY in the part |

## Counting checklist for the first real report

When a bitstream exists, replace the ceilings in the design doc with these lines from the tool, and delete the estimate:

- nextpnr: logic LUT4, RAM LUT4, `TRELLIS_RAMW`, flip-flops, `DP16KD`, `MULT18X18D`, PLL.
- Diamond: slice count, block RAM count, DSP count, and the worst slack at a named frequency.
- A collapsed design (tens of slices, `/RESET` held) means a `$readmemh` or a parameter went wrong. The shipping README documents that failure mode. Check it before debugging the Amiga.
