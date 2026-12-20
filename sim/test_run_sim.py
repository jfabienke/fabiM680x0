#!/usr/bin/env python3
"""Fail-closed tests for sim/run_sim.py and static check banning $finish(1) in sim/."""
from __future__ import annotations

import re
import subprocess
import tempfile
import unittest
from pathlib import Path

import run_sim

SIM_DIR = Path(__file__).resolve().parent


class TestSimRunnerFailClosed(unittest.TestCase):
    def test_no_nonzero_finish_in_any_testbench(self):
        """Ensure no testbench uses $finish(1) which exits 0 under Icarus Verilog."""
        pat = re.compile(r"\$finish\s*\(\s*[1-9]\d*\s*\)")
        offenders = []
        for p in sorted(SIM_DIR.glob("tb_*.*v")):
            for idx, ln in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
                if pat.search(ln):
                    offenders.append(f"{p.name}:{idx}: {ln.strip()}")
        self.assertEqual(offenders, [], f"Found forbidden $finish(non-zero): {offenders}")

    def test_rejects_nonzero_exit_even_with_pass_banner(self):
        errs = run_sim.check_output("tb_cpu68ec030", "PASS: tb_cpu68ec030 (63 checks passed)\n", 1)
        self.assertTrue(any("non-zero exit code" in e for e in errs))

    def test_rejects_fail_line_even_with_zero_exit(self):
        errs = run_sim.check_output("tb_cpu68ec030", "FAIL: tb_cpu68ec030 (1 failed, 62 passed)\n", 0)
        self.assertTrue(any("error line" in e for e in errs))
        self.assertTrue(any("expected banner" in e for e in errs))

    def test_rejects_missing_pass_banner(self):
        errs = run_sim.check_output("tb_step4_boot", "halfway done\n", 0, check_half=True)
        self.assertTrue(any("expected banner" in e for e in errs))
        self.assertTrue(any("HALF reply" in e for e in errs))

    def test_accepts_valid_half_rate_output(self):
        out = "PASS: tb_step4_boot (32 checks passed)\nHALF fast=73/73 held=42 bridge=1272/1272 held=63\n"
        self.assertEqual(run_sim.check_output("tb_step4_boot", out, 0, check_half=True), [])

    def test_injected_fatal_propagates_nonzero_through_iverilog_and_runner(self):
        """End-to-end negative test: a real $fatal(1) inside Icarus must fail non-zero."""
        with tempfile.TemporaryDirectory() as td:
            td = Path(td)
            tb = td / "tb_neg.sv"
            vvp = td / "tb_neg.vvp"
            tb.write_text('module tb_neg; initial begin $fatal(1, "FAIL: injected fault"); end endmodule\n')
            subprocess.run(["iverilog", "-g2012", "-s", "tb_neg", "-o", str(vvp), str(tb)], check=True)
            res = subprocess.run(
                ["python3", str(SIM_DIR / "run_sim.py"), "--suite", "tb_neg", "--expect-banner", "PASS", str(vvp)],
                capture_output=True,
                text=True,
            )
            self.assertNotEqual(res.returncode, 0, "Expected non-zero exit on injected $fatal(1)")


if __name__ == "__main__":
    unittest.main()
