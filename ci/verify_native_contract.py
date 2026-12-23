#!/usr/bin/env python3
"""Verify the complete shipping binary against the current private SDK contract."""
from __future__ import annotations

import argparse
import ctypes as C
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "sdk/rune_bridge_contract.json"
MARKER = "rune_bridge_sdk_contract_v1"


class ContractError(RuntimeError):
    """The native library is not the complete current SDK implementation."""


def _unique_pairs(pairs):
    obj = {}
    for key, value in pairs:
        if key in obj:
            raise ContractError(f"Duplicate contract key: {key}")
        obj[key] = value
    return obj


def contract(path=MANIFEST):
    """Compute identity independently of generated client and runtime constants."""
    def not_integer(value):
        raise ContractError(f"Non-integral contract number: {value}")
    obj = json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=_unique_pairs,
                     parse_float=not_integer, parse_constant=not_integer)
    rows = obj["exports"]
    names = {row["name"] for row in rows}
    if (len(rows) != len(names) or MARKER not in names or
            {row["group"] for row in rows} != {"app", "diagnostic"}):
        raise ContractError("Incomplete or ambiguous shipping export manifest")
    canonical = json.dumps(obj, sort_keys=True, ensure_ascii=False,
                           separators=(",", ":"), allow_nan=False).encode("utf-8")
    return rows, hashlib.sha256(canonical).digest()


def _output(cmd):
    return subprocess.check_output(cmd, text=True, encoding="utf-8",
                                   env={**os.environ, "LC_ALL": "C"})


def elf_symbols(output):
    """Only direct definitions in the dynamic table count, never imports."""
    symbols = []
    for line in output.splitlines():
        fields = line.strip().split(None, 7)
        if len(fields) != 8 or not fields[0].removesuffix(":").isdigit():
            continue
        _, _, _, kind, binding, visibility, section, name = fields
        if binding not in ("GLOBAL", "WEAK", "UNIQUE") or visibility not in ("DEFAULT", "PROTECTED") or section == "UND":
            continue
        if kind != "FUNC":
            raise ContractError(f"Unexpected non-function dynamic export: {name} ({kind})")
        symbols.append(name)
    return symbols


def read_exports(library):
    if platform.system() == "Windows":
        shell = shutil.which("pwsh") or shutil.which("powershell")
        if not shell:
            raise ContractError("PowerShell is required to verify Win64 PE exports")
        return json.loads(_output([shell, "-NoProfile", "-File", str(ROOT / "tests/acceptance/check_exports_win64.ps1"),
                                   "-Path", str(library), "-ListOwnJson"]))
    if platform.system() != "Linux":
        raise ContractError("Supported shipping hosts are x86-64 Windows and Linux")
    with library.open("rb") as f:
        ident = f.read(20)
    if ident[:6] != b"\x7fELF\x02\x01" or ident[16:20] != b"\x03\0\x3e\0":
        raise ContractError("Expected an x86-64 little-endian ELF shared object")
    return elf_symbols(_output(["readelf", "--wide", "--dyn-syms", str(library)]))


def require_exact_exports(rows, actual):
    wanted = {row["name"] for row in rows}
    found = set(actual)
    if len(found) != len(actual) or wanted != found:
        raise ContractError(f"Incompatible shipping exports: missing={sorted(wanted-found)}, "
                            f"unexpected={sorted(found-wanted)}, duplicates={len(actual)-len(found)}")


def check_marker(fn, digest):
    """No host allocation or application export call precedes this mandatory bootstrap."""
    if len(digest) != 32:
        raise ContractError("Invalid contract digest length")
    fn.argtypes = [C.POINTER(C.c_uint8), C.c_uint32]
    fn.restype = C.c_int32
    if fn(None, 0) != -1 or fn(None, 32) != -1:
        raise ContractError("Invalid null-buffer contract result")
    for cap in (0, 1, 31, 32, 39):
        fill = 0xa5
        initial = bytearray([fill] * 48)
        # A future valid digest can contain any byte, including the guard or
        # zero. Its required output must differ at every offset before calling.
        if cap >= len(digest):
            initial[4:4+len(digest)] = bytes(v ^ 0xff for v in digest)
        raw = (C.c_uint8 * 48)(*initial)
        ptr = C.cast(C.byref(raw, 4), C.POINTER(C.c_uint8))
        code = fn(ptr, cap)
        expected = bytearray(initial)
        if cap >= len(digest):
            expected[4:4+len(digest)] = digest
        if code != (0 if cap >= len(digest) else -8) or bytes(raw) != expected:
            raise ContractError(f"Incompatible SDK contract bytes/result at capacity {cap}")


def verify(library, *, source_check=True):
    library = Path(library).resolve(strict=True)
    if C.sizeof(C.c_void_p) != 8:
        raise ContractError("A native 64-bit verifier is required")
    if source_check:
        subprocess.run([sys.executable, "-B", str(ROOT / "tools/generate_sdk_contract.py"), "--check"],
                       cwd=ROOT, check=True, stdout=sys.stderr)
    rows, expected = contract()
    actual = read_exports(library)
    require_exact_exports(rows, actual)
    module = C.CDLL(str(library))
    check_marker(getattr(module, MARKER), expected)
    for row in rows:
        getattr(module, row["name"])
    with library.open("rb") as f:
        lib_digest = hashlib.file_digest(f, "sha256").hexdigest()
    return {"schema": 1, "binary_sha256": lib_digest, "abi_sha256": expected.hex(),
            "app_exports": sum(r["group"] == "app" for r in rows),
            "diagnostic_exports": sum(r["group"] == "diagnostic" for r in rows),
            "exports": sorted(actual)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("library", type=Path)
    parser.add_argument("--json", type=Path, help="Write an additional machine-readable receipt")
    args = parser.parse_args()
    result = json.dumps(verify(args.library), indent=2) + "\n"
    if args.json:
        args.json.write_text(result, encoding="utf-8")
    print(result, end="")


if __name__ == "__main__":
    main()
