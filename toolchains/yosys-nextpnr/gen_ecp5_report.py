#!/usr/bin/env python3
"""Parse Yosys + nextpnr-ecp5 logs, Trellis .config, and Lattice .bit to evaluate
separate Build, Resource Budget, and Hardware Qualification verdicts, and emit
machine-readable JSON + self-contained HTML5/SVG floorplan artifacts for CI."""
from __future__ import annotations

import argparse
import hashlib
import html
import json
import re
import sys
from pathlib import Path

ECP5_SYNC_PREAMBLE = b"\xff\xff\xbd\xb3"
LFE5U_25F_VERIFY_ID = b"\xe2\x00\x00\x00\x41\x11\x10\x43"


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def validate_ecp5_bitstream(path: Path, min_bytes: int = 100_000) -> tuple[list[str], dict]:
    """Validate Lattice ECP5-25F bitstream structure (rejects empty, all-zero, or wrong-part files)."""
    errors: list[str] = []
    if not path.is_file():
        return [f"missing ECP5 .bit bitstream: {path}"], {}

    data = path.read_bytes()
    size = len(data)
    if size < min_bytes:
        errors.append(f"ECP5 .bit bitstream too small ({size} B < {min_bytes} B): {path}")

    head = data[:4096]
    sync_off = head.find(ECP5_SYNC_PREAMBLE)
    idcode_off = head.find(LFE5U_25F_VERIFY_ID)
    if sync_off < 0:
        errors.append("ECP5 .bit missing Lattice sync preamble (0xFFFFBDB3) in header")
    if idcode_off < 0:
        errors.append("ECP5 .bit missing LFE5U-25F VERIFY_ID (0xE2000000 0x41111043) in header")

    unique_bytes = len(set(data))
    zero_ratio = (data.count(0) / size) if size else 1.0
    if unique_bytes < 64 or zero_ratio > 0.99:
        errors.append(
            f"ECP5 .bit payload appears degenerate (unique_bytes={unique_bytes}, zero_ratio={zero_ratio:.4f})"
        )

    meta = {
        "path": path.name,
        "bytes": size,
        "sha256": hashlib.sha256(data).hexdigest(),
        "sync_offset": sync_off,
        "idcode_offset": idcode_off,
        "unique_bytes": unique_bytes,
    }
    return errors, meta


def parse_yosys_log(text: str) -> dict:
    return {
        "abc_equivalent": "ABC: Networks are equivalent." in text,
        "check_zero_problems": "Found and reported 0 problems." in text,
    }


def parse_nextpnr_log(text: str) -> dict:
    util: dict[str, dict] = {}
    for m in re.finditer(r"Info:\s+(\w+):\s+(\d+)/\s*(\d+)\s+(\d+)%", text):
        name, used, avail, pct = m.group(1), int(m.group(2)), int(m.group(3)), int(m.group(4))
        util[name] = {"used": used, "available": avail, "pct": pct}

    iters = [
        {
            "iter": int(m.group(1)),
            "wires": int(m.group(2)),
            "overused": int(m.group(3)),
            "overuse": int(m.group(4)),
            "archfail": 0 if m.group(5) == "0" else m.group(5),
        }
        for m in re.finditer(
            r"iter=(\d+)\s+wires=(\d+)\s+overused=(\d+)\s+overuse=(\d+)\s+archfail=(\S+)", text
        )
    ]

    clocks: dict[str, dict] = {}
    for m in re.finditer(
        r"(?:Info|Warning):\s+Max frequency for clock\s+'([^']+)':\s+([\d.]+)\s+MHz\s+\((PASS|FAIL)\s+at\s+([\d.]+)\s+MHz\)",
        text,
    ):
        clocks[m.group(1)] = {
            "fmax_mhz": float(m.group(2)),
            "status": m.group(3),
            "target_mhz": float(m.group(4)),
        }

    m_rt = re.search(r"Router2 time\s+([\d.]+)s", text)
    m_err = re.search(r"(\d+)\s+warnings?,\s+(\d+)\s+errors?", text)
    finished = "Info: Program finished normally." in text
    last_iter = iters[-1] if iters else None
    route_clean = (
        finished
        and last_iter is not None
        and last_iter["overused"] == 0
        and last_iter["overuse"] == 0
        and last_iter["archfail"] == 0
    )

    return {
        "finished_normally": finished,
        "errors_reported": int(m_err.group(2)) if m_err else None,
        "warnings_reported": int(m_err.group(1)) if m_err else None,
        "router2_iterations": len(iters),
        "router2_time_s": float(m_rt.group(1)) if m_rt else None,
        "final_router_state": last_iter,
        "route_clean": route_clean,
        "utilization": util,
        "clocks": clocks,
    }


