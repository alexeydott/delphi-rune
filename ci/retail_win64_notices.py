"""Bind Win64 retail notices to the exact Cargo link(s) before temporary build stages disappear."""
from __future__ import annotations

import argparse
from hashlib import sha256
import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import sys
import tempfile
from types import SimpleNamespace

import distribution_notices as dist
import rune_date_patch_cache as date_cache

ROOT = Path(__file__).resolve().parents[1]
TARGET = "x86_64-pc-windows-msvc"
SHELF = ROOT / "target/retail-notice-bundles/win64"
TOOLS = ROOT / "ci/distribution_notices.py"
NAMES = {"rune_bridge.dll":"rune_bridge", "RuneRenderStressRust.exe":"rune_bridge",
         **{v:k for k,v in dist.WIN_NAMES.items()}}
ALIAS_FILES = ("Rune-MIT.txt","Rune-SVG-BSD-3-Clause.txt","RuneHighlights-Apache-2.0.txt",
               "RuneHighlights-Attribution.txt","Inter-OFL.txt","roxmltree-MIT.txt","roxmltree-APACHE-2.0.txt")


def valid(ok, why):
    if not ok: raise ValueError(why)


def regular(path):
    path = Path(path)
    st = path.lstat()
    valid(stat.S_ISREG(st.st_mode) and not getattr(st, "st_file_attributes", 0) & 0x400,
          "expected a regular file, not a redirected leaf: "+str(path))
    return path


def no_redirects(path):
    for p in (Path(path), *Path(path).parents):
        if p.exists() or p.is_symlink():
            st=p.lstat()
            valid(not stat.S_ISLNK(st.st_mode) and not getattr(st, "st_file_attributes", 0) & 0x400,
                  "redirected notice directory: "+str(p))


def digest(path):
    with regular(path).open("rb") as f:
        h = sha256()
        for data in iter(lambda: f.read(1024*1024), b""): h.update(data)
        return h.hexdigest()


def keyspace():
    # A docs-only commit does not invalidate working evidence; a change to the
    # source legal inputs, collector, or pinned toolchain does. Do not copy
    # private build path receipts or Cargo metadata into the retail directory.
    names = (set(dist.notices.PROJECT_LICENSE_FILES) |
             {"licenses/"+p for p in dist.notices.NOTICE_SOURCE_FILES} |
             {"Cargo.toml","ci/distribution_notices.py","ci/sdk_notices.py","ci/native_inventory.py"})
    out = subprocess.check_output(["git","-C",str(ROOT),"ls-tree","-z","-r","HEAD","--",*sorted(names)])
    found = {row.split(b"\t",1)[1].decode() for row in out.split(b"\0") if row}
    valid(found == names,"commit the complete reviewed licensing inputs before generating retail packages")
    return sha256(out).hexdigest()


def slot(space, subject, leaves):
    key = json.dumps([space, subject, sorted(leaves.items())], separators=(",",":")).encode()
    return sha256(key).hexdigest()


def proof(bundle, subject):
    p = json.loads(bundle[dist.subject_build_file(subject)])
    valid(p["subject"]==subject and p["target"]==TARGET, "different subject or target in Win64 receipt")
    return p


def check_cache(directory, subject, leaves):
    no_redirects(directory)
    data = dist.read_bundle(directory)
    claims = proof(data,subject)["leaves"]
    valid(all(claims.get(k) == v for k,v in leaves.items()), "private notice bundle/retail leaf hash mismatch")
    extra = set(claims)-set(leaves)
    valid(not extra or (subject=="rune_bridge" and extra=={"RuneRenderStressRust.exe"}),
          "notice subject claims an unrelated or absent executable")
    return data


def remember(directory, shelf=SHELF, space=None):
    data = dist.read_bundle(directory)
    names = [p for p in data if p.startswith("notices/BUILD-") and p.endswith(".json")]
    valid(len(names)==1,"one observed link subject per Win64 notice bundle")
    subject=json.loads(data[names[0]])["subject"]; claimed=proof(data,subject)["leaves"]
    expected={n for n,k in NAMES.items() if k==subject}
    valid(set(claimed)==expected and all(re.fullmatch(r"[a-f0-9]{64}",v) for v in claimed.values()),
          "incomplete Win64 link proof")
    space = keyspace() if space is None else space; shelf=Path(shelf)
    no_redirects(shelf)
    shelf.mkdir(parents=True,exist_ok=True)
    views=[claimed]
    if subject=="rune_bridge":
        # A Pascal-only consumer can ship only the DLL. The active manifest
        # removes the absent stress EXE, without losing the underlying link evidence.
        views.append({"rune_bridge.dll":claimed["rune_bridge.dll"]})
    for view in views:
        dest=shelf/slot(space,subject,view)
        if not dest.exists():
            with tempfile.TemporaryDirectory(dir=shelf,prefix="incoming-") as tmp:
                ready=Path(tmp)/"bundle"
                dist.write_bundle(ready,data)
                try: ready.rename(dest)
                except OSError:
                    if not dest.is_dir(): raise
        prior=check_cache(dest,subject,view)
        if view==claimed:
            valid(prior==data,"ambiguous notice evidence for the same final binaries")


