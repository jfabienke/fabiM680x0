#!/usr/bin/env bash
# End-to-end Base64 Rev C (LFE5U-25F-6BG256C) build using independently available
# open-source FPGA tools: Yosys + nextpnr-ecp5 + Project Trellis ecppack.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$ROOT/build/ecp5"
SEED="${SEED:-5}"
LPF="${LPF:-$ROOT/constraints/base64_revc_related.lpf}"

mkdir -p "$OUT"
cd "$ROOT"

echo "[1/4] Verifying Base64 Rev C 115-ball LPF constraints..."
python3 constraints/check_lpf.py

echo "[2/4] Synthesizing fabim68k_top for ECP5-25F with Yosys..."
yosys -q -l "$OUT/yosys.log" -s toolchains/yosys-nextpnr/synth_ecp5.ys

if ! command -v nextpnr-ecp5 >/dev/null 2>&1; then
    echo "NOTE: nextpnr-ecp5 not found on PATH; synthesis netlist written to $OUT/fabim68k_top.json" >&2
    exit 0
fi

echo "[3/4] Placing and routing with nextpnr-ecp5 (seed=$SEED)..."
nextpnr-ecp5 \
    --25k --package CABGA256 --speed 6 \
    --seed "$SEED" \
    --json "$OUT/fabim68k_top.json" \
    --lpf "$LPF" \
    --textcfg "$OUT/fabim68k_top.config" \
    --log "$OUT/nextpnr.log"

if command -v ecppack >/dev/null 2>&1; then
    echo "[4/4] Packing bitstream with ecppack..."
    ecppack --compress "$OUT/fabim68k_top.config" "$OUT/fabim68k_top.bit"
    echo "DONE: $OUT/fabim68k_top.bit"
else
    echo "NOTE: ecppack not found on PATH; routed config written to $OUT/fabim68k_top.config" >&2
fi
