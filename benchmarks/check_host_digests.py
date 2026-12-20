#!/usr/bin/env python3
"""Verify host reference benchmark digests against benchmarks/golden.json."""
import json
import re
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
GOLDEN = json.loads((HERE / "golden.json").read_text(encoding="utf-8"))["workloads"]
PROGS = sys.argv[1:] or ["dhrystone", "coremark", "raytracer", "crypto_lz4", "forth"]

for prog in PROGS:
    exe = HERE / "build" / f"{prog}_host"
    res = subprocess.run([str(exe)], capture_output=True, text=True)
    m = re.search(r"\[HOST_DIGEST\]\s+(0x[0-9a-fA-F]+)", res.stdout)
    got = m.group(1).lower() if m else None
    want = GOLDEN[prog]["digest"].lower()
    if got != want:
        print(f"FAIL: {prog} got {got}, expected {want}\n{res.stdout}", file=sys.stderr)
        sys.exit(1)
    print(f"  [PASS] {prog:12s} host reference digest == {got}")

print(f"ALL {len(PROGS)} HOST REFERENCE DIGESTS MATCH golden.json.")