def resolve(out, incoming=(), *, shelf=SHELF, space=None):
    out=Path(out); files={n:out/n for n in NAMES if (out/n).exists()}
    supplied=set()
    for arg in incoming:
        name, sep, where=arg.partition("=")
        valid(sep and name in NAMES and name not in supplied, "invalid repeat or name in proposed retail leaf")
        supplied.add(name); files[name]=regular(where)
    groups={}
    for name,p in files.items():
        groups.setdefault(NAMES[name],{})[name]=digest(p)
    if "rune_bridge" in groups:
        valid("rune_bridge.dll" in groups["rune_bridge"],"Rust stress program has no canonical bridge in this package")
    space = keyspace() if space is None else space
    bundles=[]
    for subject,leaves in sorted(groups.items()):
        cache=Path(shelf)/slot(space,subject,leaves)
        valid(cache.is_dir(),"No exact notice evidence for "+", ".join(sorted(leaves))
              +"; use a fresh build-all-win64.ps1 stage or build the original native package before copying binaries.")
        check_cache(cache,subject,leaves); bundles.append(cache)
    return bundles


def old_paths(out, stage):
    out,stage=Path(out),Path(stage)
    new=set(dist.verify_retail(stage)); receipt=out/"notices/RETAIL.json"
    if receipt.is_file():
        old=set(dist.verify_retail(out))
    else:
        valid(not (out/"notices").exists() or not any((out/"notices").iterdir()),
              "unmanaged notice directory in previous installation")
        for key in new:
            p=out/key
            if p.exists(): valid(digest(p)==digest(stage/key),"unmanaged file collides with notice package: "+key)
        old=set()
    stale=old-new
    valid(all(k.startswith("notices/") for k in stale),"refusing to retire a file outside the managed notice tree")
    return sorted(stale)


def preflight(args):
    out=Path(args.out)
    if (out/"notices/RETAIL.json").is_file(): dist.verify_retail(out)
    elif (out/"notices").exists():
        valid(not any((out/"notices").iterdir()),"unmanaged notice files in requested output")
    legal = dist.legal_files(dist.repo_reader())
    for name,data in legal.items():
        if (out/name).exists() and not (out/"notices/RETAIL.json").exists():
            valid(regular(out/name).read_bytes()==data, "unmanaged retail license conflict: "+name)
    resolve(out,args.incoming)


def run_dist(*args):
    subprocess.run([sys.executable,"-B",str(TOOLS),*map(str,args)], cwd=ROOT, check=True)


def cargo_base(args):
    return ["rustup","run",args.toolchain,"cargo","--config",str(args.config)]


def metadata(args, out, *, core=False):
    cmd=cargo_base(args)+["metadata","--locked","--format-version","1","--filter-platform",TARGET,
                          "--manifest-path",str(args.manifest)]
    if core: cmd.extend(["--features","live-render-switch,bench-telemetry"])
    data=subprocess.check_output(cmd,cwd=ROOT)
    json.loads(data);out.write_bytes(data)


def collect(args, out, metadata_file, records, leaves):
    cmd=["collect","--subject",args.subject,"--target",TARGET,"--toolchain",args.toolchain,
         "--stage",args.manifest.parent,"--project-root",args.project_root,
         "--upstream",args.upstream,"--metadata",metadata_file,"--records",records,"--out",out]
    for path in leaves: cmd.extend(["--leaf",path])
    run_dist(*cmd);remember(out)


