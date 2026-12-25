#!/usr/bin/env python3
"""Verify and migrate one exact SDK-owned Rune DateField cache, never repin.

The prior DateField intent cumulative patch is migration-only. Fresh/native builds
apply the stable-segment cumulative successor after DatePicker. Whole-tree proof uses a private Git index
and object directory, including untracked-file rejection. No network access.
"""
from __future__ import annotations

import argparse
from dataclasses import dataclass
from contextlib import contextmanager
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import subprocess
import tempfile
import stat
import uuid

DATE_PIN = "d2cf2fd99fc7b7307d5809ee8af0edaabce84461"
OLD_NAME = "rune-ribbon-datefield-intent-cumulative.patch"
OLD_SHA = "713385e2921257454f22c93786dec0cf34512274fff5b6ef49f2b9dbbded10f7"
NEW_NAME = "rune-ribbon-datefield-stable-cumulative.patch"
NEW_SHA = "cb020cf0f74fabfdbacc29ed4347da75b282bbc1c82c57a20fec54b3cf05e63f"
DATE_PRE_PATCHES = {
    'rune-live-render.patch':'e81306b910c536dbe907529943b5fb802d7d15fd512960d801df7a7c46b62555',
    'rune-win32-explicit-hide.patch':'7719b94a2be52358e3a9122608b49d608afabaf3d7761615f8ba730acd3b13a8',
    'rune-gst-appsrc-pull.patch':'5c98c88d30d61374f56e6eceac0b69cf4345106764d13a86163a81b4e3e53c17',
    'rune-native-input-owner-tag.patch':'15a4268a408868f2dc2a45b0696a5e1b9c34f3a1a746d46a6b9c6b3e9ff20622',
    'rune-ribbon-datepicker.patch':'3cdebedcf6f0a89f65ee3fc72045b9b8f4f933797004840246d2fd5ffa899c7c',
}
DATE_STATES = {
    "pre": {
        "crates/rune-headless/src/date_time/date_field.rs": "1143df48fe3c474729a6931ab837857581bd7fd9fda68c7b066105cdc677c701",
        "crates/rune-headless/src/date_time/date_state.rs": "1a27dbf3dd9ec582a3952d451f58e6505ce9ac03ec08c78c386960725d938267",
        "crates/rune-headless/src/date_time/dt_field.rs": "6c03fc5eadb5b1a687cbda7ffa8ebf9594aaddf5fc6dca4991a3ce5d62751547",
        "crates/rune-headless/src/date_time/keys.rs": "77368f120864152c0e266f456daf89c6a891128e61e6601919cb171bec578307",
        "crates/rune-headless/src/date_time/machine.rs": "db9c5ca35711fa2734b5bcb86fc0cb7e4f880fed90c99fda086ee792caebcf84",
        "crates/rune-headless/src/date_time/mod.rs": "8589f79b418a04b4da44ea840d459ff974bbad7c17203fcef139e6c221d91999",
        "crates/rune-headless/src/date_time/picker.rs": "57a1d3120468ac67b06a5dc7286061da6a94bb2b1e2f9cd6e17c32f737c06390",
        "crates/rune-headless/src/date_time/wiring.rs": "fd7634029e51537a2be67551e09559303bdf403aec6a6a484bd1a0c32429fbd3",
        "crates/rune-kit-core/src/controls/date_picker/field.rs": "78f95a80af56ada7537f921fd05ecbd79b361fb19927675279e228b482286b7a",
        "crates/rune-kit-core/src/controls/date_picker/mod.rs": "add22de8900aa4fd69a4c134f4fb045c9dad6f14c53bedb615069515734c3276",
        "crates/rune-kit-core/src/lib.rs": "62b5d9103d62ca41fed70dc39cbdd4809b4c3bf8d7fb84e436926f86d984fd4f"
    },
    "old": {
        "crates/rune-headless/src/date_time/date_field.rs": "2adb53f6f8156c33ed7cd929cbc57a4081c70a20a320276895e7ca905e18d78e",
        "crates/rune-headless/src/date_time/date_state.rs": "2237772d03c65a5bfe99077d132c7a130ec415096792ae3cfa7b3e2860517048",
        "crates/rune-headless/src/date_time/dt_field.rs": "e111c6ee45415192c870173dc3e88448d80212ccb0bb0826fb9a3234fd08f42e",
        "crates/rune-headless/src/date_time/keys.rs": "50bffeba4bcf427591d8a49f8dcffbaea95158284a056c16e53299fee2a43573",
        "crates/rune-headless/src/date_time/machine.rs": "849d29038a44a0afa48beae793580a7223ff4bc1114be5ef8d93b4c1f5ec368e",
        "crates/rune-headless/src/date_time/mod.rs": "ecc97382de1ab684d8371630c40eaf64d3bfa18f9a5d5ba5e4fdc818954b09e6",
        "crates/rune-headless/src/date_time/picker.rs": "17e848be276c05c2c67a821a1c27a58bbc23a94fb09bdc4cf20405148efa5dff",
        "crates/rune-headless/src/date_time/wiring.rs": "8bf44d66999c1b53eb19435fdf8b347fa88f087af541f542da6df6df7c871436",
        "crates/rune-kit-core/src/controls/date_picker/field.rs": "6fe9a3374ee5131e55d36d2ad5a719898475ae951d7872ace0ba4ab444ccadf8",
        "crates/rune-kit-core/src/controls/date_picker/mod.rs": "b61168f8a0a7f50fb338153a42c397075909daf94f3785c5e0cc104dae39973d",
        "crates/rune-kit-core/src/lib.rs": "1658c14673888fdf3987277614d13c0b577e6a5c0dd7c0779bf2bc8d6e609247"
    },
    "new": {
        "crates/rune-headless/src/date_time/date_field.rs": "2adb53f6f8156c33ed7cd929cbc57a4081c70a20a320276895e7ca905e18d78e",
        "crates/rune-headless/src/date_time/date_state.rs": "2237772d03c65a5bfe99077d132c7a130ec415096792ae3cfa7b3e2860517048",
        "crates/rune-headless/src/date_time/dt_field.rs": "e111c6ee45415192c870173dc3e88448d80212ccb0bb0826fb9a3234fd08f42e",
        "crates/rune-headless/src/date_time/keys.rs": "50bffeba4bcf427591d8a49f8dcffbaea95158284a056c16e53299fee2a43573",
        "crates/rune-headless/src/date_time/machine.rs": "849d29038a44a0afa48beae793580a7223ff4bc1114be5ef8d93b4c1f5ec368e",
        "crates/rune-headless/src/date_time/mod.rs": "ecc97382de1ab684d8371630c40eaf64d3bfa18f9a5d5ba5e4fdc818954b09e6",
        "crates/rune-headless/src/date_time/picker.rs": "17e848be276c05c2c67a821a1c27a58bbc23a94fb09bdc4cf20405148efa5dff",
        "crates/rune-headless/src/date_time/wiring.rs": "8bf44d66999c1b53eb19435fdf8b347fa88f087af541f542da6df6df7c871436",
        "crates/rune-kit-core/src/controls/date_picker/field.rs": "77755da8520f4fac2eb2af575d45dacce012cac753441886f70bb4149ac60a24",
        "crates/rune-kit-core/src/controls/date_picker/mod.rs": "b61168f8a0a7f50fb338153a42c397075909daf94f3785c5e0cc104dae39973d",
        "crates/rune-kit-core/src/lib.rs": "1658c14673888fdf3987277614d13c0b577e6a5c0dd7c0779bf2bc8d6e609247"
    }
}


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def patch_key(pin, patches):
    return hashlib.sha256(json.dumps([pin, list(patches.items())]).encode()).hexdigest()[:16]


