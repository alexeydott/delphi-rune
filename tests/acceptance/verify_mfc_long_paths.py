"""Real Win32 path/staging + paired publication regression for compiled MFC converter."""
from __future__ import annotations
import argparse
import ctypes
from ctypes import wintypes
import os
from pathlib import Path
import subprocess
import tempfile


def normal_path(path: Path) -> str:
    """Tests pass only ordinary paths to the CLI; prefix used by our own setup if necessary."""
    return str(path)


def setup_path(path: Path) -> Path:
    raw = str(path)
    return Path('\\\\?\\UNC\\' + raw[2:] if raw.startswith('\\\\') else '\\\\?\\' + raw)


def child_at_length(parent: Path, minimum: int) -> Path:
    while len(str(parent)) < minimum:
        length = min(45, max(2, minimum - len(str(parent)) - 1))
        parent /= "p" * length
    setup_path(parent).mkdir(parents=True, exist_ok=True)
    return parent


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--converter", required=True, type=Path)
    parser.add_argument("--tmp-dir", required=True, type=Path, help="existing private scratch parent")
    args = parser.parse_args()
    if os.name != "nt":
        print("SKIP: Win32 extended file names and paired publication")
        return
    exe = args.converter.resolve(strict=True)
    parent = args.tmp_dir.resolve(strict=True)
    fixture = b"<AFX_RIBBON><RIBBON_BAR><CATEGORIES><CATEGORY><NAME>Home</NAME></CATEGORY></CATEGORIES></RIBBON_BAR></AFX_RIBBON>"
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    open_file = k32.CreateFileW
    open_file.argtypes = [wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, wintypes.LPVOID,
                          wintypes.DWORD, wintypes.DWORD, wintypes.HANDLE]
    open_file.restype = wintypes.HANDLE
    close_file = k32.CloseHandle
    close_file.argtypes = [wintypes.HANDLE]
    close_file.restype = wintypes.BOOL
    with tempfile.TemporaryDirectory(dir=parent, prefix="mfc-longpath-") as work:
        base = Path(work)
        assert base.parent == parent
        def run(src, xml, report, cwd=base):
            return subprocess.run([exe, normal_path(src), "-o", normal_path(xml), "--report", normal_path(report)],
                                  cwd=cwd, capture_output=True, timeout=30)
        case1 = child_at_length(base, 224)
        src = base / "source.mfcribbon-ms"
        setup_path(src).write_bytes(fixture)
        xml = case1 / "out.xml"
        report = case1 / "out.json"
        cp = run(src, xml, report)
        assert cp.returncode == 0, f"short destination, long generated staging name: {cp.stderr!r}"
        assert b"<customUI" in setup_path(xml).read_bytes() and b"ribbonx_sha256" in setup_path(report).read_bytes()
        print(f"PASS staging path above 259 chars (ordinary XML path {len(str(xml))} chars)")
        deep = child_at_length(case1, 299)
        src = deep / "deep-source.mfcribbon-ms"
        xml = deep / "deep-target.xml"
        report = deep / "deep-report.json"
        setup_path(src).write_bytes(fixture)
        cp = run(src, xml, report)
        assert cp.returncode == 0, f"ordinary long absolute paths: {cp.stderr!r}"
        assert b"<customUI" in setup_path(xml).read_bytes()
        cp = run(src.relative_to(base), xml.relative_to(base), report.relative_to(base))
        assert cp.returncode == 0, f"long resolved relative paths: {cp.stderr!r}"
        print(f"PASS ordinary absolute + relative paths (longest {max(map(lambda p:len(str(p)),[src,xml,report]))} chars)")
        setup_path(xml).write_bytes(b"ORIGINAL XML")
        setup_path(report).write_bytes(b"ORIGINAL REPORT")
        handle = open_file(str(setup_path(report)), 0x80000000, 1, None, 3, 0x80, None)
        assert handle not in (None, ctypes.c_void_p(-1).value), f"test report lock could not open: {ctypes.get_last_error()}"
        try:
            cp = run(src, xml, report)
            assert cp.returncode != 0, "locked report should prevent publication"
        finally:
            assert close_file(handle)
        assert setup_path(xml).read_bytes() == b"ORIGINAL XML"
        assert setup_path(report).read_bytes() == b"ORIGINAL REPORT"
        assert not list(setup_path(deep).glob(".rune-ribbon-*.tmp"))
        print("PASS locked report: old XML restored, report unchanged, no staging files")


if __name__ == "__main__":
    main()
