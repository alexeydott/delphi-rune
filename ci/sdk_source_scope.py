"""Check the explicit licensing boundary and the opt-in Pascal unit hook.

Unknown Rust/Pascal-shaped files need a deliberate source/provenance decision;
they are never covered automatically.  --apply edits only the reviewed owned
files, after a whole-tree preflight. Generated outputs have their own generator.
"""
from __future__ import annotations

import argparse
import re
import subprocess
import sys
import tomllib
from pathlib import Path, PurePosixPath

ROOT = Path(__file__).resolve().parents[1]
LIST = Path(__file__).with_suffix(".tsv")
LICENSE_ID = "PolyForm-Noncommercial-1.0.0"
AUTHOR = "// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>"
TAG = "// SPDX-License-Identifier: " + LICENSE_ID
HOOK = "{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}"
INNER = "{$I user_defines.inc}"
BOM = b"\xef\xbb\xbf"
OWNED = {"rust", "pascal-unit", "pascal-project", "pascal-fragment"}
KINDS = OWNED | {"external-unicode", "c-api", "external-source"}
CANDIDATE = {".rs", ".pas", ".dpr", ".lpr", ".dpk", ".pp", ".inc"}
GENERATED = {"src/sdk_contract_generated.rs", "delphi/RuneSdkContract.inc"}
MANIFESTS = {"Cargo.toml", "crates/rune-frame-meter/Cargo.toml",
             "examples/rust/rune-animation-native/Cargo.toml",
             "examples/rust/rune-compare-native/Cargo.toml", "examples/rust/rusigns-native/Cargo.toml"}
PROTECTED = {"include/rune_bridge_exports.inc": "c-api",
             "delphi/RuneMfcUpperSpecial.inc": "external-unicode"}


def _scope():
    result = {}
    for number, line in enumerate(LIST.read_text(encoding="utf-8").splitlines(), 1):
        if line.startswith("#") or not line:
            continue
        parts = line.split("\t")
        if len(parts) != 2:
            raise ValueError(f"{LIST.name}:{number}: expected kind<TAB>path")
        kind, path = parts
        name = PurePosixPath(path)
        if (kind not in KINDS or name.as_posix() != path or name.is_absolute() or ".." in name.parts
                or "\\" in path or ":" in path or path in result or name.suffix.lower() not in CANDIDATE):
            raise ValueError(f"{LIST.name}:{number}: invalid or duplicate source entry")
        if kind in OWNED and (
            path.startswith(("include/", "licenses/", "docs/", "tests/fixtures/", "tests/ru-signs-font/",
                             "examples/pascal/RuneRibbonGallery/samples/"))
            or (kind == "rust") != (name.suffix.lower() == ".rs")
            or (kind == "pascal-fragment") != (name.suffix.lower() == ".inc")
        ):
            raise ValueError(f"{LIST.name}:{number}: disallowed covered location or language")
        result[path] = kind
    if any(result.get(p) != k for p, k in PROTECTED.items()):
        raise ValueError("the C X-macro and the Unicode data table must remain separate")
    return result


SCOPE = _scope()


def source_kind(path: str) -> str | None:
    return SCOPE.get(path)


def is_owned_source(path: str) -> bool:
    return source_kind(path) in OWNED


# Tokens retain their character offsets in the caller's exact input. Parse only
# the unit declaration and its interface boundary, not a later type called an
# interface. Compiler directives in original preambles are left in place.
def _tokens(s):
    i, n = 0, len(s)
    while i < n:
        c = s[i]
        if c.isspace() or (i == 0 and c == "\ufeff"):
            i += 1
        elif s.startswith("//", i):
            q = s.find("\n", i + 2)
            i = n if q < 0 else q + 1
        elif c == "{" or s.startswith("(*", i):
            a = i + (1 if c == "{" else 2)
            close = "}" if c == "{" else "*)"
            q = s.find(close, a)
            if q < 0:
                raise ValueError("unterminated Pascal comment/directive")
            end = q + len(close)
            if s.startswith("$", a):
                yield "directive", s[a + 1:q], i, end
            i = end
        elif c == "'":
            a = i
            i += 1
            while i < n:
                q = s.find("'", i)
                if q < 0:
                    raise ValueError("unterminated Pascal string")
                i = q + 1
                if i < n and s[i] == "'":
                    i += 1
                else:
                    break
            yield "string", "", a, i
        elif c == "_" or c.isalpha():
            a = i
            i += 1
            while i < n and (s[i].isalnum() or s[i] == "_"):
                i += 1
            yield "name", s[a:i].casefold(), a, i
        else:
            yield "punct", c, i, i + 1
            i += 1