def clean_git_environment():
    env = dict(os.environ)
    # Native producers use an explicit pinned origin and never inherit a Git
    # worktree, config, object/replace store, script path or template override.
    for name in list(env):
        if name.upper().startswith("GIT_"):
            env.pop(name, None)
    env.update(GIT_OPTIONAL_LOCKS="0", GIT_NO_REPLACE_OBJECTS="1",
               GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_SYSTEM=os.devnull,
               GIT_CONFIG_GLOBAL=os.devnull, GIT_ATTR_NOSYSTEM="1", GIT_TERMINAL_PROMPT="0")
    return env


def git_prefix(upstream):
    return ["git", "-c", "core.autocrlf=false", "-c", "core.fsmonitor=false",
            "-c", "core.useBuiltinFSMonitor=false", "-C", str(upstream)]


def git(upstream, *args, env=None):
    return subprocess.check_output(
        [*git_prefix(upstream), *map(str, args)],
        env=clean_git_environment() if env is None else env,
    )


def linked_stat(info):
    return stat.S_ISLNK(info.st_mode) or bool(getattr(info,"st_file_attributes",0)&
        getattr(stat,"FILE_ATTRIBUTE_REPARSE_POINT",0))


def reparse(path):
    return linked_stat(path.lstat())


def ordinary_path(path, *, missing_leaf=False):
    """Do not follow symlinks, Windows junctions or any reparse ancestor."""
    absolute=Path(os.path.abspath(path))
    current=Path(absolute.anchor)
    for i,part in enumerate(absolute.parts[1:],1):
        current=current/part
        try:
            linked=reparse(current)
        except FileNotFoundError:
            if missing_leaf and i==len(absolute.parts)-1:
                return absolute
            raise
        if linked:
            raise RuntimeError(f"Refusing linked/reparse source or cache path: {current}")
    if absolute.resolve(strict=True)!=absolute:
        raise RuntimeError(f"Source/cache path does not resolve exactly: {absolute}")
    return absolute


