"""Neutral Rust source paths for shipping binaries; never rewrite a linked artifact."""
from __future__ import annotations

import os
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
SEPARATOR = "\x1f"


def mappings(shared, upstream=None, env=None):
    """Stable roots across consecutive builds; no nonce or per-release stage in flags."""
    env = os.environ if env is None else env
    shared = Path(shared).resolve()
    values = {}
    def add(value, label):
        if value:
            p = Path(value).expanduser().resolve()
            if p != p.parent:
                values[str(p)] = label
    home = env.get("USERPROFILE") or env.get("HOME") or str(Path.home())
    add(home, "/rune-build/home")
    add(env.get("TEMP") or env.get("TMPDIR") or env.get("TMP"), "/rune-build/tmp")
    add(env.get("RUNNER_TEMP"), "/rune-build/runner")
    add(env.get("GITHUB_WORKSPACE"), "/rune-build/checkout")
    add(ROOT, "/rune-build/bridge")
    add(shared, "/rune-build/artifacts")
    add(env.get("CARGO_HOME") or Path(home)/".cargo", "/rune-build/cargo")
    add(env.get("RUSTUP_HOME") or Path(home)/".rustup", "/rune-build/toolchains")
    add(upstream, "/rune-build/rune")
    # Rust uses the last matching prefix. Put more specific paths last.
    return sorted(values.items(), key=lambda p: (len(p[0]), p[0]))


def spellings(path):
    variants = {path, path.replace("\\", "/")}
    if re.match(r"^[A-Za-z]:[\\/]", path):
        slash = path[2:].replace("\\", "/")
        variants.update([path[0].lower()+path[1:], path[0].upper()+path[1:],
                         "/mnt/"+path[0].lower()+slash, "\\\\?\\"+path])
    elif re.match(r"^/mnt/[A-Za-z]/", path):
        drive = path[5].upper()
        variants.update([drive+":"+path[6:], drive+":"+path[6:].replace("/", "\\")])
    return sorted(variants, key=lambda x: (len(x), x))


def flags(target, roots):
    result = []
    if target == "x86_64-pc-windows-msvc":
        # CARGO_ENCODED_RUSTFLAGS supersedes the project .cargo target block.
        result += ["-C", "target-feature=+crt-static", "-C", "link-arg=/PDBALTPATH:%_PDB%"]
    elif target != "x86_64-unknown-linux-gnu":
        raise RuntimeError(f"Unsupported private SDK target: {target}")
    for path, label in roots:
        for spelling in spellings(path):
            if "=" in spelling or SEPARATOR in spelling:
                raise RuntimeError("The release source path is not representable as a Rust path map")
            result.append(f"--remap-path-prefix={spelling}={label}")
    return result


def release_environment(target, shared, upstream=None, *, env=None):
    old = dict(os.environ if env is None else env)
    roots = mappings(shared, upstream, old)
    value = SEPARATOR.join(flags(target, roots))
    # Do not silently drop developer flags or accept debug/path settings that
    # were not checked. Ordinary, non-distribution Cargo is unaffected.
    if old.get("RUSTFLAGS") or old.get("CARGO_ENCODED_RUSTFLAGS") not in (None, "", value):
        raise RuntimeError("Unset custom RUSTFLAGS/CARGO_ENCODED_RUSTFLAGS for the reproducible SDK release")
    return dict(old, CARGO_ENCODED_RUSTFLAGS=value), roots


def verify_binary(path, roots):
    """Check physical bytes before publishing, including UTF-16 PE strings."""
    path = Path(path)
    blob = path.read_bytes().lower()
    needles = set()
    for source, _ in roots:
        for spelling in spellings(source):
            needles.add(spelling.rstrip("/\\") + ("/" if "/" in spelling and "\\" not in spelling else "\\"))
            # Also catch a standalone absolute build root (for example
            # CARGO_MANIFEST_DIR) rather than only files beneath it. The generic
            # /tmp root is too short to match as a substring of arbitrary names.
            if len(spelling) >= 8:
                needles.add(spelling.rstrip("/" + chr(92)))
            if re.match(r"^/mnt/[A-Za-z]/", spelling):
                needles.add(spelling[:7])
            if re.match(r"^[A-Za-z]:[\\/]projects[\\/]", spelling, re.I):
                needles.add(spelling[:12])
    for needle in needles:
        for encoding in ("utf-8", "utf-16-le"):
            if any(n.encode(encoding).lower() in blob for n in {needle, needle.casefold()}):
                raise RuntimeError(f"Private build path ({encoding}) remains in {path.name}")
    return {"remapped": True, "utf8_and_utf16_checked": True,
            "virtual_roots": sorted({public for _,public in roots})}


def upstream_from_config(config):
    if not config:
        return None
    import tomllib
    with Path(config).open("rb") as f:
        patch = tomllib.load(f).get("patch", {}).get("https://github.com/anomalyco/rune", {})
    path = patch.get("rune", {}).get("path")
    return Path(path).parents[1] if path else None

if __name__ == "__main__":
    import argparse
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", required=True)
    parser.add_argument("--shared", type=Path, required=True)
    parser.add_argument("--upstream", type=Path, required=True)
    args = parser.parse_args()
    env, _ = release_environment(args.target, args.shared, args.upstream)
    print(env["CARGO_ENCODED_RUSTFLAGS"])
