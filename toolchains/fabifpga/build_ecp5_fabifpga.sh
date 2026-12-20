#!/usr/bin/env bash
# End-to-end Base64 Rev C (LFE5U-25F-6BG256C) build using Yosys + fabiFPGA Rust/GPU PnR.
# External `.fabidev` chipdb files live outside this repository; pass FABIFPGA_ECP5_DB.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$ROOT/build/fabifpga-ecp5"
SEED="${SEED:-5}"
FABIFPGA_BIN="${FABIFPGA_BIN:-fabifpga}"
LPF="${LPF:-$ROOT/constraints/base64_revc_related.lpf}"

if [[ -z "${FABIFPGA_ECP5_DB:-}" ]]; then
    echo "Usage: FABIFPGA_ECP5_DB=/path/to/lfe5u25f_cabga256_s6.fabidev $0" >&2
    exit 2
fi

mkdir -p "$OUT" "$ROOT/build/ecp5"
cd "$ROOT"

python3 constraints/check_lpf.py
yosys -q -l "$OUT/yosys.log" -s toolchains/yosys-nextpnr/synth_ecp5.ys

"$FABIFPGA_BIN" pnr \
    --chipdb "$FABIFPGA_ECP5_DB" \
    --top fabim68k_top \
    --json "$ROOT/build/ecp5/fabim68k_top.json" \
    --lpf "$LPF" \
    --seed "$SEED" \
    --gpu all \
    --out-config "$OUT/fabim68k_top.config" \
    --out-timing "$OUT/fabim68k_top.timing.txt" \
    --out-viz-html "$OUT/fabim68k_top.viz.html"

if command -v ecppack >/dev/null 2>&1; then
    ecppack --compress "$OUT/fabim68k_top.config" "$OUT/fabim68k_top.bit"
fi
echo "DONE: $OUT/fabim68k_top.config (visualizer: $OUT/fabim68k_top.viz.html)"
