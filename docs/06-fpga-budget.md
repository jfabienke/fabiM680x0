# FPGA budget: LFE5U-25F-6BG256C

Numbers in this document are datasheet and toolchain capacity facts for the LFE5U-25F-6BG256C die and the initial bring-up ceilings. For measured synthesis and place-and-route utilization of the current canonical `reply-tag` implementation (`18,335 – 18,677` LUT4, `4,334` FF, `31` `DP16KD` EBR, `5` `MULT18X18D` DSP, `0` distributed RAM), see [architecture-and-status.md](architecture-and-status.md).

## What the die contains

From FPGA-DS-02012 and the Project Trellis LFE5U-25F database:

| Resource | Count | Where it sits |
| --- | --- | --- |
| PFU | 3,036 | Logic array, 50 rows × 72 columns in the Trellis grid (rows 0–50, columns 0–72) |
| LUT4 | 24,288 | 4 slices × 2 LUT4 per PFU |
| Slice flip-flops | 24,288 | Same slices |
| sysDSP | 28 × `MULT18X18D` | One row. Trellis row 13. The LFE5U-45 is the first device with two DSP rows |
| sysMEM EBR | 56 × `DP16KD` (18 Kb each, 1,008 Kb) | One row. Trellis row 25. 56 blocks, not two banks at rows 19 and 37 |
| PLL | 2 × EHXPLLL | Corners. VCO 400–800 MHz. fIN minimum 8 MHz. fPFD minimum 10 MHz. fOUT up to 400 MHz |
| SERDES | none | LFE5U, not LFE5UM. HDMI at 742.5 Mbit/s is a fabric-and-DDR experiment if it is attempted at all |

"DSP Row 1 / EBR Row 19" and "DSP Row 2 / EBR Row 37" are the larger die. Constraining a design to those rows on this part fails, or silently places everything in rows 13 and 25. Floorplanning for this device means regions along the single DSP row and the single EBR row, plus the logic above and below them. It does not mean two datapaths in two rows.

Horizontal congestion is the binding constraint once EBR and DSP use is high. All 56 EBRs share the CIB routing of row 25. All 28 multipliers share row 13. Leaving half the LUT4s free elsewhere on the die does not add wires to those rows.

## How to count a design

### Distributed RAM

A `TRELLIS_DPR16X4` is a 16×4 pseudo-dual-port LUT RAM: 64 bits. One LUT4 holds 16 bits, so the storage is 4 LUT4s. nextpnr's `pack_dram()` then adds a `TRELLIS_RAMW` and placement blockers. The practical cost is about 6 LUT sites and 3 slices of one PFU. The fourth slice of that PFU can still take unrelated logic.

Lattice's datasheet lists a 16×4 pseudo-dual-port at 6 slices. That is the pessimistic packing. The nextpnr packing is the one to quote when the flow is nextpnr, and the report to quote after place is the nextpnr utilization report.

Do not budget a `DPR16X4` at 3 LUT4s. That figure counts a write-strobe LUT and forgets that 64 bits do not fit in 2 LUT4s. At 504 blocks the error is 1,512 LUT4s versus about 3,024 sites.

### Block RAM and DSP

- `DP16KD` with `REGMODE=OUTREG` is the right default for a cache that has a stage available to absorb the output register. Clock-to-out drops. The access then takes the address stage plus the data stage. That is a real technique. It is not a 250 MHz guarantee on −6 once routing to row 25 is included.
- `MULT18X18D` on −6, all registers used, is characterized around 225 MHz in the updated family table. A multiplier followed by a 103-bit fabric carry chain is not characterized at that frequency. The chain dominates.
- A 103-bit `CCU2C` add is about 52 slices of carry. On −6 that carry alone is on the order of a 4.7 ns period. Split it. A carry-save latch at the midpoint, with the upper half in the next cycle, is the structure that has a chance above 100 MHz. A single-cycle 103-bit add at 212 MHz does not.
- Input registers on the DSP hide a mux in the previous cycle. They do not make the mux free in the multiplier's own cycle.

### Timing reports

A slack table computed as `period − assumed delay` is not a timing report. The report is `nextpnr-ecp5` or Diamond, on this netlist, at a named constraint.

`syn_maxfan` is ignored by Yosys and nextpnr. A high-fanout stall or hit signal is replicated in the source, or it is left to the tool and the timing report shows the real fanout.

The shipping fx68k build is the calibration point for this board and this speed grade: about +0.06 ns at 85.9 MHz on a good Diamond placement, with run-to-run variance larger than the slack. Path-based placement made that design fail. Those strategy notes are in the upstream `fx68k/README.md` and are the starting point for a Diamond build of this project.

## What the baseline may spend

These are ceilings for the first boot, not a synthesis result. They exist so a cache or an FPU does not get drawn into the bring-up bitstream.

| Block | Ceiling in the first cached CPU | Reason |
| --- | --- | --- |
| DSP | 0 | Integer multiply can be iterative until a timing report exists. A 4-DSP multiplier is a later patch |
| EBR | well under 56 | I-cache and D-cache, if present, plus a microcode ROM. Leave a margin so the row is routable |
| Distributed RAM | whatever nextpnr actually packs | Quote the report. A register file in `DPR16X4` is appropriate. A 64-entry BTB is appropriate later |
| Socket I/O | the LPF | No new pins |

A later FPU that wants 8 multipliers and a later GPU that wants 14 are sharing one row of 28. They can be time-multiplexed. They cannot be floorplanned into two rows. A design that needs both live in the same cycle has to say which multipliers are whose, and the sum has to be ≤ 28, and the routing has to close. The rejected spec's 6 + 8 + 14 = 28 assumed two rows and a free carry chain. Both assumptions are false.

EBR consumers from the rejected spec, added together: 10 I-cache + 10 D-cache + 1 microcode + 2 FPU tables + 3 boot + 16 GPU + 9 coprocessors = 52, plus a Deflate window of 16 that does not fit in the remaining 4. That sum is why coprocessors are not in the baseline. A 32 KB Deflate window is 16 `DP16KD` by itself.

## Speed grade

The part on the module is −6, the slowest commercial grade. Datasheet register-to-register figures are often published for −8 only. Derate them. Do not copy a −8 16-bit counter fMAX into a −6 constraint.

The SDRAM is a separate speed grade from the FPGA. Record the IS42S16160B marking next to any controller constraint above 85 MHz.

## I/O electrical limits

Absolute maximum on an ECP5 I/O is −0.5 V to 3.63 V. The device is not 5 V tolerant. LVCMOS33 is characterized to about 150 MHz. Socket pins stay at the shipping `LVTTL33` standard. SDRAM pins stay `LVCMOS33`, drive 4, fast slew.

`LVCMOS33D` at drive 8 is not an HDMI PHY. This part has no SERDES. 720p60 TMDS is 742.5 Mbit/s per lane. That is out of scope until the baseline boots and until the carrier has differential pairs assigned. See [08-rejected-claims.md](08-rejected-claims.md).
