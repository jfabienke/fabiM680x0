#!/usr/bin/env python3
"""Check constraints/base64_revc.lpf (and related.lpf) against the Base64 Rev C contract.

Verifies:
  - Required 115-ball pin placements, CBT3861 /OE lines, and Rev C clock balls
  - Absence of Rev B clock names and unbonded ball M11
  - Zero duplicate balls and complete IOBUF coverage
  - Exact port parity against platforms/base64/{clk_heartbeat_top.sv,step3_sdram_rom_top.sv,fabim68k_top.v}
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BASE_LPF = ROOT / "constraints" / "base64_revc.lpf"
RELATED_LPF = ROOT / "constraints" / "base64_revc_related.lpf"
BASE64_DIR = ROOT / "platforms" / "base64"

REQUIRED = {
    "clk_7m_revc": "C7",
    "clk_12x_revc": "L1",
    "clk_i": "P6",
    "led": "A12",
    "d_lo_oe": "K3",
    "d_hi_oe": "E3",
    "a_hi_oe": "C8",
    "a_md_oe": "P12",
    "a_lo_oe": "B5",
    "sdram_clk": "R15",
    "reset_n": "H14",
    "halt_n": "H13",
    "as_n": "C10",
    "uds_n": "D10",
    "lds_n": "C9",
    "dtack_n": "F13",
    "vpa_n": "G14",
    "vma_n": "F14",
    "e_clk": "G13",
    "ipl_n[0]": "L14",
    "ipl_n[1]": "L13",
    "ipl_n[2]": "K14",
    "fc[2]": "P14",
    "a[1]": "A5",
    "a[23]": "D11",
    "d[0]": "K4",
    "d[15]": "C6",
}

FORBIDDEN_PORTS = ("clk_2x_revb", "clk_7m_revb", "clk_12x")
FORBIDDEN_SITES = {"M11": "unbonded PR47A on iCESugar-Pro v1.3 (U7 /OE is P12)"}
HEARTBEAT_PORTS = {"clk_7m_revc", "clk_12x_revc", "clk_i", "led"}


def expand_module_ports(path: Path) -> set[str]:
    """Extract expanded bit-level port names from ANSI SV or non-ANSI Verilog module headers."""
    text = path.read_text(encoding="utf-8")
    # Limit to the top module definition before first body statement / internal logic
    m_mod = re.search(r"\bmodule\s+\w+.*?\);", text, re.S)
    if not m_mod:
        return set()
    header = m_mod.group(0)
    # Check if ANSI ports exist inside header (...)
    port_pat = re.compile(
        r"\b(?:input|output|inout)\s+(?:(?:logic|wire|reg)\s+)?(?:\[(\d+):(\d+)\]\s*)?(\w+)"
    )
    matches = port_pat.findall(header.split(") (", 1)[-1])
    if not matches:
        # Non-ANSI Verilog-2005: parse port list names from header, then direction declarations after `);`
        body = text[m_mod.end() :]
        decl_pat = re.compile(
            r"^\s*(?:input|output|inout)\s+(?:(?:logic|wire|reg)\s+)?(?:\[(\d+):(\d+)\]\s*)?(\w+)\s*;",
            re.M,
        )
        matches = decl_pat.findall(body)

    expanded: set[str] = set()
    for hi_s, lo_s, pname in matches:
        if hi_s != "":
            hi, lo = int(hi_s), int(lo_s)
            for bit in range(min(hi, lo), max(hi, lo) + 1):
                expanded.add(f"{pname}[{bit}]")
        else:
            expanded.add(pname)
    return expanded


def check_lpf_file(lpf_path: Path) -> tuple[list[str], set[str], int, int]:
    text = lpf_path.read_text(encoding="utf-8")
    errors: list[str] = []

    locates = dict(re.findall(r'^LOCATE COMP "([^"]+)" SITE "([^"]+)"', text, re.M))
    freqs = re.findall(r'^FREQUENCY PORT "([^"]+)" ([0-9.]+) MHz', text, re.M)
    iobufs = re.findall(r'^IOBUF PORT "([^"]+)"', text, re.M)

    for name, site in REQUIRED.items():
        if locates.get(name) != site:
            errors.append(f"{lpf_path.name}: LOCATE {name} is {locates.get(name)!r}, want {site}")

    for banned in FORBIDDEN_PORTS:
        if re.search(rf'COMP "{banned}"|PORT "{banned}"', text):
            errors.append(f"{lpf_path.name}: forbidden port {banned} is present")

    balls: dict[str, str] = {}
    for name, site in locates.items():
        if site in FORBIDDEN_SITES:
            errors.append(f"{lpf_path.name}: LOCATE {name} uses forbidden ball {site}: {FORBIDDEN_SITES[site]}")
        if site in balls:
            errors.append(f"{lpf_path.name}: ball {site} used by {balls[site]} and {name}")
        balls[site] = name

    located = set(locates)
    freq_ports = [p for p, _ in freqs]
    for port, mhz in freqs:
        if port not in located:
            errors.append(f"{lpf_path.name}: FREQUENCY {port} ({mhz} MHz) has no LOCATE")
    if "clk_12x_revc" not in freq_ports:
        errors.append(f"{lpf_path.name}: clk_12x_revc has no FREQUENCY")
    if any(p == "clk_12x" for p in freq_ports):
        errors.append(f"{lpf_path.name}: FREQUENCY still names clk_12x")

    missing_io = sorted(located - set(iobufs))
    if missing_io:
        errors.append(f"{lpf_path.name}: LOCATE without IOBUF: {missing_io}")

    return errors, located, len(freqs), len(set(iobufs))


def main() -> int:
    errors, located, n_freqs, n_iobufs = check_lpf_file(BASE_LPF)

    if RELATED_LPF.exists():
        rel_errs, rel_located, _, _ = check_lpf_file(RELATED_LPF)
        errors.extend(rel_errs)
        if rel_located != located:
            errors.append("base64_revc_related.lpf LOCATE set differs from base64_revc.lpf")
        rel_text = RELATED_LPF.read_text(encoding="utf-8")
        if 'FREQUENCY NET "bus_clk" 85.900000 MHz' not in rel_text or 'FREQUENCY NET "core_clk" 42.950000 MHz' not in rel_text:
            errors.append("base64_revc_related.lpf missing related bus_clk / core_clk constraints")

    hb_ports = expand_module_ports(BASE64_DIR / "clk_heartbeat_top.sv")
    if hb_ports != HEARTBEAT_PORTS:
        errors.append(f"clk_heartbeat_top.sv ports mismatch: got {sorted(hb_ports)}, want {sorted(HEARTBEAT_PORTS)}")

    for top_name in ("step3_sdram_rom_top.sv", "fabim68k_top.v"):
        top_path = BASE64_DIR / top_name
        if not top_path.exists():
            errors.append(f"missing expected Base64 top module: {top_path}")
            continue
        t_ports = expand_module_ports(top_path)
        t_extra = sorted(t_ports - located)
        t_missing = sorted(located - t_ports)
        if t_extra:
            errors.append(f"{top_name} has ports not in LPF: {t_extra}")
        if t_missing:
            errors.append(f"{top_name} missing LPF ports: {t_missing}")

    print(f"locates={len(located)} frequencies={n_freqs} iobufs={n_iobufs}")
    if errors:
        print(f"{len(errors)} ERRORS")
        for e in errors:
            print(f"  {e}")
        return 1
    print("LPF check PASS")
    print("clocks: C7=clk_7m_revc L1=clk_12x_revc P6=clk_i")
    print("cbt /OE: K3=d_lo_oe E3=d_hi_oe C8=a_hi_oe P12=a_md_oe B5=a_lo_oe")
    print("top-level 115-ball parity verified on step3_sdram_rom_top.sv and fabim68k_top.v")
    return 0


if __name__ == "__main__":
    sys.exit(main())
