"""Detached integrated-grid Win64 checks against this source checkout."""
from __future__ import annotations
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
CASES = (
    ("RuneIntegratedHeaderModelTests", 33, "PASS total "),
    ("RuneIntegratedHeaderB1DispatchTests", 33, "PASS total "),
    ("RuneNativeImeFenceTests", 66, "PASS total "),
    ("RuneIntegratedDetailTests", 55, "PASS total "),
    ("RuneIntegratedDatePickerPresentationTests", 46, "PASS integrated date picker presentation checks="),
    ("RuneIntegratedFlatFacetFoundationTests", 71, "PASS integrated flat facet foundation checks="),
    ("RuneIntegratedFlatFacetWireTests", 46, "PASS integrated flat facet wire checks="),
    ("RuneIntegratedFlatFacetOwnerGateTests", 23, "PASS integrated flat facet owner gates="),
    ("RuneIntegratedPagedFacetOwnerTests", 106, "PASS paged facet owner detached "),
    ("RuneIntegratedPagedFacetProviderTests", 50, "PASS paged facet provider checks="),
    ("RuneIntegratedPagedMutationProofTests", 53, "PASS paged mutation proof checks="),
    ("RuneIntegratedD1OwnerProofTests", 21, "PASS D1 owner proof checks="),
    ("RuneIntegratedColumnWidthTests", 67, "PASS neutral integrated column width checks="),
    ("RuneWidthOwnerRefreshTests", 26, "PASS "),
    ("RuneIntegratedPagedOwnerCustodyTests", 94, "PASS "),
    ("RuneIntegratedDetailTreeModelTests", 86, "PASS C2 detail tree model checks="),
    ("RuneIntegratedDetailTreeOwnerLaneTests", 45, "PASS C2 detail tree owner lane checks="),
    ("RuneIntegratedDetailTreeAdapterTests", 19, "PASS C2 detail tree real adapter boundary checks="),
    ("RuneDetailTreeV2FamilyOwnerTests", 35, "PASS C2 V2 detached family-owner checks="),
    ("RuneDetailTreeV2SelectionOwnerTests", 21, "PASS C2 V2 detached selection-owner checks="),
)
FINAL_SUFFIX = {
    "RuneWidthOwnerRefreshTests": " generic external owner refresh checks",
    "RuneIntegratedPagedOwnerCustodyTests": " checks",
}

def digest(path: Path) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()

# Check labels are literals, and one line can contain several Check calls.
TOKEN = re.compile(r"'(?:''|[^'])*'|//[^\r\n]*|\{[^}]*\}|\(\*.*?\*\)|[A-Za-z_][A-Za-z_0-9]*|[^\s]", re.S)
def labels(source: Path) -> list[str]:
    tokens = [m.group() for m in TOKEN.finditer(source.read_text(encoding="utf-8-sig"))
              if not m.group().startswith(("//", "{", "(*"))]
    found = []
    for i, token in enumerate(tokens):
        if token.casefold() not in ("check", "checkrejected") or i + 1 == len(tokens) or tokens[i+1] != "(":
            continue
        if i and tokens[i-1].casefold() == "procedure":
            continue
        stack = ["("]
        args = [[]]
        for t in tokens[i+2:]:
            if t in ("(", "["):
                stack.append(t)
            elif t in (")", "]"):
                if not stack or stack[-1] != {")": "(", "]": "["}[t]:
                    raise ValueError(f"Unbalanced Check in {source.name}")
                stack.pop()
                if not stack:
                    break
            if len(stack) == 1 and t == ",":
                args.append([])
            else:
                args[-1].append(t)
        expected_args = 3 if token.casefold() == "checkrejected" else 2
        # Fixed model fixture has a three-argument rejecting helper which delegates
        # one Check with the forwarded literal label. Count its call sites instead.
        if (source.stem == "RuneIntegratedHeaderModelTests" and token.casefold() == "check"
                and args == [["Rejected"], ["LabelText"]] and not stack):
            continue
        if stack or len(args) != expected_args or len(args[-1]) != 1 or not args[-1][0].startswith("'"):
            raise ValueError(f"Nonliteral or malformed Check label in {source.name}")
        found.append(args[-1][0][1:-1].replace("''", "'"))
    return found

