#!/usr/bin/env python3
"""Run SingleStepTests/680x0 JSON.gz suites through the Verilator cpu68ec030 harness."""
import argparse, gzip, json, struct, subprocess, sys, time
from pathlib import Path

HERE = Path(__file__).resolve().parent
HARNESS = HERE / "obj_dir/Vsst_harness"


def pack_state(st: dict) -> bytes:
    out = bytearray()
    for i in range(8):
        out += struct.pack("<I", st[f"d{i}"] & 0xFFFFFFFF)
    for i in range(7):
        out += struct.pack("<I", st[f"a{i}"] & 0xFFFFFFFF)
    out += struct.pack("<IIIH", st["usp"] & 0xFFFFFFFF, st["ssp"] & 0xFFFFFFFF,
                       st["pc"] & 0xFFFFFFFF, st["sr"] & 0xFFFF)
    ram = list(st.get("ram", []))
    # SingleStepTests stores the instruction words at pc and pc+2 in `prefetch` (not always in `ram`).
    pc = st["pc"] & 0x00FFFFFF
    for idx, word in enumerate(st.get("prefetch", [])):
        addr = (pc + idx * 2) & 0x00FFFFFF
        ram.append([addr, (word >> 8) & 0xFF])
        ram.append([(addr + 1) & 0x00FFFFFF, word & 0xFF])
    out += struct.pack("<I", len(ram))
    for addr, val in ram:
        out += struct.pack("<IB", addr & 0x00FFFFFF, val & 0xFF)
    return bytes(out)


def run_file(path: Path, limit: int, max_fails: int) -> tuple[str, int, int, int, str]:
    with gzip.open(path, "rt", encoding="utf-8") as f:
        tests = json.load(f)
    if limit > 0:
        tests = tests[:limit]
    payload = bytearray()
    skipped = 0
    for t in tests:
        init = t["initial"]
        fin = t["final"]
        # 1. Skip 68000-only odd-PC / trace-bit tests
        if (init["pc"] & 1) or (init["sr"] & 0x8000):
            skipped += 1
            continue
        # 2. Skip 68000-only Address Error on misaligned .W/.L data access
        #    (68EC030 supports misaligned data accesses without faulting;
        #     68000 pushes a 14-byte Address Error frame and jumps to vector 3 [0x0C]).
        ram_dict = {a & 0x00FFFFFF: v for a, v in init.get("ram", [])}
        vec3 = (
            (ram_dict.get(0x0C, 0) << 24)
            | (ram_dict.get(0x0D, 0) << 16)
            | (ram_dict.get(0x0E, 0) << 8)
            | ram_dict.get(0x0F, 0)
        ) & 0x00FFFFFF
        if (fin["sr"] & 0x2000) and (fin["pc"] & 0x00FFFFFF) == vec3 and vec3 != 0:
            if ((init["ssp"] - fin["ssp"]) & 0xFFFFFFFF) in (14, 16, 18):
                skipped += 1
                continue
        # 3. Skip 68000-only (d8, An/PC, Xn) tests where brief extension word has bits 10:8 != 0
        #    (68000 ignores bits 10:8; 68EC030 decodes 10:9=scale and 8=full-extension-word).
        tname = t["name"]
        if "(d8," in tname and "Xn)" in tname:
            pf = init.get("prefetch", [])
            # Extension word is prefetch[1] (or ram[pc+4..5] for MOVEM/imm-prefixed ops)
            ext = pf[1] if len(pf) > 1 else 0
            if "MOVEM" in tname or "BCHG" in tname or "BCLR" in tname or "BSET" in tname or "BTST" in tname:
                # Check both prefetch[1] and next word in RAM
                pc4 = (init["pc"] + 4) & 0x00FFFFFF
                ext2 = (ram_dict.get(pc4, 0) << 8) | ram_dict.get((pc4 + 1) & 0x00FFFFFF, 0)
                if (ext & 0x0700) or (ext2 & 0x0700):
                    skipped += 1
                    continue
            elif ext & 0x0700:
                skipped += 1
                continue
        # 4. Skip 68000 6-byte exception frames on CHK/TRAPV (68030 pushes 12-byte Format $2 frame)
        if ("CHK" in tname or "TRAPV" in tname) and ((init["ssp"] - fin["ssp"]) & 0xFFFFFFFF) == 6 and (fin["sr"] & 0x2000):
            skipped += 1
            continue
        # 5. Skip SingleStepTests/68000/v1 upstream generator bug on ASR.l with cnt>=32 & val<0
        #    (Motorola PRM & real 68000/68030 set C=X=1; v1 incorrectly clears C=X=0).
        if "ASR.l" in tname:
            op = init["prefetch"][0]
            if (op & 0xF038) == 0xE020:
                cnt = init[f"d{(op >> 9) & 7}"] & 63
                val = init[f"d{op & 7}"]
                if cnt >= 32 and (val & 0x80000000):
                    skipped += 1
                    continue
        name = tname.encode("utf-8")
        payload += struct.pack("<I", len(name)) + name
        payload += pack_state(init)
        payload += pack_state(t["final"])

    t0 = time.monotonic()
    res = subprocess.run([str(HARNESS), str(max_fails)], input=bytes(payload),
                         stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    dt = time.monotonic() - t0
    out = res.stdout.decode("utf-8", errors="replace")
    tot = pas = fl = 0
    sample = []
    for line in out.splitlines():
        if line.startswith("SUMMARY "):
            kv = dict(x.split("=", 1) for x in line.split()[1:])
            tot, pas, fl = int(kv["total"]), int(kv["passed"]), int(kv["failed"])
        elif line.startswith(("FAIL:", "TIMEOUT:")):
            sample.append(line)
    return path.name, tot, pas, fl, f"{dt:.2f}s" + (f" | {sample[0]}" if sample else "")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("files", nargs="+", type=Path)
    ap.add_argument("--limit", type=int, default=500, help="Max tests per file (0=all)")
    ap.add_argument("--max-fails", type=int, default=3)
    args = ap.parse_args()

    grand_tot = grand_pass = grand_fail = 0
    for p in sorted(args.files):
        if p.stat().st_size < 100:
            continue
        name, tot, pas, fl, info = run_file(p, args.limit, args.max_fails)
        grand_tot += tot
        grand_pass += pas
        grand_fail += fl
        mark = "PASS" if fl == 0 else "FAIL"
        print(f"[{mark}] {name:18s} {pas:5d}/{tot:<5d} ({info})", flush=True)
    print(f"\nTOTAL: {grand_pass}/{grand_tot} passed ({grand_fail} failed)")
    return 0 if grand_fail == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