def validate_git_checkout(upstream, *, owned=False):
    upstream=ordinary_path(upstream)
    if not upstream.is_dir():
        raise RuntimeError("Patched upstream is not a directory")
    dotgit=ordinary_path(upstream/".git")
    if dotgit.is_dir():
        directory=dotgit
    elif dotgit.is_file() and not owned:
        spec=dotgit.read_text(encoding="utf-8").strip()
        if not spec.startswith("gitdir: ") or "\n" in spec:
            raise RuntimeError("Invalid explicit Git worktree metadata")
        directory=ordinary_path(dotgit.parent/spec[8:])
    else:
        raise RuntimeError("SDK-owned source cache must contain an ordinary Git directory")
    if not directory.is_dir():
        raise RuntimeError("Git directory is not ordinary")
    common=directory
    common_file=ordinary_path(directory/"commondir",missing_leaf=True)
    if common_file.exists():
        if not common_file.is_file() or owned:
            raise RuntimeError("Unexpected common Git directory metadata")
        common=ordinary_path(directory/common_file.read_text(encoding="utf-8").strip())
    ordinary_path(common/"config")
    ordinary_path(directory/"HEAD")
    ordinary_path(common/"objects")
    refs=ordinary_path(common/"refs")
    if not refs.is_dir():
        raise RuntimeError("Git refs directory is not ordinary")
    # Ref metadata must not follow links even before Git's replace-ref guard.
    for parent,dirs,files in os.walk(refs,followlinks=False):
        for name in dirs+files:
            path=Path(parent)/name
            if reparse(path):
                raise RuntimeError(f"Refusing linked/reparse Git ref: {path}")
    ordinary_path(common/"packed-refs",missing_leaf=True)
    worktree_config=ordinary_path(directory/"config.worktree",missing_leaf=True)
    if worktree_config.exists():
        raise RuntimeError("Worktree-specific Git configuration is not permitted")
    actual=ordinary_path(Path(git(upstream,"rev-parse","--absolute-git-dir").decode("utf-8").strip()))
    if actual!=directory:
        raise RuntimeError("Git directory differs from verified metadata")
    if git(upstream,"for-each-ref","--format=%(refname)","refs/replace/"):
        raise RuntimeError("Git replace refs are not allowed in verified Rune sources")
    # No system/global/inherited config; inspect local config without includes.
    # Reject driver/attribute/worktree overrides before any diff/status/apply
    # that might invoke an external clean/filter or reinterpret pinned data.
    local=git(upstream,"config","--local","--no-includes","--null","--list")
    for item in local.split(b"\0"):
        if not item:
            continue
        key,_,value=item.partition(b"\n")
        key=key.lower()
        if (key.startswith((b"include.",b"includeif.",b"filter.",b"diff.")) or
            key in {b"core.attributesfile",b"core.worktree",b"core.hookspath",b"extensions.worktreeconfig",
                    b"core.sparsecheckout",b"core.sparsecheckoutcone"} or
            key in {b"core.fsmonitor",b"core.usebuiltinfsmonitor"} and value.lower() not in {b"false",b"no",b"0"}):
            raise RuntimeError("Unsafe local Git config in verified Rune source: "+key.decode("utf-8","replace"))
    info=common/"info"/"attributes"
    if info.exists() or info.is_symlink():
        ordinary_path(info)
        if info.read_bytes():
            raise RuntimeError("Local Git info/attributes overrides are not allowed in verified Rune sources")
    return upstream


