#!/usr/bin/env python3
"""Verify standalone UltraScale+ (Alveo U50C) Yosys synthesis stats and emit JSON report."""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from pathlib import Path

EXPECTED_EXACT = {
    "DSP48E2": 5,
    "RAMB18E2": 24,
    "RAMB36E2": 2,
    "URAM288_BASE": 4,
}


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def parse_yosys_stat(text: str) -> dict:
    # Locate the top-level mxrt_personality stat block
    marker = "=== mxrt_personality ==="
    idx = text.rfind(marker)
    block = text[idx:] if idx != -1 else text
    cells: dict[str, int] = {}
    for m in re.finditer(r"^\s+(\d+)\s+([A-Z0-9_]+)\s*$", block, re.M):
        cells[m.group(2)] = int(m.group(1))
    ffs = sum(cells.get(k, 0) for k in ("FDCE", "FDPE", "FDRE", "FDSE"))
    luts = sum(cells.get(k, 0) for k in ("LUT1", "LUT2", "LUT3", "LUT4", "LUT5", "LUT6", "INV"))
    lutrams = sum(v for k, v in cells.items() if k.startswith(("RAM32", "RAM64", "RAM128", "RAM256", "SRL")))
    zero_problems = "Found and reported 0 problems." in text
    return {
        "check_zero_problems": zero_problems,
        "cells": cells,
        "summary": {
            "luts": luts,
            "ffs": ffs,
            "carry4": cells.get("CARRY4", 0),
            "ramb18": cells.get("RAMB18E2", 0),
            "ramb36": cells.get("RAMB36E2", 0),
            "uram288": cells.get("URAM288_BASE", 0),
            "dsp48e2": cells.get("DSP48E2", 0),
            "lutrams": lutrams,
        },
    }


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--log", type=Path, required=True)
    ap.add_argument("--json-netlist", type=Path, required=True)
    ap.add_argument("--out-report", type=Path, required=True)
    ap.add_argument("--max-luts", type=int, default=14500)
    ap.add_argument("--expected-ffs", type=int, default=3560)
    args = ap.parse_args()

    errors: list[str] = []
    if not args.log.is_file():
        errors.append(f"missing Yosys log: {args.log}")
    if not args.json_netlist.is_file() or args.json_netlist.stat().st_size < 100_000:
        errors.append(f"missing or truncated netlist JSON: {args.json_netlist}")
    if errors:
        for e in errors:
            print(f"U50C_SYNTH FAIL: {e}", file=sys.stderr)
        return 1

    parsed = parse_yosys_stat(args.log.read_text(encoding="utf-8", errors="replace"))
    cells = parsed["cells"]
    summary = parsed["summary"]

    if not parsed["check_zero_problems"]:
        errors.append("Yosys check pass did not report 0 problems")
    for cell_type, want in EXPECTED_EXACT.items():
        got = cells.get(cell_type, 0)
        if got != want:
            errors.append(f"{cell_type}={got}, expected {want}")
    if summary["lutrams"] != 0:
        errors.append(f"unexpected distributed LUTRAM/SRL cells: {summary['lutrams']}")
    if summary["ffs"] != args.expected_ffs:
        errors.append(f"FF count={summary['ffs']}, expected {args.expected_ffs}")
    if summary["luts"] <= 0 or summary["luts"] > args.max_luts:
        errors.append(f"LUT count={summary['luts']} outside (0, {args.max_luts}]")

    report = {
        "schema": "fabim680x0.u50c_synth_report.v1",
        "top": "mxrt_personality",
        "family": "xcup",
        "summary": summary,
        "netlist_json": {
            "path": args.json_netlist.name,
            "bytes": args.json_netlist.stat().st_size,
            "sha256": sha256_file(args.json_netlist),
        },
        "gate_errors": errors,
        "passed": len(errors) == 0,
    }
    args.out_report.parent.mkdir(parents=True, exist_ok=True)
    args.out_report.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")

    if errors:
        for e in errors:
            print(f"U50C_SYNTH FAIL: {e}", file=sys.stderr)
        return 1

    print(
        f"U50C_SYNTH PASS: LUTs={summary['luts']} FFs={summary['ffs']} CARRY4={summary['carry4']} "
        f"RAMB18={summary['ramb18']} RAMB36={summary['ramb36']} URAM={summary['uram288']} DSP={summary['dsp48e2']}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
