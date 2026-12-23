"""Cross-check a compiled RuneMfcParserContract[.exe] against ElementTree.

Usage: python tests/acceptance/verify_mfc_parser_contract.py --probe PATH
The test never downloads XML or installs libraries. All temporary input lives
under the selected checkout's target/mfc-converter (or explicit --scratch).
"""
from __future__ import annotations

import argparse
import collections
import hashlib
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET


def tree_signature(data: bytes) -> tuple[int, str]:
    """Independent node/text/ET-path oracle for the accepted, local fixtures."""
    tree = ET.fromstring(data)
    sequence = []

    def visit(node, path):
        sequence.append(node.tag + "\1" + (node.text or "") + "\2" + path + "\3")
        ordinals = collections.Counter()
        for child in node:
            ordinals[child.tag] += 1
            visit(child, f"{path}/{child.tag}[{ordinals[child.tag]}]")

    visit(tree, tree.tag)
    return len(sequence), hashlib.sha256("".join(sequence).encode()).hexdigest()


def fields(result):
    return dict(line.split("=", 1) for line in result.stdout.splitlines() if "=" in line)


def run_contract(probe: Path, repo: Path, tmp: Path, library_failure_checks: bool) -> int:
    count = 0

    def check(label, passed, details=None):
        nonlocal count
        if not passed:
            raise AssertionError(f"{label}: {details}")
        count += 1

    def invoke(path=None, *options, env=None):
        return subprocess.run(
            [str(probe)] + ([str(path)] if path is not None else []) + list(options),
            capture_output=True, timeout=30, check=False,
            text=True, encoding="utf-8", errors="replace", env=env)

    def store(name, data):
        p = tmp / name
        p.write_bytes(data)
        return p

    empty = invoke()
    check("empty digest", empty.returncode == 0 and
          empty.stdout.strip() == hashlib.sha256(b"").hexdigest(), empty)

    def exact_tree(label, source, data, *opts, api=False):
        nodes, tree = tree_signature(data)
        actual = invoke(source, *opts)
        expected = {"source": hashlib.sha256(data).hexdigest(),
                    "count": str(nodes), "tree": tree}
        if api:
            expected["api"] = "ok"
        check(label, actual.returncode == 0 and fields(actual) == expected, actual)
        return nodes, tree

    for name in ("bim", "fbx", "gadgets", "tulip"):
        path = repo / f"examples/pascal/RuneRibbonGallery/samples/ribbon-sample-mfc-{name}.mfcribbon-ms"
        nodes, tree = exact_tree(path.name, path, path.read_bytes())
        print(f"{path.stem}: {nodes} nodes; tree {tree}")

    body = ("<AFX_RIBBON><RIBBON_BAR><CAT>a<!--comment-->b&amp;"
            "<NAME>\u00a0home\u3000</NAME> tail <NAME>x</NAME></CAT>"
            "<NAME>\u8857\u9053 \U0001f7e2</NAME><G/><G><TARGET>found</TARGET></G>"
            "</RIBBON_BAR></AFX_RIBBON>")
    valid = None
    for name, encoding, bom, declaration in [
        ("u8", "utf-8", b"", "UTF-8"),
        ("u8bom", "utf-8", b"\xef\xbb\xbf", "utf-8"),
        ("u16le", "utf-16le", b"\xff\xfe", "UTF-16"),
        ("u16be", "utf-16be", b"\xfe\xff", "UTF-16"),
    ]:
        data = bom + (f"<?xml version='1.0' encoding='{declaration}'?>" + body).encode(encoding)
        path = store(name + ".xml", data)
        exact_tree(name, path, data, "--paths", api=True)
        if name == "u8":
            valid = path
            if sys.platform == "win32":
                exact_tree("existing Windows STA", path, data, "--sta")

    def wrap(extra):
        return f"<AFX_RIBBON><RIBBON_BAR>{extra}</RIBBON_BAR></AFX_RIBBON>".encode()

    def attr(n):
        return "<A " + " ".join(f'a{i}="0"' for i in range(n)) + "/>"

    giant = "<A>" + "x" * (4 * 1024**2 - len(wrap("<A></A>"))) + "</A>"
    cases = [
        ("depth96", wrap("<A>" * 94 + "</A>" * 94), True),
        ("depth97", wrap("<A>" * 95 + "</A>" * 95), False),
        ("80000nodes", wrap("<A/>" * 79998), True),
        ("80001nodes", wrap("<A/>" * 79999), False),
        ("32attrs", wrap(attr(32)), True), ("33attrs", wrap(attr(33)), False),
        ("64tag", wrap("<" + "a" * 64 + "/>"), True),
        ("65tag", wrap("<" + "a" * 65 + "/>"), False),
        ("4mib", wrap(giant), True), ("4mibplus", b" " * (4 * 1024**2 + 1), False),
        ("dtd", b"<!DOCTYPE AFX_RIBBON>" + wrap(""), False),
        ("dtd-utf16", ("<!DOCTYPE AFX_RIBBON>" + wrap("").decode()).encode("utf-16"), False),
        ("xmlns", wrap('<A xmlns=""/>'), False),
        ("prefix", wrap('<A xmlns:p="urn:demo"><p:X/></A>'), False),
        ("xmlattr", wrap('<A xml:lang="en"/>'), False),
        ("badutf8", wrap("x").replace(b"x", b"\xff"), False),
        ("mismatch", b"<AFX_RIBBON><RIBBON_BAR></AFX_RIBBON>", False),
        ("multi", wrap("") + wrap(""), False), ("nobar", b"<AFX_RIBBON/>", False),
        ("2bar", b"<AFX_RIBBON><RIBBON_BAR/><RIBBON_BAR/></AFX_RIBBON>", False),
        ("foreignencoding", b'<?xml version="1.0" encoding="ISO-8859-1"?>' + wrap(""), False),
        ("leadingroot", b"junk" + wrap(""), False), ("empty", b"", False),
    ]
    for label, data, accepted in cases:
        actual = invoke(store(label + ".xml", data), "--only-count")
        passed = (actual.returncode == 0 if accepted else
                  actual.returncode == 3 and "EMfcXmlError" in actual.stderr)
        check(label, passed, actual)

    tag = "a" * 60
    deep = store("long-location.xml", wrap(f"<{tag}>" * 42 + f"</{tag}>" * 42))
    actual = invoke(deep, "--only-count")
    check("no eager path growth", actual.returncode == 0 and fields(actual)["count"] == "44", actual)
    actual = invoke(deep)
    check("bounded diagnostic location", actual.returncode == 3 and
          "EMfcXmlError" in actual.stderr, actual)

    if library_failure_checks:
        if not sys.platform.startswith("linux") or not Path("/proc/self/maps").is_file():
            raise ValueError("--check-linux-providers requires Linux /proc")
        # No custom DLL or code is generated. A private soname alias to an already
        # loaded OS math library simulates an incomplete provider in the child only.
        libm = next((Path(p.split(None, 5)[-1]) for p in
                    Path("/proc/self/maps").read_text().splitlines() if "/libm.so." in p), None)
        if not libm or not libm.is_file():
            raise RuntimeError("could not locate process libm for optional provider test")
        for soname, error, doc in [
            ("libexpat.so.1", "EMfcXmlError", valid), ("libcrypto.so.3", "EMfcDigestError", None)
        ]:
            folder = tmp / ("probe-" + soname)
            folder.mkdir()
            (folder / soname).symlink_to(libm)
            env = dict(os.environ)
            env["LD_LIBRARY_PATH"] = str(folder) + (
                os.pathsep + env["LD_LIBRARY_PATH"] if env.get("LD_LIBRARY_PATH") else "")
            actual = invoke(doc, env=env)
            check(soname + " missing ABI", actual.returncode == 3 and error in actual.stderr,
                  actual)

    return count


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--probe", type=Path, required=True)
    parser.add_argument("--scratch", type=Path)
    parser.add_argument("--check-linux-providers", action="store_true")
    args = parser.parse_args()
    probe = args.probe.resolve(strict=True)
    repo = Path(__file__).resolve().parents[2]
    scratch = (args.scratch or repo / "target/mfc-converter").resolve()
    scratch.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=scratch, prefix="parser-contract-") as directory:
        count = run_contract(probe, repo, Path(directory), args.check_linux_providers)
    print(f"PASS: {count} checks ({sys.platform})")


if __name__ == "__main__":
    main()