@contextmanager
def owned_read_lease(upstream, caches):
    """All new SDK-owned source readers share the producer/migration lock.
    Explicit external source trees remain read-only; their owner must ensure
    they are not modified concurrently. Older producers cannot honor a newer
    lock and must be stopped normally before the one-time transition."""
    upstream=ordinary_path(upstream)
    parent=upstream.parent
    known={Path(os.path.abspath(c)) for c in caches}
    if parent not in known:
        yield
        return
    if upstream.name=="rune-patched-d2cf2fd":
        lock=ordinary_path(parent/"rune-win64-source.lock",missing_leaf=True)
        token=uuid.uuid4().hex.encode("ascii")
        try:
            fd=os.open(lock,os.O_CREAT|os.O_EXCL|os.O_RDWR,0o600)
        except FileExistsError as e:
            raise RuntimeError("SDK-owned Win64 Rune source is already locked; do not disturb an active build") from e
        try:
            os.write(fd,token);os.fsync(fd)
            yield
        finally:
            os.close(fd)
            if ordinary_path(lock).read_bytes()!=token:
                raise RuntimeError("SDK-owned source lock changed; refusing removal")
            lock.unlink()
    elif upstream.name.startswith("rune-source-"):
        lock=ordinary_path(parent/"fpc-native-source",missing_leaf=True)
        try:
            lock.mkdir(mode=0o700)
        except FileExistsError as e:
            raise RuntimeError("SDK-owned Linux Rune source is already locked; do not disturb an active build") from e
        identity=lock.stat()
        try:
            yield
        finally:
            current=ordinary_path(lock).stat()
            if (current.st_dev,current.st_ino)!=(identity.st_dev,identity.st_ino):
                raise RuntimeError("SDK-owned source lock replaced; refusing removal")
            lock.rmdir()  # only the exact empty directory created here
    else:
        yield


def validate_expected_files(upstream, listing):
    # Do not let Git treat an identical copy behind a junction or symlink as
    # canonical. The reviewed pinned Rune tree has regular tracked files only.
    # Cache each checked ancestor; every tracked leaf is independently lstat'd.
    checked={upstream}
    entries=[]
    for entry in listing.split(b"\0"):
        if not entry:
            continue
        metadata,separator,name=entry.partition(b"\t")
        mode,oid,stage=metadata.split(b" ")
        if (not separator or mode not in {b"100644",b"100755"} or stage!=b"0" or len(oid)!=40 or
                any(c not in b"0123456789abcdef" for c in oid)):
            raise RuntimeError("Pinned Rune index contains a non-regular entry")
        relative=PurePosixPath(name.decode("utf-8"))
        if relative.is_absolute() or ".." in relative.parts or not relative.parts:
            raise RuntimeError("Unsafe expected Rune source path")
        parent=upstream
        for part in relative.parts[:-1]:
            parent=parent/part
            if parent not in checked:
                info=parent.lstat()
                if linked_stat(info) or not stat.S_ISDIR(info.st_mode):
                    raise RuntimeError(f"Refusing linked/reparse expected Rune directory: {parent}")
                checked.add(parent)
        leaf=parent/relative.parts[-1]
        info=leaf.lstat()
        if linked_stat(info) or not stat.S_ISREG(info.st_mode):
            raise RuntimeError(f"Refusing non-regular or linked/reparse expected Rune file: {leaf}")
        entries.append((leaf,mode,oid,info))
    return entries