def standalone(args):
    work=args.project_root.resolve(strict=True); stage=args.manifest.resolve(strict=True).parent
    valid(stage==work/"examples/rust"/args.subject and args.binary==dist.WIN_NAMES[args.subject],
          "noncanonical standalone Rust package path or target name")
    with tempfile.TemporaryDirectory(prefix="link-notices-",dir=work) as tmp:
        tmp=Path(tmp); md=tmp/"metadata.json";log=tmp/"release-artifacts.jsonl";final=tmp/"cargo-final"
        metadata(args,md)
        meta=json.loads(md.read_bytes()); root=meta["resolve"]["root"]
        expected=(final/TARGET/"release"/args.binary).resolve(); builds=[]; finished=False
        env=dict(os.environ,CARGO_BUILD_BUILD_DIR=str(args.shared.resolve(strict=True)))
        cmd=cargo_base(args)+["build","--locked","--release","--target",TARGET,"--manifest-path",str(args.manifest),
                              "--target-dir",str(final),"--bin",Path(args.binary).stem,"--message-format=json"]
        with subprocess.Popen(cmd,cwd=ROOT,env=env,stdout=subprocess.PIPE,encoding="utf-8") as child, log.open("w",encoding="utf-8",newline="\n") as out:
            try:
                for line in child.stdout:
                    m=json.loads(line); why=m.get("reason")
                    if why=="compiler-artifact":
                        out.write(line)
                        if (m["package_id"]==root and m["target"]["name"]==Path(args.binary).stem and
                                m["target"]["kind"]==["bin"] and not m["profile"]["test"]):
                            valid(m.get("executable") and Path(m["manifest_path"]).resolve()==args.manifest.resolve(),
                                  "Cargo reported a different standalone manifest")
                            builds.append(Path(m["executable"]).resolve())
                    elif why=="compiler-message":
                        print(m["message"].get("rendered") or m["message"]["message"],file=sys.stderr,end="")
                    elif why=="build-finished": finished=m["success"] is True
            except BaseException: child.kill();raise
            rc=child.wait()
        valid(rc==0 and finished and builds==[expected],"Cargo did not finish one exact standalone Win64 release link")
        regular(expected)
        collect(args,tmp/"bundle",md,log,[expected])
        before=digest(expected);args.out_leaf.parent.mkdir(parents=True,exist_ok=True)
        shutil.copyfile(expected,args.out_leaf)
        valid(digest(args.out_leaf)==before,"standalone release bytes changed while freezing")


def bridge(args):
    with tempfile.TemporaryDirectory(prefix="link-notices-",dir=args.project_root) as tmp:
        tmp=Path(tmp);bundle=tmp/"bundle"
        if args.receipt:
            r=json.loads(args.receipt.read_bytes())
            # The sealed producer recorded the exact private path, not an arbitrary alternative checkout.
            m=date_cache.ordinary_path(Path(r["engine"]["manifest"]))
            valid(tuple(m.parts[-3:])==("crates","rune-media-av","Cargo.toml"),"unexpected candidate engine manifest")
            upstream=m.parents[2]
            caches=[ROOT/"target"]
            if os.environ.get("CARGO_TARGET_DIR"):
                cache=Path(os.environ["CARGO_TARGET_DIR"]);caches.extend((cache,cache.parent))
            with date_cache.owned_read_lease(upstream,caches):
                run_dist("candidate","--receipt",args.receipt,"--upstream",upstream,"--toolchain",args.toolchain,
                         "--rust-std-notice",args.standard,"--out",bundle)
                remember(bundle)
            return
        md=tmp/"metadata.json";metadata(args,md,core=True)
        collect(args,bundle,md,args.manifest.parent/"release-artifacts.jsonl",args.leaf)


def main():
    parser=argparse.ArgumentParser(description=__doc__);cmd=parser.add_subparsers(dest="action",required=True)
    for name in ("standalone","bridge"):
        p=cmd.add_parser(name);p.set_defaults(func=standalone if name=="standalone" else bridge)
        for arg in ("manifest","project-root","upstream","config"):p.add_argument("--"+arg,type=Path,required=(arg=="project-root" or name=="standalone"))
        p.add_argument("--toolchain",required=True)
        if name=="standalone":
            p.add_argument("--subject",choices=dist.WIN_NAMES,required=True)
            p.add_argument("--binary",required=True);p.add_argument("--shared",type=Path,required=True)
            p.add_argument("--out-leaf",type=Path,required=True)
        else:
            p.set_defaults(subject="rune_bridge");p.add_argument("--receipt",type=Path);p.add_argument("--standard",type=Path)
            p.add_argument("--leaf",type=Path,action="append",default=[])
    for name in ("preflight","install","stale"):
        p=cmd.add_parser(name);p.add_argument("--out",type=Path,required=True)
        if name=="preflight":
            p.add_argument("--incoming",action="append",default=[]);p.set_defaults(func=preflight)
        elif name=="install":
            p.set_defaults(func=lambda a:dist.install_retail(SimpleNamespace(out=a.out,bundle=resolve(a.out))))
        else:
            p.add_argument("--stage",type=Path,required=True)
            p.set_defaults(func=lambda a:print("\n".join(old_paths(a.out,a.stage))))
    args=parser.parse_args();args.func(args)


if __name__=="__main__":
    main()
