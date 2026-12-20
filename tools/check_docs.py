#!/usr/bin/env python3
"""Verify Markdown documentation consistency across fabiM680x0.

Enforces:
  1. Every local relative Markdown link resolves to an existing file/directory inside the repo.
  2. Zero stale pre-RTL claims remain in docs/ or README.md.
  3. Zero personal workstation paths (/Users/...) appear in tracked documentation.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LINK_RE = re.compile(r"!?\[[^\]]*\]\(([^)]+)\)")
STALE_PATTERNS = (
    (re.compile(r"\bhas no RTL\b", re.I), "stale pre-RTL claim ('has no RTL')"),
    (re.compile(r"\bNo RTL in this workspace\b", re.I), "stale pre-RTL claim ('No RTL in this workspace')"),
    (re.compile(r"\bNo such bitstream exists in this workspace\b", re.I), "stale pre-RTL claim"),
    (re.compile(r"nextpnr-ecp5` is not on this machine", re.I), "stale machine-specific claim"),
    (re.compile(r"/Users/\w+/"), "hardcoded personal macOS path"),
)


def check_repo_docs(root: Path = ROOT) -> list[str]:
    errors: list[str] = []
    md_files = sorted(
        p for p in root.rglob("*.md")
        if ".git" not in p.parts and "build" not in p.parts
    )
    for md in md_files:
        rel = md.relative_to(root)
        in_fence = False
        for lineno, line in enumerate(md.read_text(encoding="utf-8").splitlines(), 1):
            if line.strip().startswith("```"):
                in_fence = not in_fence
                continue
            if in_fence:
                continue

            for m in LINK_RE.finditer(line):
                raw = m.group(1).strip()
                if raw.startswith(("http://", "https://", "mailto:", "#")):
                    continue
                target_part = raw.split("#", 1)[0].split(" ", 1)[0]
                if not target_part:
                    continue
                resolved = (md.parent / target_part).resolve()
                try:
                    resolved.relative_to(root.resolve())
                except ValueError:
                    errors.append(f"{rel}:{lineno}: relative link escapes repo root -> {raw}")
                    continue
                if not resolved.exists():
                    errors.append(f"{rel}:{lineno}: unresolved relative link -> {raw}")

            for pat, reason in STALE_PATTERNS:
                if pat.search(line):
                    errors.append(f"{rel}:{lineno}: {reason}: {line.strip()}")

    return errors


def main() -> int:
    errors = check_repo_docs(ROOT)
    md_count = len([p for p in ROOT.rglob("*.md") if ".git" not in p.parts and "build" not in p.parts])
    if errors:
        print(f"DOCS CHECK FAILED ({len(errors)} error(s) across {md_count} Markdown files):", file=sys.stderr)
        for e in errors:
            print(f"  - {e}", file=sys.stderr)
        return 1
    print(f"DOCS CHECK PASS: {md_count} Markdown files, 0 unresolved relative links, 0 stale pre-RTL claims.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