def file_identity(info):
    return info.st_dev,info.st_ino,info.st_size,info.st_mtime_ns,info.st_mode


def raw_blob_matches(entry,check_mode):
    path,mode,oid,observed=entry
    # A byte-for-byte raw Git object match is stronger than canonical text
    # comparison. Mode comparison follows Git's executable bit policy.
    if check_mode and bool(observed.st_mode&stat.S_IXUSR)!=(mode==b"100755"):
        return False
    flags=os.O_RDONLY|getattr(os,"O_NOFOLLOW",0)|getattr(os,"O_BINARY",0)
    fd=os.open(path,flags)
    with os.fdopen(fd,"rb") as stream:
        initial=os.fstat(stream.fileno())
        if linked_stat(initial) or not stat.S_ISREG(initial.st_mode) or file_identity(initial)!=file_identity(observed):
            raise RuntimeError(f"Expected Rune source changed during verification: {path}")
        # This is the Git SHA-1 object address, not a new security primitive.
        h=hashlib.sha1(f"blob {initial.st_size}\0".encode("ascii"),usedforsecurity=False)
        remaining=initial.st_size
        while remaining:
            data=stream.read(min(remaining,1024*1024))
            if not data:
                raise RuntimeError(f"Expected Rune source shrank during verification: {path}")
            h.update(data);remaining-=len(data)
        if stream.read(1) or file_identity(os.fstat(stream.fileno()))!=file_identity(initial):
            raise RuntimeError(f"Expected Rune source changed during verification: {path}")
    return h.hexdigest().encode("ascii")==oid


def raw_blobs_match(entries,check_mode):
    # Bounded submissions and at most four streaming reads. On WSL this
    # avoids rereading every expected blob through Git's private stat-empty
    # index when the source is already byte-identical.
    with ThreadPoolExecutor(max_workers=4) as workers:
        for offset in range(0,len(entries),64):
            if not all(workers.map(lambda item:raw_blob_matches(item,check_mode),entries[offset:offset+64])):
                return False
    return True


def git_filemode(upstream):
    value=subprocess.run([*git_prefix(upstream),"config","--bool","--get","core.filemode"],
                         stdout=subprocess.PIPE,env=clean_git_environment())
    if value.returncode==1:
        return True
    if value.returncode or value.stdout.strip() not in {b"true",b"false"}:
        raise RuntimeError("Cannot determine verified Git file mode policy")
    return value.stdout.strip()==b"true"