def parse_trellis_config_tiles(config_path: Path) -> dict:
    """Summarize active tiles and per-tile configuration density from a Trellis .config."""
    tile_re = re.compile(r"^\.tile\s+(\S+)")
    rc_re = re.compile(r"R(\d+)C(\d+)")
    tiles: dict[tuple[int, int], dict] = {}
    cur_rc: tuple[int, int] | None = None
    max_r, max_c = 50, 72

    with config_path.open("r", encoding="utf-8", errors="replace") as f:
        for raw in f:
            line = raw.strip()
            if not line or line.startswith("#"):
                continue
            m = tile_re.match(line)
            if m:
                tname = m.group(1)
                rc = rc_re.search(tname)
                if rc:
                    r, c = int(rc.group(1)), int(rc.group(2))
                    max_r = max(max_r, r)
                    max_c = max(max_c, c)
                    cur_rc = (r, c)
                    ttype = tname.split(":", 1)[1] if ":" in tname else tname
                    kind = "OTHER"
                    if "PLC" in ttype:
                        kind = "PLC2"
                    elif "EBR" in ttype or "MIB_EBR" in ttype:
                        kind = "EBR"
                    elif "DSP" in ttype:
                        kind = "DSP"
                    elif "PIC" in ttype or "PIO" in ttype:
                        kind = "PIO"
                    elif "CIB" in ttype:
                        kind = "CIB"
                    entry = tiles.setdefault(cur_rc, {"r": r, "c": c, "kind": kind, "entries": 0, "luts": 0, "ffs": 0})
                    if entry["kind"] in ("CIB", "OTHER") and kind not in ("CIB", "OTHER"):
                        entry["kind"] = kind
                else:
                    cur_rc = None
            elif cur_rc is not None:
                entry = tiles[cur_rc]
                entry["entries"] += 1
                if line.startswith("SLICE") and ".K" in line and ".INIT" in line:
                    entry["luts"] += 1
                elif line.startswith("SLICE") and ".REG" in line and ".USED" in line:
                    entry["ffs"] += 1

    return {"rows": max_r + 1, "cols": max_c + 1, "active_tiles": len(tiles), "tiles": list(tiles.values())}


