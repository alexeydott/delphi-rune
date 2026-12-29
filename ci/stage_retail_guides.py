#!/usr/bin/env python3
"""Stage the authored offline runtime guides, retaining valid links without shipping SDK sources."""
from __future__ import annotations

import argparse
from functools import lru_cache
import os
from pathlib import Path
import re
import shutil
import subprocess
from urllib.parse import quote, unquote, urlsplit

ROOT = Path(__file__).resolve().parents[1]
GUIDES = tuple(stem + ".md" for stem in (
    "RIBBON-UI RIBBON-EDITORS RIBBON-EDITORS-PASCAL RIBBON-SURFACES RIBBON-COMMANDS-PASCAL RIBBON-SEARCH-PASCAL "
    "RIBBON-MFC-RESOURCES CONTROLS-WAVE4 CONTROLS-PASCAL CONTROLS-WAVE5 CONTROLS-RICH-PASCAL "
    "OBSERVATORY THEMES EMBEDDED-CONTROLS HOST-CONTROLLER PROJECTION VCL-MIGRATION MVVM INTEGRATED-OWNER-HEADER-DEV"
).split())
REPOSITORY = "https://github.com/alexeydott/delphi-rune/blob/"
TOKEN = re.compile(r'(?P<code>`+).*?(?P=code)|!?\[(?P<label>[^\]\n]+)\]\((?P<dest><[^>\n]+>|[^ )\n]+)(?P<title>\s+"[^"\n]*")?\)')
FENCE = re.compile(r"^ {0,3}(`{3,}|~{3,})")
FULL_SHA = re.compile(r"[0-9a-fA-F]{40}")


def git(root, *args):
    return subprocess.run(["git", "-C", str(root), *args], capture_output=True, check=True).stdout


def source_revision(root, explicit):
    if explicit and not FULL_SHA.fullmatch(explicit):
        raise ValueError("RUNE_SOURCE_REVISION must be a full 40-hex source commit")
    checkout = (root / ".git").exists() and shutil.which("git") is not None
    if not checkout:
        return (explicit or "").lower(), False
    head = git(root, "rev-parse", "--verify", "HEAD").decode("ascii").strip().lower()
    if not FULL_SHA.fullmatch(head) or (explicit and explicit.lower() != head):
        raise ValueError("RUNE_SOURCE_REVISION differs from the checked-out source commit")
    return head, True


def stage(root, output, explicit=None):
    root, output = root.resolve(strict=True), output.absolute()
    docs = root / "docs"
    if output.is_symlink() or output.resolve() == docs.resolve():
        raise ValueError("refusing to overwrite source guides or a symlink")
    revision, checkout = source_revision(root, explicit)
    shipped = {docs / name for name in GUIDES}

    @lru_cache(maxsize=None)
    def at_commit(name):
        # Uncommitted new sources cannot be linked at HEAD. Use a readable reference instead.
        if not checkout:
            return True
        try:
            git(root, "cat-file", "-e", revision + ":" + name)
            return True
        except subprocess.CalledProcessError:
            return False

    def render(line, source):
        def replace(m):
            if m["code"]:
                return m[0]
            target = m["dest"].strip("<>")
            url = urlsplit(target)
            if url.scheme in ("https", "http", "mailto") or target.startswith("#"):
                return m[0]
            if url.scheme or url.netloc or not url.path or url.path.startswith(("/", "\\")) or "\\" in url.path:
                raise ValueError(f"{source.name}: unsafe or unusable local link {target!r}")
            local = (source.parent / unquote(url.path)).resolve()
            if not local.is_relative_to(root) or not local.is_file():
                raise ValueError(f"{source.name}: missing or out-of-project link {target!r}")
            if local in shipped:
                return m[0]
            name = local.relative_to(root).as_posix()
            suffix = ("?" + url.query if url.query else "") + ("#" + url.fragment if url.fragment else "")
            if revision and at_commit(name):
                return f'[{m["label"]}]({REPOSITORY}{revision}/{quote(name)}{suffix}{m["title"] or ""})'
            return f'{m["label"]} (source repository: `{name}{suffix}`)'
        return TOKEN.sub(replace, line)

    result = {}
    for name in GUIDES:
        src = docs / name
        lines = []
        fence = ""
        for line in src.read_text(encoding="utf-8-sig").splitlines(keepends=True):
            mark = FENCE.match(line)
            if not fence and mark:
                fence = mark[1]
            elif fence and re.fullmatch(r" {0,3}" + re.escape(fence[0]) + "{" + str(len(fence)) + r",}[ \t]*", line.rstrip("\r\n")):
                fence = ""
            elif not fence:
                line = render(line, src)
            lines.append(line)
        result[name] = "".join(lines)
    output.mkdir(parents=True, exist_ok=True)
    for name in GUIDES:
        if (output / name).is_symlink():
            raise ValueError(f"refusing symlink output: {name}")
    for name, text in result.items():
        (output / name).write_text(text, encoding="utf-8", newline="\n")
    return tuple(result)


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__, epilog="Source archive without .git: optionally set RUNE_SOURCE_REVISION (40 hex) for pinned repository links.")
    cli.add_argument("output", type=Path, help="runtime docs directory (not the repository source docs)")
    args = cli.parse_args()
    try:
        for name in stage(ROOT, args.output, os.environ.get("RUNE_SOURCE_REVISION")):
            print(name)
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        cli.exit(1, f"Could not stage retail guides: {error}\n")