def verify_tree(upstream, work, pin, root, patches, *, diagnostic_paths=False):
    """Replay the exact canonical patchset in a private index, then inspect
    every actual tracked/untracked working-tree entry. No checkout writes."""
    upstream=validate_git_checkout(upstream)
    if git(upstream, "rev-parse", "HEAD").decode("ascii").strip() != pin:
        raise RuntimeError("Patched upstream is not at the pinned Rune commit")
    if subprocess.run([*git_prefix(upstream), "diff", "--cached", "--quiet", "--no-ext-diff", "HEAD", "--"],
                      env=clean_git_environment()).returncode:
        raise RuntimeError("Patched upstream contains staged changes")
    original_objects = str(ordinary_path(Path(git(upstream, "rev-parse", "--path-format=absolute",
                                              "--git-path", "objects").decode("utf-8").strip())))
    with tempfile.TemporaryDirectory(prefix="git-proof-", dir=work) as directory:
        proof = Path(directory)
        objects = proof / "objects"
        objects.mkdir()
        env = clean_git_environment()
        env.update(GIT_OBJECT_DIRECTORY=str(objects), GIT_ALTERNATE_OBJECT_DIRECTORIES=original_objects,
                   GIT_INDEX_FILE=str(proof / "index"), GIT_OPTIONAL_LOCKS="0")
        def check(*args):
            return git(upstream, *args, env=env)
        check("read-tree", pin)
        for name, expected in patches.items():
            patch = root / "benchmarks/rune-compare" / name
            if digest(patch) != expected:
                raise RuntimeError(f"Patch hash mismatch: {patch}")
            check("apply", "--cached", "--whitespace=nowarn", str(patch))
        expected = check("write-tree").decode("ascii").strip()
        entries=validate_expected_files(upstream,check("ls-files","--stage","-z"))
        real={name.decode("utf-8") for name in git(upstream,"ls-files","-z").split(b"\0") if name}
        head={name.decode("utf-8") for name in git(upstream,"ls-tree","-r","--name-only","-z","HEAD").split(b"\0") if name}
        expected_names={entry[0].relative_to(upstream).as_posix() for entry in entries}
        if real-(head|expected_names):
            raise RuntimeError("Patched upstream contains unexpected real index paths")
        # Canonical Git bytes may differ from Windows CRLF working-tree
        # spelling on unchanged text. Exact touched Date postimages are
        # independently raw-hashed by Transition.classify.
        prefix = git_prefix(upstream)
        exact_raw=(os.name!="nt" and raw_blobs_match(entries,git_filemode(upstream)))
        if not exact_raw and subprocess.run([*prefix, "-c", "core.autocrlf=input", "diff", "--quiet", "--no-ext-diff", expected, "--"], env=env).returncode:
            raise RuntimeError("Patched upstream working tree differs from the pinned revision plus reviewed patches")
        if check("ls-files", "--others", "-z"):
            raise RuntimeError("Patched upstream contains extra files; use a clean source checkout")
        if diagnostic_paths:
            # The private expected tree is available only while this index
            # and object store exist. Derive changed paths before disposal.
            changed=None
            if exact_raw:
                raw=check("diff-tree","--no-commit-id","--no-renames","--name-only","-r","-z","HEAD",expected,"--")
                paths=tuple(x.decode("utf-8") for x in raw.split(b"\0") if x)
                if len(paths)<=1024 and sum(len(x.encode("utf-8"))+12 for x in paths)<=65536:
                    changed=paths
            return expected,changed
        return expected


def diagnostic_fingerprints(upstream,changed):
    """After *proven* raw exact tree, inspect only changed actual paths.
    This preserves original worktree/index diff/status bytes. Unknown
    paths or untracked directory grouping use the original full command."""
    if changed is None:
        return git(upstream,"diff","--binary","HEAD"),git(upstream,"status","--porcelain")
    # An intent-to-add entry may not be considered a staged change by Git.
    # Detect any such unexpected real index path before narrowing.
    real={name.decode("utf-8") for name in git(upstream,"ls-files","-z").split(b"\0") if name}
    head={name.decode("utf-8") for name in git(upstream,"ls-tree","-r","--name-only","-z","HEAD").split(b"\0") if name}
    if real-(head|set(changed)):
        raise RuntimeError("Patched upstream contains unexpected real index paths")
    if not changed:
        return b"",b""
    literal=tuple(":(literal)"+path for path in changed)
    diff=git(upstream,"diff","--binary","HEAD","--",*literal)
    # Default porcelain folds a completely untracked directory into a
    # directory row. A file-only pathspec could change that spelling.
    # Preserve full status in precisely that uncertain case.
    parents={""}
    for name in real:
        parent=PurePosixPath(name).parent
        while parent!=PurePosixPath("."):
            parents.add(parent.as_posix());parent=parent.parent
    uncertain=any(path not in real and PurePosixPath(path).parent.as_posix() not in parents|{"."}
                  for path in changed)
    status=git(upstream,"status","--porcelain") if uncertain else git(upstream,"status","--porcelain","--",*literal)
    return diff,status