def _unit_boundary(s):
    def syntactic():
        depth = 0
        for kind, word, a, end in _tokens(s):
            if kind == "directive":
                op = (word.split(None, 1) or [""])[0].upper()
                if op in ("IF", "IFDEF", "IFNDEF", "IFOPT"):
                    depth += 1
                elif op in ("ENDIF", "IFEND"):
                    depth -= 1
                    if depth < 0:
                        return
                continue
            yield kind, word, a, end, depth
    tokens = iter(syntactic())
    t = next(tokens, None)
    if not t or t[:2] != ("name", "unit") or t[4]:
        return None
    while True:
        t = next(tokens, None)
        if not t or t[0] != "name" or t[4]:
            return None
        t = next(tokens, None)
        if not t or t[4]:
            return None
        if t[:2] == ("punct", ";"):
            break
        if t[:2] != ("punct", "."):
            return None
    t = next(tokens, None)
    if not t or t[:2] != ("name", "interface") or t[4]:
        return None
    # The canonical interface boundary occupies its own physical line.
    b = s.rfind("\n", 0, t[2]) + 1
    e = s.find("\n", t[3])
    if e < 0 or s[b:t[2]].strip() or s[t[3]:e].strip():
        return None
    return e + 1


def _user_includes(s):
    for kind, body, start, end in _tokens(s):
        if kind != "directive":
            continue
        m = re.fullmatch(r"\s*(?:I|INCLUDE)\s+(.+?)\s*", body, re.I | re.S)
        if m and m[1].strip().strip("\"'").replace("\\", "/").rsplit("/", 1)[-1].casefold() == "user_defines.inc":
            yield start, end


def canonical_optional_include_span(path: str, source: str) -> tuple[int, int] | None:
    """Return the exact inner include span only for the one canonical owned-unit hook."""
    if source_kind(path) != "pascal-unit":
        return None
    try:
        pos = _unit_boundary(source)
        if pos is None:
            return None
        end = source.find("\n", pos)
        if source[pos:len(source) if end < 0 else end].removesuffix("\r") != HOOK:
            return None
        span = pos + HOOK.index(INNER), pos + HOOK.index(INNER) + len(INNER)
        return span if list(_user_includes(source)) == [span] else None
    except ValueError:
        return None


def _check_labeled_source(path, data, apply=False):
    bom = BOM if data.startswith(BOM) else b""
    s = data[len(bom):].decode("utf-8")
    nl = "\r\n" if s.partition("\n")[0].endswith("\r") else "\n"
    if not s.startswith(AUTHOR + nl + TAG + nl):
        if (not apply or path in GENERATED or AUTHOR in s or TAG in s
                or re.search(r"(?im)^[ \t]*(?://|/\*|\*|\{|\(\*)[ \t]*(?:SPDX-License-Identifier:|Copyright\b)", s)):
            raise ValueError("expected exact copyright and SPDX preamble; review before fixing")
        s = AUTHOR + nl + TAG + nl + s
    if s.count(AUTHOR) != 1 or s.count(TAG) != 1:
        raise ValueError("duplicate or misplaced project header")
    kind = source_kind(path)
    if kind == "pascal-unit":
        if canonical_optional_include_span(path, s) is None:
            where = _unit_boundary(s)
            if not apply or where is None or list(_user_includes(s)) or HOOK in s:
                raise ValueError("expected one canonical user_defines.inc hook immediately after unit interface")
            linebreak = "\r\n" if s[where-2:where] == "\r\n" else "\n"
            s = s[:where] + HOOK + linebreak + s[where:]
    elif kind.startswith("pascal-"):
        first = next((word for typ, word, *_ in _tokens(s) if typ != "directive"), None)
        if kind == "pascal-project" and first not in {"program", "library", "package"}:
            raise ValueError("manifest says project, but source is not a Pascal program, library or package")
        if kind == "pascal-fragment" and first in {"unit", "program", "library", "package"}:
            raise ValueError("manifest says fragment, but source declares a Pascal module")
        if list(_user_includes(s)):
            raise ValueError("user_defines.inc is allowed only at the unit interface")
    return bom + s.encode("utf-8")


