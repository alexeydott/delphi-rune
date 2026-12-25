#!/usr/bin/env python3
"""Offline, exact previous DateField cache upgrade and rollback proof."""
from dataclasses import replace
import hashlib
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "ci"))
import rune_date_patch_cache as cache
import build_fpc_native as native


class DatePatchMigration(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        self.repo = self.root / "mirror"
        self.repo.mkdir()
        self.work = self.root / "proof"
        self.work.mkdir()
        self.cache = self.root / "cache"
        self.cache.mkdir()
        self.patch_dir = self.root / "benchmarks/rune-compare"
        self.patch_dir.mkdir(parents=True)
        self.git(self.repo, "init", "--quiet")
        self.git(self.repo, "config", "core.autocrlf", "false")
        (self.repo / "field.rs").write_bytes(b"before\n")
        (self.repo / "wiring.rs").write_bytes(b"initial\n")
        (self.repo / "other.rs").write_bytes(b"unchanged\n")
        (self.repo / ".gitignore").write_bytes(b"*.local\n")
        (self.repo/"other").mkdir()
        (self.repo/"other/ordinary.rs").write_bytes(b"unchanged\n")
        self.git(self.repo, "add", ".")
        self.git(self.repo, "-c", "user.name=Date migration test", "-c", "user.email=test@example.invalid", "commit", "-qm", "pinned fixture")
        self.pin = self.git(self.repo, "rev-parse", "HEAD").decode("ascii").strip()
        pre = self.state(self.repo)
        (self.repo / "field.rs").write_bytes(b"optional\n")
        old = self.state(self.repo)
        oldfile = self.patch_dir / "v1.patch"
        oldfile.write_bytes(self.git(self.repo, "diff", "--binary", "HEAD"))
        self.git(self.repo, "restore", "--", "field.rs")
        (self.repo / "field.rs").write_bytes(b"cumulative\n")
        (self.repo / "wiring.rs").write_bytes(b"guarded\n")
        new = self.state(self.repo)
        newfile = self.patch_dir / "v2.patch"
        newfile.write_bytes(self.git(self.repo, "diff", "--binary", "HEAD"))
        self.git(self.repo, "restore", "--", "field.rs", "wiring.rs")
        self.transition = cache.Transition(self.root, self.pin, {},
            {"v1.patch": cache.digest(oldfile)}, {"v2.patch": cache.digest(newfile)},
            {"pre": pre, "old": old, "new": new}, "v1.patch", "v2.patch")
        self.previous = self.cache / ("rune-source-" + self.transition.previous_key())
        self.clone(self.previous, "old")

    @staticmethod
    def git(path, *args):
        return subprocess.check_output(["git", "-c", "core.autocrlf=false", "-C", str(path), *map(str, args)],
                                       stderr=subprocess.PIPE)

    @staticmethod
    def state(path):
        return {name: hashlib.sha256((path / name).read_bytes()).hexdigest() for name in ("field.rs", "wiring.rs")}

    def clone(self, path, state):
        subprocess.run(["git", "-c", "core.autocrlf=false", "clone", "--local", "--quiet", "--no-hardlinks", str(self.repo), str(path)], check=True)
        self.git(path, "config", "core.autocrlf", "false")
        if state == "old":
            self.transition.apply_patch(path, self.patch_dir / "v1.patch")
        elif state == "new":
            self.transition.apply_patch(path, self.patch_dir / "v2.patch")

    def native_source(self, explicit=None):
        with patch.object(native.release, "ROOT", self.root), patch.object(native.release, "PIN", self.pin), \
             patch.object(native.release, "PATCHES", self.transition.new_patches), \
             patch.object(native.date_cache, "configured_transition", return_value=self.transition), \
             patch.dict(os.environ):
            os.environ.pop("RUNE_LINUX_PATCHED_SOURCE", None)
            if explicit is not None:
                os.environ["RUNE_LINUX_PATCHED_SOURCE"] = str(explicit)
            with patch.object(native.release, "prepare_upstream", side_effect=AssertionError("must not clone previous cache")):
                with native.source_stage(self.cache) as work:
                    return native.verified_upstream(self.cache, work, str(self.repo))

    def test_default_owned_previous_path_upgraded_and_reused_without_clone_or_mtime_churn(self):
        self.assertEqual(self.transition.classify(self.previous, self.work)["state"], "old")
        current = self.native_source()
        self.assertEqual(current, self.previous)
        self.assertEqual(self.state(current), self.transition.states["new"])
        self.assertEqual(self.state(self.repo), self.transition.states["pre"])
        stamp = (current / "field.rs").stat().st_mtime_ns
        self.assertEqual(self.native_source(), current)
        self.assertEqual((current / "field.rs").stat().st_mtime_ns, stamp)
        self.assertFalse((self.cache / ("rune-source-" + cache.patch_key(self.pin, self.transition.new_patches))).exists())

    def test_exact_old_tree_at_reviewed_historical_path_reuses_that_path(self):
        legacy="0123456789abcdef"
        path=self.cache/("rune-source-"+legacy)
        self.previous.rename(path)
        self.transition=replace(self.transition,legacy_keys=(legacy,))
        self.assertEqual(self.transition.classify(path,self.work)["state"],"old")
        self.assertEqual(self.native_source(),path)
        self.assertEqual(self.transition.classify(path,self.work)["state"],"new")
        self.assertEqual(self.native_source(),path)
        self.assertFalse(self.previous.exists())

    def test_current_key_preferred_if_both_exist_without_deleting_old(self):
        current = self.cache / ("rune-source-" + cache.patch_key(self.pin, self.transition.new_patches))
        self.clone(current, "new")
        before = self.transition.classify(self.previous, self.work)
        self.assertEqual(self.native_source(), current)
        self.assertEqual(self.transition.classify(self.previous, self.work), before)

    def test_explicit_old_tree_is_verify_only(self):
        before = self.transition.classify(self.previous, self.work)
        with self.assertRaisesRegex(RuntimeError, "working tree"):
            self.native_source(self.previous)
        self.assertEqual(self.transition.classify(self.previous, self.work), before)

    def test_mixed_touched_source_is_rejected_before_any_mutation(self):
        (self.previous / "wiring.rs").write_bytes(b"guarded\n")
        mixed = self.state(self.previous)
        with self.assertRaisesRegex(RuntimeError, "Mixed or unrecognized"):
            self.native_source()
        self.assertEqual(self.state(self.previous), mixed)

    def test_unrelated_dirty_or_even_ignored_extra_source_is_rejected_before_migration(self):
        (self.previous / "other.rs").write_bytes(b"local modification\n")
        with self.assertRaisesRegex(RuntimeError, "working tree"):
            self.native_source()
        self.assertEqual((self.previous / "other.rs").read_bytes(), b"local modification\n")
        (self.previous / "other.rs").write_bytes(b"unchanged\n")
        extra = self.previous / "extra.local"
        extra.write_bytes(b"keep")
        with self.assertRaisesRegex(RuntimeError, "extra files"):
            self.native_source()
        self.assertEqual(extra.read_bytes(), b"keep")
        self.assertEqual(self.state(self.previous), self.transition.states["old"])

    def test_injected_new_apply_failure_restores_exact_old_diff_status_bytes_and_mtime(self):
        before = self.transition.classify(self.previous, self.work)
        stamp = (self.previous / "field.rs").stat().st_mtime_ns
        # Some mounted filesystems (e.g. drvfs) cannot roundtrip nanosecond
        # utime. Independently measure its representable value, while the
        # exact original raw source/tree/diff/status oracle remains unchanged.
        timestamp_probe=self.work/"timestamp-resolution"
        timestamp_probe.write_bytes(b"probe")
        os.utime(timestamp_probe,ns=(stamp,stamp))
        representable=timestamp_probe.stat().st_mtime_ns
        actual = cache.Transition.apply_patch
        def fail(self_, source, patchfile, reverse=False):
            if patchfile.name == "v2.patch" and not reverse:
                raise OSError("injected new patch failure")
            return actual(self_, source, patchfile, reverse=reverse)
        with patch.object(cache.Transition, "apply_patch", autospec=True, side_effect=fail):
            with self.assertRaisesRegex(OSError, "injected new patch failure"):
                self.transition.migrate(self.previous, self.work, owned_cache=self.cache)
        self.assertEqual(self.transition.classify(self.previous, self.work), before)
        self.assertEqual((self.previous / "field.rs").stat().st_mtime_ns, representable)

    def test_injected_new_postproof_failure_reverses_new_and_restores_old(self):
        before = self.transition.classify(self.previous, self.work)
        actual = cache.Transition.classify
        failed = False
        def fail_once(self_, source, work):
            nonlocal failed
            result = actual(self_, source, work)
            if result["state"] == "new" and not failed:
                failed = True
                raise RuntimeError("injected postproof failure")
            return result
        with patch.object(cache.Transition, "classify", autospec=True, side_effect=fail_once):
            with self.assertRaisesRegex(RuntimeError, "injected postproof failure"):
                self.transition.migrate(self.previous, self.work, owned_cache=self.cache)
        self.assertTrue(failed)
        self.assertEqual(self.transition.classify(self.previous, self.work), before)

    def test_staged_then_restored_working_content_is_not_a_clean_source(self):
        initial=(self.previous/"field.rs").read_bytes()
        (self.previous/"field.rs").write_bytes(b"staged unrelated\n")
        self.git(self.previous,"add","field.rs")
        (self.previous/"field.rs").write_bytes(initial)
        with self.assertRaisesRegex(RuntimeError,"staged changes"):
            self.native_source()
        self.assertEqual((self.previous/"field.rs").read_bytes(),initial)

    def test_explicit_current_raw_crlf_drift_is_rejected_without_mutation(self):
        current=self.cache/("rune-source-"+cache.patch_key(self.pin,self.transition.new_patches))
        self.clone(current,"new")
        (current/"field.rs").write_bytes(b"cumulative\r\n")
        before=(current/"field.rs").read_bytes()
        with self.assertRaisesRegex(RuntimeError,"Mixed or unrecognized"):
            self.native_source(current)
        self.assertEqual((current/"field.rs").read_bytes(),before)

    def test_replacement_ref_and_unsafe_local_config_prevent_any_migration(self):
        before=self.state(self.previous)
        # Even a self-replacement ref is forbidden: canonical proof must not
        # consult replace refs while reporting the original pinned HEAD.
        self.git(self.previous,"update-ref","refs/replace/"+self.pin,self.pin)
        with self.assertRaisesRegex(RuntimeError,"replace refs"):
            self.native_source()
        self.git(self.previous,"update-ref","-d","refs/replace/"+self.pin)
        for key,value in [("filter.fake.clean","external-invalid"),("core.fsmonitor","external-invalid"),("include.path","missing")]:
            self.git(self.previous,"config","--local",key,value)
            with self.assertRaisesRegex(RuntimeError,"Unsafe local Git config"):
                self.native_source()
            self.git(self.previous,"config","--local","--unset-all",key)
        self.assertEqual(self.state(self.previous),before)

    def test_migration_refuses_outside_owned_path_and_symlink_or_junction(self):
        outside=self.root/"outside"
        self.clone(outside,"old")
        with self.assertRaisesRegex(RuntimeError,"outside"):
            self.transition.migrate(outside,self.work,owned_cache=self.cache)
        link=self.cache/("rune-source-"+self.transition.previous_key()+"-link")
        if os.name=="nt":
            subprocess.run(["cmd","/d","/c","mklink","/J",str(link),str(outside)],check=True,stdout=subprocess.PIPE)
        else:
            link.symlink_to(outside,target_is_directory=True)
        with self.assertRaisesRegex(RuntimeError,"linked/reparse"):
            cache.ordinary_path(link)
        # Safe fixture cleanup: remove only the link itself, not its target.
        if os.name=="nt":os.rmdir(link)
        else:link.unlink()
        self.assertEqual(self.transition.classify(outside,self.work)["state"],"old")

    def test_fresh_source_ignores_inherited_git_redirect_and_template(self):
        # All paths are this fixture's own files; a failed guard can damage
        # only the disposable foreign worktree/index, never the real cache.
        foreign=self.root/"foreign";foreign.mkdir()
        sentinel=foreign/"field.rs";sentinel.write_bytes(b"foreign bytes\n")
        alternate_index=self.root/"foreign-index";alternate_index.write_bytes(b"do not overwrite\n")
        template=self.root/"template";template.mkdir();(template/"hooks").mkdir()
        hook=template/"hooks/post-checkout"
        hook.write_text("#!/bin/sh\nexit 37\n",encoding="utf-8")
        hook.chmod(0o755)
        index=self.repo/".git/index";original_index=index.read_bytes()
        before=self.state(self.repo)
        fresh=self.cache/"fresh-owned"
        env={"GIT_DIR":str(self.repo/".git"),"GIT_WORK_TREE":str(foreign),
             "GIT_INDEX_FILE":str(alternate_index),"GIT_TEMPLATE_DIR":str(template),
             "GIT_REPLACE_REF_BASE":"refs/invalid/","GIT_CONFIG_COUNT":"1",
             "GIT_CONFIG_KEY_0":"core.hooksPath","GIT_CONFIG_VALUE_0":str(template/"hooks")}
        with patch.dict(os.environ,env), patch.object(native.release,"ROOT",self.root), \
             patch.object(native.release,"PIN",self.pin),patch.object(native.release,"PATCHES",self.transition.new_patches):
            native.release.prepare_upstream(fresh,str(self.repo))
        self.assertEqual(self.transition.classify(fresh,self.work)["state"],"new")
        self.assertEqual(self.state(self.repo),before)
        self.assertEqual(index.read_bytes(),original_index)
        self.assertEqual(sentinel.read_bytes(),b"foreign bytes\n")
        self.assertEqual(alternate_index.read_bytes(),b"do not overwrite\n")
        self.assertFalse((fresh/".git/hooks/post-checkout").exists())

    def test_missing_unexpected_intent_to_add_index_entry_rejected(self):
        stray=self.previous/"stray-intent.rs"
        stray.write_bytes(b"unexpected intent\n")
        self.git(self.previous,"add","-N","--","stray-intent.rs")
        stray.unlink()
        with self.assertRaisesRegex(RuntimeError,"unexpected real index paths"):
            self.native_source()
        self.assertFalse(stray.exists())
        self.assertIn(b"stray-intent.rs",self.git(self.previous,"ls-files","-z"))

    def test_raw_exact_diagnostic_bytes_match_full_diff_and_status(self):
        u=self.previous
        paths=("field.rs",)
        full=cache.diagnostic_fingerprints(u,None)
        self.assertEqual(cache.diagnostic_fingerprints(u,paths),full)
        # Also cover deleted, modified, added intent-to-add, literal wildcard
        # punctuation, and an untracked new directory (full-status fallback).
        (u/"other.rs").unlink()
        (u/"-[literal].rs").write_bytes(b"added\n")
        self.git(u,"add","-N","--","-[literal].rs")
        (u/"untracked").mkdir();(u/"untracked/new.rs").write_bytes(b"new\n")
        changed=("field.rs","other.rs","-[literal].rs","untracked/new.rs")
        self.assertEqual(cache.diagnostic_fingerprints(u,changed),cache.diagnostic_fingerprints(u,None))

    def test_raw_blob_fast_path_exact_binary_text_change_and_mode(self):
        work=self.root/"raw-proof";work.mkdir()
        def entry(name,actual,expected=None,mode=None):
            path=work/name;path.write_bytes(actual)
            canonical=actual if expected is None else expected
            oid=hashlib.sha1(f"blob {len(canonical)}\0".encode()+canonical).hexdigest().encode()
            info=path.lstat()
            declared=mode or (b"100755" if info.st_mode&0o100 else b"100644")
            return path,declared,oid,info
        exact=[entry("a",b"plain\n"),entry("b",b"\0\xff\r\n")]
        self.assertTrue(cache.raw_blobs_match(exact,True))
        self.assertFalse(cache.raw_blobs_match([entry("c",b"change",b"before")],False))
        self.assertFalse(cache.raw_blobs_match([entry("d",b"text\r\n",b"text\n")],False))
        self.assertFalse(cache.raw_blobs_match([entry("e",b"\0\xff\r\n",b"\0\xff\n")],False))
        leaf,mode,oid,st=exact[0]
        opposite=b"100755" if mode==b"100644" else b"100644"
        self.assertFalse(cache.raw_blob_matches((leaf,opposite,oid,st),True))
        self.assertTrue(cache.raw_blob_matches((leaf,opposite,oid,st),False))
        leaf.write_bytes(b"modified after lstat")
        with self.assertRaisesRegex(RuntimeError,"changed during"):
            cache.raw_blob_matches(exact[0],False)

    def test_raw_non_date_crlf_uses_canonical_fallback(self):
        # Date postimage remains raw exact; unchanged ordinary text may use
        # Git's canonical CRLF normalization, never the binary fast path.
        untouched=self.previous/"other/ordinary.rs"
        untouched.write_bytes(b"unchanged\r\n")
        self.assertEqual(self.transition.classify(self.previous,self.work)["state"],"old")
        untouched.write_bytes(b"different\r\n")
        with self.assertRaisesRegex(RuntimeError,"working tree"):
            self.transition.classify(self.previous,self.work)

    def test_identical_untouched_subtree_and_git_refs_junctions_rejected(self):
        # The whole expected Git index is checked, not only patched Date paths.
        for relative in ("other",".git/refs"):
            original=self.previous/relative
            outside=self.root/("outside-"+relative.replace("/","-"))
            original.rename(outside)
            if os.name=="nt":
                subprocess.run(["cmd","/d","/c","mklink","/J",str(original),str(outside)],
                               check=True,stdout=subprocess.PIPE)
            else:
                original.symlink_to(outside,target_is_directory=True)
            try:
                with self.assertRaisesRegex(RuntimeError,"linked/reparse"):
                    self.native_source()
                self.assertEqual((outside/"ordinary.rs").read_bytes(),b"unchanged\n") if relative=="other" else None
            finally:
                if os.name=="nt":os.rmdir(original)
                else:original.unlink()
                outside.rename(original)
        self.assertEqual(self.transition.classify(self.previous,self.work)["state"],"old")

    @unittest.skipIf(os.name=="nt","Windows directory junction coverage also rejects linked Git metadata ancestors")
    def test_git_config_symlink_rejected_before_git_reads(self):
        config=self.previous/".git/config"
        outside=self.root/"original-config"
        config.rename(outside)
        config.symlink_to(outside)
        try:
            with self.assertRaisesRegex(RuntimeError,"linked/reparse"):
                self.native_source()
        finally:
            config.unlink();outside.rename(config)
        self.assertEqual(self.transition.classify(self.previous,self.work)["state"],"old")

    def test_shared_reader_excludes_second_producer_and_never_removes_alien_lock(self):
        win=self.cache/"rune-patched-d2cf2fd"
        win.mkdir()
        with cache.owned_read_lease(win,[self.cache]):
            with self.assertRaisesRegex(RuntimeError,"already locked"):
                with cache.owned_read_lease(win,[self.cache]):pass
        lock=self.cache/"rune-win64-source.lock"
        self.assertFalse(lock.exists());lock.write_bytes(b"unrelated lock")
        with self.assertRaisesRegex(RuntimeError,"already locked"):
            with cache.owned_read_lease(win,[self.cache]):pass
        self.assertEqual(lock.read_bytes(),b"unrelated lock")
        with cache.owned_read_lease(self.previous,[self.cache]):
            with self.assertRaisesRegex(RuntimeError,"already exists"):
                with native.source_stage(self.cache):pass
        self.assertFalse((self.cache/"fpc-native-source").exists())

    def test_previous_key_cannot_treat_partial_pre_state_as_owned_old(self):
        self.transition.apply_patch(self.previous, self.patch_dir / "v1.patch", reverse=True)
        before = self.transition.classify(self.previous, self.work)
        with self.assertRaisesRegex(RuntimeError, "exact previous"):
            self.native_source()
        self.assertEqual(self.transition.classify(self.previous, self.work), before)
        # Fresh creation intentionally classified pre can explicitly apply the
        # cumulative patch, just as Windows Initialize does after DatePicker.
        self.assertEqual(self.transition.migrate(self.previous, self.work, owned_cache=self.cache, allow_pre=True)["state"], "new")


class CanonicalStableSuccessor(unittest.TestCase):
    def test_exact_current_successor_registration_reuses_prior_and_historical_paths(self):
        release=native.release
        t=cache.configured_transition(release.ROOT,release.PIN,release.PATCHES)
        self.assertIsNotNone(t)
        self.assertEqual(t.old_name,"rune-ribbon-datefield-intent-cumulative.patch")
        self.assertEqual(t.new_name,"rune-ribbon-datefield-stable-cumulative.patch")
        self.assertEqual(t.previous_key(),"62913f6d5fae9215")
        self.assertIn("0da0494babad025b",t.previous_keys())
        self.assertEqual(len(t.new_patches),6)
        self.assertEqual(cache.digest(t.patchfile(t.old_name,t.old_patches[t.old_name])),t.old_patches[t.old_name])
        self.assertEqual(cache.digest(t.patchfile(t.new_name,t.new_patches[t.new_name])),t.new_patches[t.new_name])
        self.assertEqual(len(t.states["pre"]),11)
        changed={f for f in t.states["old"] if t.states["old"][f]!=t.states["new"][f]}
        self.assertEqual(changed,{"crates/rune-kit-core/src/controls/date_picker/field.rs"})
        self.assertIsNone(cache.configured_transition(release.ROOT,release.PIN,t.old_patches))
        bad=dict(t.new_patches);bad[t.new_name]="0"*64
        self.assertIsNone(cache.configured_transition(release.ROOT,release.PIN,bad))


if __name__ == "__main__":
    unittest.main()
