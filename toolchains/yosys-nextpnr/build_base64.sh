#!/usr/bin/env bash
# End-to-end Base64 Rev C (LFE5U-25F-6BG256C) build using independently available
# open-source FPGA tools: Yosys + nextpnr-ecp5 + Project Trellis ecppack.
#
# Fails closed if any required tool or output artifact is missing, or if routing,
# resource, timing, or bitstream verification gates fail.
# Pass `--synth-only` explicitly to run synthesis without P&R/bitstream packing.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${OUT_DIR:-$ROOT/build/ecp5}"
SEED="${SEED:-5}"
LPF="${LPF:-$ROOT/constraints/base64_revc_related.lpf}"
SYNTH_ONLY=0

for arg in "$@"; do
    case "$arg" in
        --synth-only) SYNTH_ONLY=1 ;;
        -h|--help)
            echo "Usage: $0 [--synth-only]"
            echo "Env: SEED=5 LPF=... OUT_DIR=..."
            exit 0
            ;;
        *)
            echo "ERROR: unknown argument '$arg'" >&2
            exit 2
            ;;
    esac
done

require_tool() {
    if ! command -v "$1" >/dev/null 2>&1; then
        echo "ERROR: required tool '$1' not found on PATH." >&2
        exit 127
    fi
}

require_tool python3
require_tool yosys
if [[ "$SYNTH_ONLY" -eq 0 ]]; then
    require_tool nextpnr-ecp5
    require_tool ecppack
fi

mkdir -p "$OUT" "$ROOT/build/ecp5"
cd "$ROOT"

echo "[1/5] Verifying Base64 Rev C 115-ball LPF constraints..."
python3 constraints/check_lpf.py

echo "[2/5] Synthesizing fabim68k_top for ECP5-25F with Yosys..."
yosys -q -l "$OUT/yosys.log" -s toolchains/yosys-nextpnr/synth_ecp5.ys
if [[ ! -s "$ROOT/build/ecp5/fabim68k_top.json" ]]; then
    echo "ERROR: Yosys did not produce non-empty build/ecp5/fabim68k_top.json" >&2
    exit 1
fi
if [[ "$OUT" != "$ROOT/build/ecp5" ]]; then
    cp "$ROOT/build/ecp5/fabim68k_top.json" "$OUT/fabim68k_top.json"
fi

if [[ "$SYNTH_ONLY" -eq 1 ]]; then
    echo "SYNTH_ONLY PASS: $OUT/fabim68k_top.json"
    exit 0
fi

echo "[3/5] Placing and routing with nextpnr-ecp5 (seed=$SEED, router2)..."
nextpnr-ecp5 \
    --25k --package CABGA256 --speed 6 \
    --seed "$SEED" \
    --router router2 --router2-alt-weights \
    --timing-allow-fail \
    --json "$OUT/fabim68k_top.json" \
    --lpf "$LPF" \
    --textcfg "$OUT/fabim68k_top.config" \
    --report "$OUT/nextpnr_report.json" \
    --log "$OUT/nextpnr.log"

if [[ ! -s "$OUT/fabim68k_top.config" ]]; then
    echo "ERROR: nextpnr-ecp5 did not produce non-empty $OUT/fabim68k_top.config" >&2
    exit 1
fi

echo "[4/5] Packing compressed bitstream with ecppack..."
ecppack --compress "$OUT/fabim68k_top.config" "$OUT/fabim68k_top.bit"
if [[ ! -s "$OUT/fabim68k_top.bit" ]]; then
    echo "ERROR: ecppack did not produce non-empty $OUT/fabim68k_top.bit" >&2
    exit 1
fi

echo "[5/5] Verifying routing, resource budget, bitstream, and generating floorplan report..."
python3 toolchains/yosys-nextpnr/gen_ecp5_report.py \
    --nextpnr-log "$OUT/nextpnr.log" \
    --config "$OUT/fabim68k_top.config" \
    --bitstream "$OUT/fabim68k_top.bit" \
    --json-netlist "$OUT/fabim68k_top.json" \
    --out-report "$OUT/build_report.json" \
    --out-html "$OUT/ecp5_floorplan.html" \
    --seed "$SEED"

echo "DONE: $OUT/fabim68k_top.bit (report: $OUT/build_report.json, floorplan: $OUT/ecp5_floorplan.html)"