def tapes():
    result = []
    for name, count, final in CASES:
        source = HERE / (name + ".dpr")
        names = labels(source)
        if len(names) != count or len(set(names)) != count:
            raise ValueError(f"{name}: expected {count} unique labels, got {len(names)}")
        expected = ("\r\n".join(["PASS " + label for label in names] + [final + str(count) + FINAL_SUFFIX.get(name, "")]) + "\r\n").encode("utf-8")
        result.append((source, expected, count))
    return result

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Source label/shape check only; no compiler or fixture")
    parser.add_argument("--rad", type=Path, help="Explicit RAD Studio 23.0 installation root")
    parser.add_argument("--output", type=Path, help="Fresh local output directory")
    args = parser.parse_args()
    plans = tapes()
    if args.check:
        if args.rad or args.output:
            parser.error("--check does not use --rad or --output")
        print(f"Integrated pure source labels: {sum(n for _, _, n in plans)} across {len(plans)} fixtures")
        return 0
    if os.name != "nt" or args.rad is None or args.output is None:
        parser.error("Win64 execution requires --rad and a fresh --output")
    rad = args.rad.resolve(strict=True)
    dcc = rad / "bin/dcc64.exe"
    rtl = rad / "lib/win64/release"
    if not dcc.is_file() or not (rtl / "System.dcu").is_file():
        parser.error("Invalid explicit RAD Studio Win64 installation")
    output = args.output.resolve()
    if output.exists():
        parser.error("--output must not exist")
    output.mkdir(parents=True)
    source_pin = {str(p.relative_to(ROOT)): digest(p) for p in (ROOT / "delphi").iterdir()
                  if p.is_file() and p.suffix.lower() in (".pas", ".inc")}
    source_pin.update({str(p.relative_to(ROOT)): digest(p) for p, _, _ in plans})
    env = os.environ.copy()
    env.pop("RUNE_BRIDGE_LIB_PATH", None)
    env["PATH"] = str(rad / "bin") + os.pathsep + env["PATH"]
    receipt = {"source_sha256": source_pin, "compiler_sha256": digest(dcc), "fixtures": [], "accepted": False}
    try:
        for source, expected, count in plans:
            out = output / source.stem
            out.mkdir()
            units = out / "units"
            units.mkdir()
            exe = out / (source.stem + ".exe")
            cmd = [str(dcc), "-Q", "-B", "-NSSystem;System.Win;Winapi;Data;Xml",
                   "-U" + str(ROOT / "delphi") + ";" + str(rtl),
                   "-I" + str(ROOT / "delphi"), "-E" + str(out), "-N0" + str(units), str(source)]
            c = subprocess.run(cmd, cwd=out, env=env, capture_output=True,
                               creationflags=subprocess.CREATE_NO_WINDOW)
            (out / "compiler.stdout").write_bytes(c.stdout)
            (out / "compiler.stderr").write_bytes(c.stderr)
            row = {"fixture": source.name, "count": count, "compiler_exit": c.returncode}
            receipt["fixtures"].append(row)
            if c.returncode or c.stderr or re.search(rb"\b[HWEF]\d{4}\b", c.stdout) or not exe.is_file():
                raise ValueError(f"{source.name}: strict compile held; inspect retained logs")
            row["exe_sha256"] = digest(exe)
            r = subprocess.run([str(exe)], cwd=out, env=env, capture_output=True,
                               creationflags=subprocess.CREATE_NO_WINDOW)
            (out / "stdout").write_bytes(r.stdout)
            (out / "stderr").write_bytes(r.stderr)
            row.update(exit=r.returncode, stdout_sha256=digest(out / "stdout"),
                       stderr_sha256=digest(out / "stderr"), accepted=(r.returncode == 0
                       and not r.stderr and r.stdout == expected and digest(exe) == row["exe_sha256"]))
            if not row["accepted"]:
                raise ValueError(f"{source.name}: exact detached tape held; inspect retained logs")
        if any(digest(ROOT / p) != sha for p, sha in source_pin.items()):
            raise ValueError("SDK source changed while testing")
        receipt["accepted"] = True
        print(f"Integrated Win64 detached checks: {sum(n for _, _, n in plans)} PASS")
        return 0
    finally:
        (output / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")

if __name__ == "__main__":
    sys.exit(main())