def regular_source(upstream, name):
    relative = PurePosixPath(name)
    if relative.is_absolute() or ".." in relative.parts or relative.as_posix() != name or "\\" in name:
        raise RuntimeError("Unsafe reviewed migration source path")
    current = upstream
    for part in relative.parts:
        current = current / part
        if reparse(current):
            raise RuntimeError(f"Refusing linked/reparse migration source: {current}")
    if not current.is_file() or not current.is_relative_to(upstream):
        raise RuntimeError(f"Missing migration source: {current}")
    return current


@dataclass(frozen=True)
class Transition:
    root: Path
    pin: str
    pre_patches: dict
    old_patches: dict
    new_patches: dict
    states: dict
    old_name: str
    new_name: str
    legacy_keys: tuple[str, ...] = ()

    def previous_key(self):
        return patch_key(self.pin, self.old_patches)

    def previous_keys(self):
        # Recognize only reviewed historical owned paths, not arbitrary
        # directories. Their current contents must still prove exact old/new.
        return tuple(dict.fromkeys((self.previous_key(), *self.legacy_keys)))

    def previous_owned_path(self, directory):
        for key in self.previous_keys():
            candidate=directory/("rune-source-"+key)
            if candidate.exists() or candidate.is_symlink():
                return candidate
        return None

    def patchfile(self, name, expected):
        path = self.root / "benchmarks/rune-compare" / name
        if digest(path) != expected:
            raise RuntimeError(f"Patch hash mismatch: {path}")
        return path

    def classify(self, upstream, work):
        """Exact raw pre/old/new touched files plus independent full-tree proof.
        Classifying a mixed checkout never writes it."""
        upstream=ordinary_path(upstream)
        if not upstream.is_dir():
            raise RuntimeError(f"Refusing non-directory migration source: {upstream}")
        names = set(self.states["pre"])
        if names != set(self.states["old"]) or names != set(self.states["new"]):
            raise RuntimeError("Invalid reviewed DateField transition state table")
        files = {name: digest(regular_source(upstream, name)) for name in sorted(names)}
        matches = [state for state in ("pre", "old", "new") if files == self.states[state]]
        if len(matches) != 1:
            raise RuntimeError("Mixed or unrecognized DateField patch state; refusing to modify source")
        state = matches[0]
        patches = {"pre": self.pre_patches, "old": self.old_patches, "new": self.new_patches}[state]
        tree,changed = verify_tree(upstream,work,self.pin,self.root,patches,diagnostic_paths=True)
        raw_diff,status=diagnostic_fingerprints(upstream,changed)
        return {"state": state, "tree": tree, "files": files,
                "raw_diff_sha256": hashlib.sha256(raw_diff).hexdigest(),
                "status_sha256": hashlib.sha256(status).hexdigest()}

    def apply_patch(self, upstream, file, reverse=False):
        options = ["-R"] if reverse else []
        git(upstream, "apply", *options, "--check", "--whitespace=error", file)
        git(upstream, "apply", *options, "--whitespace=error", file)

    def migrate(self, upstream, work, *, owned_cache, allow_pre=False):
        """Caller owns/exclusively locks this cache. Exact old→pre→new only;
        a failure rolls back exact reviewed patch states, never git reset."""
        owned_cache=ordinary_path(owned_cache)
        upstream=validate_git_checkout(upstream,owned=True)
        if upstream.parent!=owned_cache or upstream.name not in {"rune-source-"+k for k in self.previous_keys()}:
            raise RuntimeError("Refusing migration outside an exact SDK-owned predecessor cache path")
        before = self.classify(upstream, work)
        original = before["state"]
        if original == "new":
            return before
        if original == "pre" and not allow_pre:
            raise RuntimeError("Previous-key cache is not at the exact previous DateField patchset")
        old = self.patchfile(self.old_name, self.old_patches[self.old_name])
        new = self.patchfile(self.new_name, self.new_patches[self.new_name])
        stamps = {name: regular_source(upstream, name).stat() for name in before["files"]}
        try:
            if original == "old":
                self.apply_patch(upstream, old, reverse=True)
                if self.classify(upstream, work)["state"] != "pre":
                    raise RuntimeError("Old DateField patch did not reverse to exact preimage")
            self.apply_patch(upstream, new)
            after = self.classify(upstream, work)
            if after["state"] != "new":
                raise RuntimeError("Cumulative DateField patch did not reach exact postimage")
            git(upstream, "apply", "-R", "--check", new)
            return after
        except BaseException:
            try:
                # Derive rollback only from independently verified exact states.
                # A partially modified/unrecognized checkout is reported, not reset.
                state = self.classify(upstream, work)["state"]
                if state == "new":
                    self.apply_patch(upstream, new, reverse=True)
                    state = self.classify(upstream, work)["state"]
                if original == "old" and state == "pre":
                    self.apply_patch(upstream, old)
                restored = self.classify(upstream, work)
                if restored != before:
                    raise RuntimeError("DateField migration rollback does not match the original raw source/tree/status")
                for name, stamp in stamps.items():
                    os.utime(regular_source(upstream, name), ns=(stamp.st_atime_ns, stamp.st_mtime_ns))
            except BaseException as rollback:
                raise RuntimeError("DateField migration failed and exact rollback could not be proved; refusing reset/redownload") from rollback
            raise


