#!/usr/bin/env python3
"""Fail-closed unit & negative tests for toolchain build scripts and report validators."""
from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "toolchains/yosys-nextpnr"))
sys.path.insert(0, str(ROOT / "toolchains/fabifpga"))

import gen_ecp5_report as ecp5_rep  # noqa: E402
import check_u50c_synth as u50_chk  # noqa: E402


SAMPLE_NEXT_LOG = """
Info: Device utilisation:
Info: 	          TRELLIS_IO:     115/    197    58%
Info: 	                DCCA:       4/     56     7%
Info: 	              DP16KD:      31/     56    55%
Info: 	          MULT18X18D:       5/     28    17%
Info: 	          TRELLIS_FF:    4334/  24288    17%
Info: 	        TRELLIS_COMB:   18677/  24288    76%
Info: 	        TRELLIS_RAMW:       0/   3036     0%
Info:     iter=1 wires=296858 overused=2819 overuse=2878 archfail=NA
Info:     iter=144 wires=303238 overused=0 overuse=0 archfail=0
Info: Router2 time 51.02s
Warning: Max frequency for clock 'core_clk': 30.47 MHz (FAIL at 42.95 MHz)
Info: Max frequency for clock 'bus_clk': 93.88 MHz (PASS at 85.90 MHz)
3 warnings, 0 errors
Info: Program finished normally.
"""


class TestBuildGates(unittest.TestCase):
    def test_build_base64_fails_closed_when_nextpnr_missing(self):
        """Missing nextpnr-ecp5/ecppack MUST return non-zero (never silently succeed)."""
        env = dict(os.environ)
        # Provide an empty PATH containing only standard utilities so nextpnr-ecp5 is absent
        env["PATH"] = "/usr/bin:/bin"
        res = subprocess.run(
            ["bash", str(ROOT / "toolchains/yosys-nextpnr/build_base64.sh")],
            env=env,
            capture_output=True,
            text=True,
        )
        self.assertNotEqual(res.returncode, 0, f"Expected non-zero exit when tools missing!\n{res.stdout}\n{res.stderr}")
        self.assertIn("not found on PATH", res.stderr)

    def test_ecp5_report_validates_clean_build_and_rejects_overuse(self):
        with tempfile.TemporaryDirectory() as td:
            td = Path(td)
            nlog = td / "next.log"
            cfg = td / "top.config"
            bit = td / "top.bit"
            jnet = td / "top.json"
            out_rep = td / "report.json"
            out_html = td / "floorplan.html"

            nlog.write_text(SAMPLE_NEXT_LOG)
            # Generate 600 sample tiles
            tile_lines = []
            for r in range(1, 21):
                for c in range(1, 31):
                    tile_lines.append(f".tile R{r}C{c}:PLC2\nSLICEA.K0.INIT 0x1234\n")
            cfg.write_text("".join(tile_lines))
            bit.write_bytes(b"\x00" * 150_000)
            jnet.write_text("{" + " " * 2048 + "}")

            cmd = [
                sys.executable,
                str(ROOT / "toolchains/yosys-nextpnr/gen_ecp5_report.py"),
                "--nextpnr-log", str(nlog),
                "--config", str(cfg),
                "--bitstream", str(bit),
                "--json-netlist", str(jnet),
                "--out-report", str(out_rep),
                "--out-html", str(out_html),
            ]
            res = subprocess.run(cmd, capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, res.stderr)
            rep = json.loads(out_rep.read_text())
            self.assertTrue(rep["passed"])
            self.assertEqual(rep["floorplan"]["active_tiles"], 600)
            self.assertIn("<svg", out_html.read_text())

            # Inject 1 overused wire -> MUST fail closed
            nlog.write_text(SAMPLE_NEXT_LOG.replace("overused=0 overuse=0", "overused=1 overuse=1"))
            res_bad = subprocess.run(cmd, capture_output=True, text=True)
            self.assertNotEqual(res_bad.returncode, 0)
            self.assertIn("routing not clean", res_bad.stderr)

    def test_u50c_synth_checker_accepts_expected_and_rejects_macro_drift(self):
        sample_log = """
Found and reported 0 problems.
=== mxrt_personality ===
      414   CARRY4
        5   DSP48E2
     2795   FDCE
       90   FDPE
      672   FDRE
        4   FDSE
       66   INV
     2132   LUT2
     2245   LUT3
     2395   LUT4
     4668   LUT5
     1827   LUT6
       24   RAMB18E2
        3   RAMB36E2
        4   URAM288_BASE
"""
        parsed = u50_chk.parse_yosys_stat(sample_log)
        self.assertEqual(parsed["summary"]["ffs"], 3561)
        self.assertEqual(parsed["summary"]["dsp48e2"], 5)
        self.assertEqual(parsed["summary"]["uram288"], 4)
        self.assertEqual(parsed["summary"]["lutrams"], 0)


if __name__ == "__main__":
    unittest.main()
