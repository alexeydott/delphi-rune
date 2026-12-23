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
import xml.etree.ElementTree as ET
from pathlib import Path, PurePosixPath

ROOT = Path(__file__).resolve().parents[1]
CYRILLIC = re.compile("[" + "".join(chr(lo) + "-" + chr(hi) for lo, hi in ((0x0400, 0x052f), (0x2de0, 0x2dff), (0xa640, 0xa69f))) + "]")
CJK = re.compile("[" + "".join(chr(lo) + "-" + chr(hi) for lo, hi in ((0x3040, 0x30ff), (0x3400, 0x9fff), (0xac00, 0xd7af))) + "]")
RIBBON_TEXT = {"label", "screentip", "supertip", "otherlabel", "recentlabel", "tooltip", "text", "description", "title"}
DEMO_TEXT = {".pas", ".dpr", ".dproj", ".lpr", ".inc", ".fmx", ".dfm", ".lfm", ".xml", ".ribbonx", ".json", ".toml", ".rs", ".c", ".h", ".cpp", ".hpp", ".cc", ".cxx", ".rc", ".py", ".txt", ".html", ".ps1", ".sh", ".cmd", ".bat", ".md"}


def in_scope(name: str) -> bool:
    path = PurePosixPath(name)
    lower = name.lower()
    suffix = path.suffix.lower()
    if (lower.startswith(("tests/ru-signs-font/", "examples/rust/rusigns-native/",
                          "examples/pascal/runesignsbridge/", "examples/pascal/runesignsfmx/"))
            or lower == "examples/pascal/shared/runesigncatalog.pas"):
        return False
    if suffix == ".md":
        return True
    if suffix in {".ps1", ".sh", ".cmd", ".bat"} and not lower.startswith("tests/"):
        return True
    if lower.startswith(("ci/", "tools/", ".github/workflows/")):
        return suffix in {".py", ".yaml", ".yml", ".ps1", ".sh", ".cmd", ".bat"}
    if lower.startswith(("benchmarks/", "examples/")):
        if lower.endswith("-license.txt") or lower.endswith("-notice.txt"):
            return False
        return suffix in DEMO_TEXT
    return False


def has_cyrillic(line: str, suffix: str) -> bool:
    if CYRILLIC.search(line):
        return True
    if suffix in {".pas", ".dpr", ".lpr", ".inc", ".fmx", ".dfm", ".lfm"}:
        # Delphi form text commonly stores each character as #1040 or #$0410.
        for match in re.finditer(r"#(\$[0-9a-fA-F]{1,6}|[0-9]{1,7})(?![0-9])", line):
            token = match.group(1)
            value = int(token[1:], 16) if token.startswith("$") else int(token)
            if value <= 0x10ffff and CYRILLIC.search(chr(value)):
                return True
    if suffix in {".xml", ".ribbonx", ".html", ".md", ".dproj"} and CYRILLIC.search(html.unescape(line)):
        return True
    if suffix in {".json", ".c", ".h", ".cpp", ".hpp", ".cc", ".cxx", ".rs", ".py", ".ps1", ".md"}:
        # Unicode escapes in source literals (C/Python/JSON, Rust, PowerShell).
        tokens = re.findall(r"(?:\\u([0-9a-fA-F]{4})|\\U([0-9a-fA-F]{8})|[\\`]u\{([0-9a-fA-F]{1,6})\})", line)
        for groups in tokens:
            value = int(next(token for token in groups if token), 16)
            if value <= 0x10ffff and CYRILLIC.search(chr(value)):
                return True
    return False


def ribbon_caption_findings(content: str) -> list[str]:
    root = ET.fromstring(content)
    if root.tag.rsplit("}", 1)[-1] != "customUI":
        return []
    return [f"{node.get('id', node.tag)}@{key}"
            for node in root.iter() for key, value in node.attrib.items()
            if key.rsplit("}", 1)[-1].lower() in RIBBON_TEXT and CJK.search(value)]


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
        if name.lower().startswith("examples/pascal/") and path.suffix.lower() in {".xml", ".ribbonx"}:
            try:
                for caption in ribbon_caption_findings(content):
                    findings.append(f"{name}: non-English Ribbon caption: {caption}")
            except ET.ParseError as exc:
                findings.append(f"{name}: invalid Ribbon markup: {exc}")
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