def _foreign_header(path, raw):
    # A legitimate fenced example/documented SPDX string is not a file header.
    # Check binary prefixes too, so adding a text header to a font fails.
    codec = "utf-16" if raw.startswith((b"\xff\xfe", b"\xfe\xff")) else "utf-8-sig"
    text = raw.decode(codec, errors="replace")
    fenced = None
    for row in text.splitlines():
        row = row.strip()
        if path.lower().endswith(".md") and row.startswith(("\x60\x60\x60", "~~~")):
            marker = row[:3]
            if fenced is None:
                fenced = marker
            elif fenced == marker:
                fenced = None
            continue
        if fenced:
            continue
        clean = re.sub(r"^(?:(?:\+|//|/\*|<!--|\(\*|\*|#|\{)\s*)+", "", row).rstrip(" */-)}>")
        marked = clean != row.rstrip(" */-)}>")
        if (marked and clean == AUTHOR[3:].rstrip(">")) or clean == "SPDX-License-Identifier: " + LICENSE_ID:
            return True
    return False


def check(root, names, apply=False):
    names = set(names)
    issues, changes = [], {}
    cand = {p for p in names if PurePosixPath(p).suffix.lower() in CANDIDATE and
            PurePosixPath(p).name.casefold() != "user_defines.inc"}
    for path in sorted(cand.symmetric_difference(SCOPE)):
        issues.append(path + ": classify in scope inventory or remove stale entry")
    for path in sorted(names):
        dest = root / path
        if PurePosixPath(path).name.casefold() == "user_defines.inc":
            issues.append(path + ": private include must never be tracked"); continue
        try:
            if is_owned_source(path):
                data = dest.read_bytes()
                amended = _check_labeled_source(path, data, apply)
                if data != amended:
                    changes[path] = amended
            else:
                with dest.open("rb") as stream:
                    prefix = stream.read(16384)
                if _foreign_header(path, prefix):
                    issues.append(path + ": project header on excluded material")
        except (OSError, ValueError) as exc:
            issues.append(f"{path}: {exc}")
    for path in sorted(p for p in names if PurePosixPath(p).name == "Cargo.toml" and p not in MANIFESTS):
        issues.append(path + ": classify new Cargo package and licensing metadata")
    for path in sorted(MANIFESTS):
        try:
            meta = tomllib.loads((root / path).read_text(encoding="utf-8"))
            if meta["package"].get("license") != LICENSE_ID:
                issues.append(path + ": incorrect project package license metadata")
            scope = meta["package"].get("metadata", {}).get("delphi-rune", {})
            if not all(isinstance(scope.get(key), str) and scope[key].strip()
                       for key in ("license-scope", "commercial-alternative")):
                issues.append(path + ": missing code-only scope or separate commercial alternative")
        except (OSError, ValueError, KeyError) as exc:
            issues.append(f"{path}: {exc}")
    if not issues and apply:
        for path, data in changes.items():
            (root / path).write_bytes(data)
    return issues, len(changes)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true", help="add missing headers/hooks to approved files only")
    args = parser.parse_args()
    # Follow the Git index, not developer-local or installed files. CI checks the committed change.
    tracked = subprocess.check_output(["git", "-C", str(ROOT), "ls-files", "-z"]).decode("utf-8").split("\0")
    issues, changed = check(ROOT, (p for p in tracked if p), args.apply)
    if issues:
        for issue in issues: print(issue, file=sys.stderr)
        return 1
    print(f"{sum(k in OWNED for k in SCOPE.values())} owned sources, "
          f"{sum(k == 'pascal-unit' for k in SCOPE.values())} unit hooks; {changed} file(s) updated")
    return 0


if __name__ == "__main__":
    sys.exit(main())
