#!/usr/bin/env python3
"""Reject accidental Cyrillic prose in public docs, demos and build scripts.

RuSignsFont is intentionally Russian. Raw upstream MFC and pinned patch
fixtures are not authored examples. Unicode regression tests in tests/src
are outside the demo-language policy; Markdown guides are still checked.
"""
from __future__ import annotations

import html
import re
import subprocess
from pathlib import Path, PurePosixPath

ROOT = Path(__file__).resolve().parents[1]
CYRILLIC = re.compile(r"[\u0400-\u052f\u2de0-\u2dff\ua640-\ua69f]")
DEMO_TEXT = {".pas", ".dpr", ".dproj", ".lpr", ".inc", ".fmx", ".dfm", ".xml", ".ribbonx", ".json", ".toml", ".rs", ".c", ".h", ".py", ".txt", ".html", ".ps1", ".sh", ".md"}


def in_scope(name: str) -> bool:
    path = PurePosixPath(name)
    lower = name.lower()
    suffix = path.suffix.lower()
    if (lower.startswith(("tests/ru-signs-font/", "demos/rusigns-native/"))
            or any(part.lower().startswith(("runesigns", "rusigns", "runesigncatalog", "runesignwindow")) for part in path.parts)):
        return False
    if suffix == ".md":
        return True
    if suffix in {".ps1", ".sh"} and not lower.startswith("tests/"):
        return True
    if lower.startswith(("ci/", ".github/workflows/")):
        return suffix in {".py", ".yaml", ".yml", ".ps1", ".sh"}
    if lower.startswith(("delphi/demo/", "demos/", "benchmarks/", "examples/")):
        if lower.endswith("-license.txt") or lower.endswith("-notice.txt"):
            return False
        return suffix in DEMO_TEXT
    return False


def has_cyrillic(line: str, suffix: str) -> bool:
    if CYRILLIC.search(line):
        return True
    if suffix in {".pas", ".dpr", ".lpr", ".inc", ".fmx", ".dfm"}:
        # Delphi form text commonly stores each character as #1040 or #$0410.
        for match in re.finditer(r"#(\$[0-9a-fA-F]{1,6}|[0-9]{1,7})(?![0-9])", line):
            token = match.group(1)
            value = int(token[1:], 16) if token.startswith("$") else int(token)
            if value <= 0x10ffff and CYRILLIC.search(chr(value)):
                return True
    if suffix in {".xml", ".ribbonx", ".html"}:
        return bool(CYRILLIC.search(html.unescape(line)))
    if suffix == ".json":
        return any(CYRILLIC.search(chr(int(token, 16)))
                   for token in re.findall(r"\\u([0-9a-fA-F]{4})", line))
    return False


def check() -> list[str]:
    listing = subprocess.check_output(["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"], cwd=ROOT)
    findings = []
    for name in sorted(set(listing.decode("utf-8").split("\0"))):
        if not name or not in_scope(name):
            continue
        path = ROOT / name
        if not path.is_file():  # staged deletion or move
            continue
        data = path.read_bytes()
        try:
            if data.startswith((b"\xff\xfe", b"\xfe\xff")):
                content = data.decode("utf-16")
            else:
                content = data.decode("utf-8-sig")
        except UnicodeError as exc:
            findings.append(f"{name}: unsupported text encoding: {exc}")
            continue
        for number, line in enumerate(content.splitlines(), 1):
            if has_cyrillic(line, path.suffix.lower()):
                findings.append(f"{name}:{number}: Cyrillic text in English-only source")
    return findings


if __name__ == "__main__":
    findings = check()
    if findings:
        print("\n".join(findings))
        raise SystemExit(1)
    print("English documentation, demos and build scripts: PASS")