def render_floorplan_html(report: dict, tile_map: dict, out_html: Path) -> None:
    cols = tile_map["cols"]
    rows = tile_map["rows"]
    cell = 11
    pad = 16
    svg_w = cols * cell + 2 * pad
    svg_h = rows * cell + 2 * pad

    rects = []
    for t in tile_map["tiles"]:
        x = pad + t["c"] * cell
        y = pad + t["r"] * cell
        kind = t["kind"]
        if kind == "EBR":
            color = "#f59e0b"
        elif kind == "DSP":
            color = "#ec4899"
        elif kind == "PIO":
            color = "#22c55e"
        elif kind == "PLC2":
            dens = min(1.0, max(0.18, (t["luts"] / 8.0) if t["luts"] else (t["entries"] / 40.0)))
            r_ch = int(20 + 36 * dens)
            g_ch = int(95 + 125 * dens)
            b_ch = int(165 + 85 * dens)
            color = f"rgb({r_ch},{g_ch},{b_ch})"
        elif kind == "CIB":
            color = "#1e293b"
        else:
            color = "#334155"
        title = html.escape(f"R{t['r']}C{t['c']} ({kind}) luts={t['luts']} entries={t['entries']}")
        rects.append(
            f'<rect x="{x}" y="{y}" width="{cell-1}" height="{cell-1}" rx="1.5" fill="{color}"><title>{title}</title></rect>'
        )

    util = report["nextpnr"]["utilization"]
    clocks = report["nextpnr"]["clocks"]
    v = report["verdicts"]

    def badge(ok: bool, yes: str = "PASS", no: str = "FAIL") -> str:
        cls = "pass" if ok else "fail"
        return f"<span class='badge {cls}'>{yes if ok else no}</span>"

    def util_row(label: str, key: str, limit: str = "") -> str:
        u = util.get(key, {"used": 0, "available": 1, "pct": 0})
        return (
            f"<tr><td>{html.escape(label)}</td><td>{u['used']:,} / {u['available']:,}</td>"
            f"<td>{html.escape(limit)}</td>"
            f"<td><div class='bar'><div style='width:{min(100, u['pct'])}%'></div></div> {u['pct']}%</td></tr>"
        )

    clk_rows = "".join(
        f"<tr><td><code>{html.escape(name)}</code></td><td>{info['fmax_mhz']:.2f} MHz</td>"
        f"<td>{info['target_mhz']:.2f} MHz</td><td class='{info['status'].lower()}'>{info['status']}</td></tr>"
        for name, info in sorted(clocks.items())
    )

    page = f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>fabiM680x0 ECP5-25F Floorplan &amp; Build Report</title>
