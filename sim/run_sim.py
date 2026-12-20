#!/usr/bin/env python3
"""Fail-closed Icarus Verilog simulation runner for fabiM680x0.

Enforces defense-in-depth beyond testbench $fatal(1) exit codes:
  1. Fails on non-zero vvp return code or timeout.
  2. Fails if any line matches FAIL / FATAL / ERROR (case-sensitive markers).
  3. Requires the exact expected PASS banner to appear once in output.
  4. Optionally verifies Base64 half-rate reply balance (`HALF fast=... bridge=...`).
"""
from __future__ import annotations

import argparse
import re
import subprocess
import sys
from pathlib import Path

EXPECTED_BANNERS: dict[str, str] = {
    "tb_clk_heartbeat": "ALL PASS",
    "tb_m68k_bus_bridge": "ALL BRIDGE TESTS PASS (32 socket cycles verified)",
    "tb_step3_sdram_rom": "ALL STEP 3 SDRAM + ROM FETCH TESTS PASS",
    "tb_zorro2_autoconfig": "tb_zorro2_autoconfig: PASS (34 checks)",
    "tb_cpu68ec030": "PASS: tb_cpu68ec030 (63 checks passed)",
    "tb_step4_boot": "PASS: tb_step4_boot (32 checks passed)",
    "tb_step5_cache": "PASS: tb_step5_cache (19 checks passed)",
    "tb_cache_races": "PASS 512 cache races",
    "tb_u50c_boot": "PASS: tb_u50c_boot (exact 195 MHz silicon signature matched: 280110 cycles, digest=0xd7d882a3)",
}

ERROR_RE = re.compile(r"(?:^|\b)(?:FAIL|FATAL|ERROR)(?:\b|:)")
HALF_RE = re.compile(r"^HALF fast=(\d+)/(\d+) held=(\d+) bridge=(\d+)/(\d+) held=(\d+)$")


def check_output(
    suite: str,
    stdout: str,
    returncode: int,
    *,
    expect_banner: str | None = None,
    check_half: bool = False,
) -> list[str]:
    """Validate simulation output and return a list of failure messages (empty = PASS)."""
    errors: list[str] = []
    if returncode != 0:
        errors.append(f"{suite}: non-zero exit code {returncode}")

    lines = stdout.splitlines()
    for ln in lines:
        if ERROR_RE.search(ln):
            errors.append(f"{suite}: error line in log: {ln}")
            if len(errors) >= 6:
                break

    banner = expect_banner if expect_banner is not None else EXPECTED_BANNERS.get(suite)
    if banner:
        hits = sum(1 for ln in lines if ln.strip() == banner)
        if hits != 1:
            errors.append(f"{suite}: expected banner {banner!r} exactly once, found {hits}")

    if suite == "tb_m68k_bus_bridge":
        if sum(1 for ln in lines if ln.strip() == "PASS phase_slip_cnt=0 across entire run") != 1:
            errors.append(f"{suite}: missing exact phase_slip_cnt=0 check")

    if check_half:
        half_lines = [ln.strip() for ln in lines if ln.startswith("HALF ")]
        if len(half_lines) != 1:
            errors.append(f"{suite}: expected 1 HALF reply summary, found {len(half_lines)}")
        else:
            m = HALF_RE.fullmatch(half_lines[0])
            if not m:
                errors.append(f"{suite}: malformed HALF summary: {half_lines[0]}")
            else:
                fast, sent, held, bridge, reqs, stored = map(int, m.groups())
                if fast != sent or bridge != reqs or min(fast, bridge) <= 0 or held > fast or stored > bridge:
                    errors.append(f"{suite}: unbalanced HALF reply counts: {half_lines[0]}")

    return errors


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--suite", required=True, help="Testbench module/suite name")
    ap.add_argument("--vvp", default="vvp", help="vvp executable path")
    ap.add_argument("--cwd", type=Path, default=None, help="Working directory for vvp")
    ap.add_argument("--expect-banner", default=None, help="Override expected PASS banner (empty string disables)")
    ap.add_argument("--check-half", action="store_true", help="Verify Base64 HALF reply balance")
    ap.add_argument("--timeout", type=int, default=300, help="Simulation timeout in seconds")
    ap.add_argument("vvp_file", type=Path, help="Compiled .vvp simulation image")
    ap.add_argument("plusargs", nargs="*", help="Optional +PLUSARGS passed to vvp")
    args = ap.parse_args(argv)

    cmd = [args.vvp, str(args.vvp_file), *args.plusargs]
    try:
        proc = subprocess.run(
            cmd,
            cwd=args.cwd,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=args.timeout,
        )
    except subprocess.TimeoutExpired as exc:
        print(f"FAIL: {args.suite} timed out after {args.timeout}s", file=sys.stderr)
        if exc.stdout:
            print(exc.stdout[-2000:], file=sys.stderr)
        return 124

    sys.stdout.write(proc.stdout)
    sys.stdout.flush()

    expect = None if args.expect_banner is None else (args.expect_banner or "")
    errs = check_output(
        args.suite,
        proc.stdout,
        proc.returncode,
        expect_banner=expect,
        check_half=args.check_half,
    )
    if errs:
        print(f"\nSIM_RUNNER FAILED ({args.suite}):", file=sys.stderr)
        for e in errs:
            print(f"  - {e}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
