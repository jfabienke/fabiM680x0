#!/usr/bin/env bash
# End-to-end Base64 Rev C (LFE5U-25F-6BG256C) build using Yosys + fabiFPGA Rust/GPU PnR.
# External `.fabidev` chipdb files live outside this repository; pass FABIFPGA_ECP5_DB.
# Fails closed if any required tool, chipdb, or output artifact is missing.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${OUT_DIR:-$ROOT/build/fabifpga-ecp5}"
SEED="${SEED:-5}"
FABIFPGA_BIN="${FABIFPGA_BIN:-fabifpga}"
LPF="${LPF:-$ROOT/constraints/base64_revc_related.lpf}"
NO_PACK=0

for arg in "$@"; do
    case "$arg" in
        --no-pack) NO_PACK=1 ;;
        -h|--help)
            echo "Usage: FABIFPGA_ECP5_DB=/path/to/lfe5u25f_cabga256_s6.fabidev $0 [--no-pack]"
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

if [[ -z "${FABIFPGA_ECP5_DB:-}" || ! -f "${FABIFPGA_ECP5_DB}" ]]; then
    echo "ERROR: set FABIFPGA_ECP5_DB to an existing lfe5u25f_cabga256_s6.fabidev file." >&2
    exit 2
fi

require_tool python3
require_tool yosys
require_tool "$FABIFPGA_BIN"
if [[ "$NO_PACK" -eq 0 ]]; then
    require_tool ecppack
fi

mkdir -p "$OUT" "$ROOT/build/ecp5"
cd "$ROOT"

python3 constraints/check_lpf.py
yosys -q -l "$OUT/yosys.log" -s toolchains/yosys-nextpnr/synth_ecp5.ys
if [[ ! -s "$ROOT/build/ecp5/fabim68k_top.json" ]]; then
    echo "ERROR: Yosys did not produce build/ecp5/fabim68k_top.json" >&2
    exit 1
fi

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

for f in "$OUT/fabim68k_top.config" "$OUT/fabim68k_top.timing.txt" "$OUT/fabim68k_top.viz.html"; do
    if [[ ! -s "$f" ]]; then
        echo "ERROR: missing or empty fabiFPGA output artifact: $f" >&2
        exit 1
    fi
done

if [[ "$NO_PACK" -eq 0 ]]; then
    ecppack --compress "$OUT/fabim68k_top.config" "$OUT/fabim68k_top.bit"
    if [[ ! -s "$OUT/fabim68k_top.bit" ]]; then
        echo "ERROR: ecppack did not produce non-empty $OUT/fabim68k_top.bit" >&2
        exit 1
    fi
fi

echo "DONE: $OUT/fabim68k_top.config (visualizer: $OUT/fabim68k_top.viz.html)"