<style>
  body {{ font-family: system-ui, -apple-system, sans-serif; background: #0f172a; color: #e2e8f0; margin: 24px; }}
  h1, h2 {{ margin: 0 0 12px 0; }}
  .meta {{ color: #94a3b8; font-size: 13px; margin-bottom: 12px; }}
  .verdicts {{ display: flex; flex-wrap: wrap; gap: 10px; margin-bottom: 18px; font-size: 13px; }}
  .badge {{ display: inline-block; padding: 3px 9px; border-radius: 999px; font-weight: 600; font-size: 12px; }}
  .badge.pass {{ background: #14532d; color: #86efac; border: 1px solid #22c55e; }}
  .badge.fail {{ background: #451a03; color: #fde68a; border: 1px solid #f59e0b; }}
  .grid {{ display: flex; flex-wrap: wrap; gap: 24px; align-items: flex-start; }}
  .card {{ background: #1e293b; border: 1px solid #334155; border-radius: 10px; padding: 16px; }}
  table {{ border-collapse: collapse; font-size: 13px; width: 100%; }}
  th, td {{ padding: 6px 10px; border-bottom: 1px solid #334155; text-align: left; }}
  .bar {{ display: inline-block; width: 100px; height: 8px; background: #0f172a; border-radius: 4px; overflow: hidden; vertical-align: middle; margin-right: 6px; }}
  .bar > div {{ height: 100%; background: #38bdf8; }}
  .pass {{ color: #4ade80; font-weight: 600; }}
  .fail {{ color: #fbbf24; font-weight: 600; }}
  .legend {{ display: flex; gap: 14px; font-size: 12px; margin-top: 10px; color: #cbd5e1; }}
  .sw {{ display: inline-block; width: 10px; height: 10px; border-radius: 2px; margin-right: 4px; vertical-align: middle; }}
</style>
</head>
<body>
<h1>fabiM680x0 — Lattice ECP5-25F (Base64 Rev C) Floorplan</h1>
<div class="meta">
  Part: <code>LFE5U-25F-6BG256C</code> &middot; Seed: <code>{report['seed']}</code> &middot;
  Router2 clean: <code>{report['nextpnr']['route_clean']}</code> ({report['nextpnr']['router2_iterations']} iters) &middot;
  Active tiles: <code>{tile_map['active_tiles']}</code> &middot;
  Bitstream: <code>{report['bitstream'].get('bytes', 0):,} B</code> (SHA-256 <code>{report['bitstream'].get('sha256', '')[:16]}…</code>)
</div>
<div class="verdicts">
  <span>Build: {badge(v['build_passed'])}</span>
  <span>Resource Budget: {badge(v['resource_budget_passed'])}</span>
  <span>CI Timing Floor: {badge(v['ci_timing_floor_passed'])}</span>
  <span>Hardware Qualified: {badge(v['hardware_qualified'], 'QUALIFIED', 'NOT QUALIFIED — DO NOT PROGRAM')}</span>
</div>
<div class="grid">
  <div class="card">
    <h2>Tile Utilization Map ({cols} &times; {rows})</h2>
    <svg width="{svg_w}" height="{svg_h}" viewBox="0 0 {svg_w} {svg_h}" style="background:#020617;border-radius:6px;">
      {''.join(rects)}
    </svg>
    <div class="legend">
      <span><i class="sw" style="background:#38bdf8"></i>PLC2 Logic (density)</span>
      <span><i class="sw" style="background:#f59e0b"></i>EBR (DP16KD)</span>
      <span><i class="sw" style="background:#ec4899"></i>DSP (MULT18X18D)</span>
      <span><i class="sw" style="background:#22c55e"></i>PIO (115 balls)</span>
      <span><i class="sw" style="background:#1e293b"></i>CIB routing</span>
    </div>
  </div>
  <div style="display:flex;flex-direction:column;gap:16px;min-width:380px;">
    <div class="card">
      <h2>Device Utilization &amp; Project Budget</h2>
      <table>
        <thead><tr><th>Resource</th><th>Used</th><th>Budget</th><th>Share</th></tr></thead>
        <tbody>
          {util_row('TRELLIS_COMB', 'TRELLIS_COMB', f"<= {report['limits']['max_comb']:,}")}
          {util_row('TRELLIS_FF', 'TRELLIS_FF', f"<= {report['limits']['max_ff']:,}")}
          {util_row('DP16KD (EBR)', 'DP16KD', f"<= {report['limits']['max_ebr']}")}
          {util_row('MULT18X18D (DSP)', 'MULT18X18D', f"<= {report['limits']['max_dsp']}")}
          {util_row('TRELLIS_IO', 'TRELLIS_IO', '= 115')}
          {util_row('DCCA', 'DCCA', '')}
          {util_row('TRELLIS_RAMW', 'TRELLIS_RAMW', '= 0')}
        </tbody>
      </table>
    </div>
    <div class="card">
      <h2>Clock Domain Timing</h2>
      <table>
        <thead><tr><th>Clock</th><th>Fmax</th><th>Target</th><th>Status</th></tr></thead>
        <tbody>{clk_rows}</tbody>
      </table>
    </div>
  </div>
</div>
</body>
</html>
"""
    out_html.write_text(page, encoding="utf-8")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--nextpnr-log", type=Path, required=True)
    ap.add_argument("--config", type=Path, required=True)
    ap.add_argument("--bitstream", type=Path, required=True)
    ap.add_argument("--json-netlist", type=Path, required=True)
    ap.add_argument("--yosys-log", type=Path, default=None, help="Optional Yosys log to verify ABC9 equivalence")
    ap.add_argument("--out-report", type=Path, required=True)
    ap.add_argument("--out-html", type=Path, required=True)
    ap.add_argument("--seed", type=int, default=5)
    # Original project resource budget ceilings
    ap.add_argument("--max-comb", type=int, default=18950)
    ap.add_argument("--max-ff", type=int, default=6000)
    ap.add_argument("--max-ebr", type=int, default=32)
    ap.add_argument("--max-dsp", type=int, default=5)
    # CI non-regression timing floors (separate from full hardware qualification)
    ap.add_argument("--min-bus-mhz", type=float, default=85.90)
    ap.add_argument("--min-core-mhz", type=float, default=28.0)
    # Hardware qualification timing targets (Base64 Rev C)
    ap.add_argument("--hw-min-bus-mhz", type=float, default=85.90)
    ap.add_argument("--hw-min-core-mhz", type=float, default=42.95)
    ap.add_argument("--require-hw-qualified", action="store_true",
                    help="Fail non-zero unless full hardware qualification also passes")
    args = ap.parse_args()

    build_errors: list[str] = []
    budget_errors: list[str] = []
    ci_timing_errors: list[str] = []
    hw_qual_errors: list[str] = []

    for label, p, min_bytes in (
        ("Yosys netlist JSON", args.json_netlist, 1024),
        ("nextpnr log", args.nextpnr_log, 256),
        ("Trellis .config", args.config, 1024),
    ):
        if not p.is_file():
            build_errors.append(f"missing {label}: {p}")
        elif p.stat().st_size < min_bytes:
            build_errors.append(f"{label} too small ({p.stat().st_size} B < {min_bytes} B): {p}")

    bit_errors, bit_meta = validate_ecp5_bitstream(args.bitstream)
    build_errors.extend(bit_errors)

    yosys_info = None
    if args.yosys_log is not None:
        if not args.yosys_log.is_file():
            build_errors.append(f"missing Yosys log: {args.yosys_log}")
        else:
            yosys_info = parse_yosys_log(args.yosys_log.read_text(encoding="utf-8", errors="replace"))
            if not yosys_info["abc_equivalent"]:
                build_errors.append("Yosys log missing 'ABC: Networks are equivalent.' verification")
            if not yosys_info["check_zero_problems"]:
                build_errors.append("Yosys check pass did not report 0 problems")

    if not args.nextpnr_log.is_file() or not args.config.is_file():
        for e in build_errors:
            print(f"ECP5_GATE FAIL: {e}", file=sys.stderr)
        return 1

    nxt = parse_nextpnr_log(args.nextpnr_log.read_text(encoding="utf-8", errors="replace"))
    tiles = parse_trellis_config_tiles(args.config)

    # 1. Build integrity gate
    if not nxt["finished_normally"]:
        build_errors.append("nextpnr-ecp5 did not print 'Info: Program finished normally.'")
    if nxt["errors_reported"] not in (0, None):
        build_errors.append(f"nextpnr-ecp5 reported {nxt['errors_reported']} errors")
    if not nxt["route_clean"]:
        build_errors.append(f"routing not clean (final_router_state={nxt['final_router_state']})")
    if tiles["active_tiles"] < 500:
        build_errors.append(f"Trellis .config contains only {tiles['active_tiles']} active tiles")

    # 2. Project resource budget gate
    util = nxt["utilization"]
    comb = util.get("TRELLIS_COMB", {}).get("used", 0)
    ff = util.get("TRELLIS_FF", {}).get("used", 0)
    ebr = util.get("DP16KD", {}).get("used", 0)
    dsp = util.get("MULT18X18D", {}).get("used", 0)
    ramw = util.get("TRELLIS_RAMW", {}).get("used", 0)
    io_cnt = util.get("TRELLIS_IO", {}).get("used", 0)

    if comb <= 0 or comb > args.max_comb:
        budget_errors.append(f"TRELLIS_COMB={comb} outside (0, {args.max_comb}]")
    if ff <= 0 or ff > args.max_ff:
        budget_errors.append(f"TRELLIS_FF={ff} outside (0, {args.max_ff}]")
    if ebr <= 0 or ebr > args.max_ebr:
        budget_errors.append(f"DP16KD={ebr} outside (0, {args.max_ebr}]")
    if dsp <= 0 or dsp > args.max_dsp:
        budget_errors.append(f"MULT18X18D={dsp} outside (0, {args.max_dsp}]")
    if ramw != 0:
        budget_errors.append(f"TRELLIS_RAMW={ramw} != 0 (unexpected distributed RAM)")
    if io_cnt != 115:
        budget_errors.append(f"TRELLIS_IO={io_cnt} != 115 (Base64 Rev C pin contract)")

    # 3. CI non-regression timing floor
    bus_mhz = nxt["clocks"].get("bus_clk", {}).get("fmax_mhz", 0.0)
    core_mhz = nxt["clocks"].get("core_clk", {}).get("fmax_mhz", 0.0)
    if bus_mhz < args.min_bus_mhz:
        ci_timing_errors.append(f"bus_clk {bus_mhz:.2f} MHz < CI floor {args.min_bus_mhz:.2f} MHz")
    if core_mhz < args.min_core_mhz:
        ci_timing_errors.append(f"core_clk {core_mhz:.2f} MHz < CI floor {args.min_core_mhz:.2f} MHz")

    # 4. Hardware qualification gate (Base64 Rev C board targets)
    if not nxt["clocks"]:
        hw_qual_errors.append("no clock timing results parsed from nextpnr log")
    for cname, cinfo in sorted(nxt["clocks"].items()):
        if cinfo.get("status") != "PASS":
            hw_qual_errors.append(
                f"clock '{cname}' failed constraint ({cinfo['fmax_mhz']:.2f} MHz < {cinfo['target_mhz']:.2f} MHz)"
            )
    if bus_mhz < args.hw_min_bus_mhz:
        hw_qual_errors.append(f"bus_clk {bus_mhz:.2f} MHz < Rev C target {args.hw_min_bus_mhz:.2f} MHz")
    if core_mhz < args.hw_min_core_mhz:
        hw_qual_errors.append(f"core_clk {core_mhz:.2f} MHz < Rev C target {args.hw_min_core_mhz:.2f} MHz")

    build_passed = len(build_errors) == 0
    budget_passed = len(budget_errors) == 0
    ci_timing_passed = len(ci_timing_errors) == 0
    hw_qualified = build_passed and budget_passed and len(hw_qual_errors) == 0
    ci_passed = build_passed and budget_passed and ci_timing_passed

    report = {
        "schema": "fabim680x0.ecp5_build_report.v2",
        "part": "LFE5U-25F-6BG256C",
        "seed": args.seed,
        "limits": {
            "max_comb": args.max_comb,
            "max_ff": args.max_ff,
            "max_ebr": args.max_ebr,
            "max_dsp": args.max_dsp,
            "ci_min_bus_mhz": args.min_bus_mhz,
            "ci_min_core_mhz": args.min_core_mhz,
            "hw_min_bus_mhz": args.hw_min_bus_mhz,
            "hw_min_core_mhz": args.hw_min_core_mhz,
        },
        "yosys": yosys_info,
        "nextpnr": nxt,
        "floorplan": {"rows": tiles["rows"], "cols": tiles["cols"], "active_tiles": tiles["active_tiles"]},
        "bitstream": bit_meta,
        "verdicts": {
            "build_passed": build_passed,
            "resource_budget_passed": budget_passed,
            "ci_timing_floor_passed": ci_timing_passed,
            "hardware_qualified": hw_qualified,
            "programmable_artifact_allowed": hw_qualified,
            "ci_passed": ci_passed,
        },
        "errors": {
            "build": build_errors,
            "resource_budget": budget_errors,
            "ci_timing": ci_timing_errors,
            "hardware_qualification": hw_qual_errors,
        },
    }

    args.out_report.parent.mkdir(parents=True, exist_ok=True)
    args.out_report.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    render_floorplan_html(report, tiles, args.out_html)

    failed = (not ci_passed) or (args.require_hw_qualified and not hw_qualified)
    if failed:
        for bucket, errs in report["errors"].items():
            if bucket == "hardware_qualification" and not args.require_hw_qualified:
                continue
            for e in errs:
                print(f"ECP5_GATE FAIL [{bucket}]: {e}", file=sys.stderr)
        return 1

    hw_label = "QUALIFIED" if hw_qualified else "NOT_QUALIFIED (diagnostic artifacts only)"
    print(
        f"ECP5_CI PASS | build=PASS budget=PASS hw_qual={hw_label} | "
        f"COMB={comb} FF={ff} EBR={ebr} DSP={dsp} "
        f"bus_clk={bus_mhz:.2f} MHz core_clk={core_mhz:.2f} MHz "
        f"bit={bit_meta['bytes']} B tiles={tiles['active_tiles']}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