def configured_transition(root, pin, patches):
    # Only the exact reviewed current release recognizes this one predecessor.
    # Other patchsets (including generic verifier tests) are not migration targets.
    if pin != DATE_PIN or patches.get(NEW_NAME) != NEW_SHA or list(patches)[-1:] != [NEW_NAME] or OLD_NAME in patches:
        return None
    pre = {k: v for k, v in patches.items() if k != NEW_NAME}
    if list(pre.items()) != list(DATE_PRE_PATCHES.items()):
        return None
    old = {**pre, OLD_NAME: OLD_SHA}
    # Earlier SDK-owned caches were upgraded in place (before this helper)
    # while retaining the original first-three-patch content-keyed pathname.
    # Reuse that reviewed historical path only if its whole current tree
    # independently proves the exact six-patch predecessor or the new state.
    legacy_key=patch_key(pin, dict(list(DATE_PRE_PATCHES.items())[:3]))
    if legacy_key!="0da0494babad025b":
        raise RuntimeError("Unexpected reviewed historical Rune cache key")
    return Transition(root, pin, pre, old, dict(patches), DATE_STATES, OLD_NAME, NEW_NAME,(legacy_key,))


def main():
    # Windows orchestrates marker replacement itself with its original exact
    # PowerShell fingerprint. This CLI classifies/proves states read-only.
    import build_bridge_release as release
    q = argparse.ArgumentParser(description=__doc__)
    m = q.add_mutually_exclusive_group(required=True)
    m.add_argument("--classify", type=Path, metavar="UPSTREAM")
    m.add_argument("--validate-upstream", type=Path, metavar="UPSTREAM")
    m.add_argument("--upgrade-owned-cache", type=Path, metavar="CACHE")
    q.add_argument("--proof-root", type=Path, required=True)
    a = q.parse_args()
    transition = configured_transition(release.ROOT, release.PIN, release.PATCHES)
    if transition is None:
        raise RuntimeError("No reviewed DateField transition for this patchset")
    if a.validate_upstream is not None:
        validate_git_checkout(a.validate_upstream,owned=True)
        result={'validated':True}
    elif a.classify is not None:
        result = transition.classify(a.classify, a.proof_root)
    else:
        # Local explicit migration is limited to the exact known SDK-owned
        # predecessor path, protected by the same exclusive build stage lock.
        import build_fpc_native as native
        if a.upgrade_owned_cache.is_symlink():
            raise RuntimeError('Refusing a symlink SDK-owned cache')
        cache = ordinary_path(a.upgrade_owned_cache)
        candidate=transition.previous_owned_path(cache)
        if candidate is None:
            raise RuntimeError('No reviewed SDK-owned predecessor cache exists')
        with native.source_stage(cache) as work:
            result = transition.migrate(candidate, work, owned_cache=cache)
    print(json.dumps(result, sort_keys=True))


if __name__ == "__main__":
    main()
