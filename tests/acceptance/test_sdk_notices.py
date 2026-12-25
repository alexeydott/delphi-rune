"""Offline regression checks for scope, SPDX selections and per-target notice packets."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "ci"))
import sdk_notices as n


def source_bytes(name):
    # The packagers read tracked Git bytes. A pre-existing Windows worktree
    # can still contain CRLF copies of older files until it is checked out again.
    raw = (ROOT / "licenses" / name).read_bytes()
    if n.digest(raw) == n.NOTICE_DIGESTS[name]:
        return raw
    return raw.replace(b"\r\n", b"\n")


def material():
    return {p: source_bytes(p) for p in n.NOTICE_SOURCE_FILES}


def registry_fixture():
    sources = material()
    leaves = {p: (ROOT / p).read_bytes() for p in n.PROJECT_LICENSE_FILES}
    notices, named = {}, []
    for key, source in [("LICENSE-MIT", "roxmltree-MIT.txt"), ("LICENSE-APACHE", "roxmltree-APACHE-2.0.txt")]:
        b = sources[source]
        hashed = "notices/text/" + n.digest(b) + ".txt"
        copy_path = "notices/" + source
        leaves[hashed] = leaves[copy_path] = b
        notices[key] = hashed
        named.append(copy_path)
    row = {"name": "roxmltree", "version": "0.21.2", "license_expression": "MIT OR Apache-2.0",
           "source": "registry+https://github.com/rust-lang/crates.io-index#"
                     "9da7f59328b09405b181fee1018925fad50f157afb43c0c0f5c522c256dd5907",
           "platforms": ["linux-x64"], "notices": notices, "supplemental_notices": sorted(named)}
    selected, witness = n.license_choice(row, leaves)
    row.update(selected_license_expression=selected, selected_license_evidence=witness)
    idx = {"format": 2, "subject": "rune_bridge", "targets": {"linux-x64": n.NATIVE_TARGETS["linux-x64"]},
           "components": [row], "additional_notices": sorted(named)}
    leaves["notices/COMPONENTS.json"] = n.json_bytes(idx)
    return leaves


class NoticeTests(unittest.TestCase):
    def test_exact_official_project_text_and_required_notice(self):
        official = (ROOT / "LICENSE").read_bytes()
        self.assertEqual(hashlib.sha256(official).hexdigest(),
                         "c0ea4a896d2c8c394b29f9427589996db826cd501c512279ff0ed3ef48fabbe5")
        notices = [b for b in (ROOT / "NOTICE").read_bytes().splitlines() if b.startswith(b"Required Notice:")]
        self.assertEqual(notices, [b"Required Notice: Copyright (c) 2026 alexeydott (https://github.com/alexeydott)"])

    def test_locked_source_materials(self):
        s = material()
        self.assertEqual(set(s), set(n.NOTICE_DIGESTS))
        for name in s:
            with self.subTest(name=name):
                self.assertEqual(n.reviewed_source(s, name), s[name])
                with self.assertRaises(ValueError):
                    n.reviewed_source({name: s[name] + b"\n"}, name)
                with self.assertRaises(ValueError):
                    n.reviewed_source({}, name)
        self.assertIn(b"NOTICE TO USER:", s["Unicode-17.txt"])
        self.assertIn(b"authorization of the copyright holder.", s["Unicode-17.txt"])
        self.assertIn(b"./LICENSE.md", s["RuneHighlights-NOTICE.txt"])
        self.assertIn(b"Google Inc.", s["AccessKit-Chromium-BSD-3-Clause.txt"])

    def test_historical_pascal_data_is_not_the_native_tables(self):
        s = material()
        out = n.pascal_special_casing_notices(s)
        record = json.loads(out["notices/PASCAL-DATA.json"])
        self.assertEqual(record["version"], "15.0.0")
        self.assertEqual(record["license_expression"], "Unicode-DFS-2016")
        self.assertEqual(record["license_sha256"], n.digest(out[record["license_text"]]))
        self.assertNotEqual(out[record["license_text"]], s["Unicode-17.txt"])
        self.assertNotIn("notices/Unicode-17.txt", out)

    def test_one_platform_does_not_inherit_the_other_targets_required_crates(self):
        win = n.required_crates("rune_bridge", "win64")
        linux = n.required_crates("rune_bridge", "linux-x64")
        self.assertEqual(win-linux, {"rune-win32", "rune-a11y"})
        self.assertIn("rune-highlights", linux)
        self.assertIn("rune-i18n", linux)
        self.assertIn("rune-i18n", win)
        self.assertNotIn("rune-i18n", n.required_crates("rune-animation-native", "win64"))
        self.assertNotIn("roxmltree", n.required_crates("rune-animation-native", "win64"))

    def test_cldr_data_attribution_is_independent_and_exact(self):
        name, checksum = n.SOURCE_WITNESSES["rune-i18n"]
        self.assertEqual(name, "CLDR-generated-table-notices")
        self.assertEqual(checksum, "64b5b9a45c28c71c34d53b3f1bcc5e3996e5b085f3f9dd0a723a059da17e9638")
        self.assertNotEqual(n.SOURCE_WITNESSES["rune-unicode"][1], checksum)
        self.assertIn("Unicode-17.txt", n.NAMED_BY_COMPONENT["rune-i18n"])
        self.assertEqual(len(n.CLDR_HEADERS), 5)
        # Syntactically valid-looking generated headers do not replace the
        # reviewed exact source attribution, nor can a UCD notice substitute.
        wrong = (b"// @generated -- DO NOT EDIT BY HAND.\n" +
                 b"// SPDX-License-Identifier: Unicode-3.0\n" +
                 b"// wrong attribution\n" * 24 + b"//! source\n")
        with self.assertRaisesRegex(ValueError, "CLDR source attribution differs"):
            n.cldr_source_notice(lambda path: wrong)
        with self.assertRaisesRegex(ValueError, "unexpected CLDR table"):
            n.cldr_source_notice(lambda path: b"not a generated header")
        with self.assertRaisesRegex(ValueError, "unexpected CLDR table notice layout"):
            n.cldr_source_notice(lambda path: b"// @generated -- DO NOT EDIT BY HAND.\n//! source")
        # A bundle still needs the independent exact aggregate reference.
        # The package's own code MIT remains independently attributed.
        self.assertIn("rune-i18n", n.SOURCE_WITNESSES)
        self.assertEqual(len(n.CLDR_DATA_SOURCES), 3)
        self.assertEqual(n.CLDR_DATA_WITNESS[1], "2426c1020d5463fb0675e27dd6bf141a1a8e00a6b494c6fa0e0905426f6f96b9")
        pin = "d2cf2fd99fc7b7307d5809ee8af0edaabce84461"
        with self.assertRaisesRegex(ValueError, "unreviewed CLDR date data revision"):
            n.cldr_data_source_witness("0" * 40, lambda path: b"")
        with self.assertRaisesRegex(ValueError, "CLDR date data source differs"):
            n.cldr_data_source_witness(pin, lambda path: b"fake CLDR")

    def test_all_reviewed_alternatives_choose_proven_mit(self):
        m = registry_fixture()
        row = json.loads(m["notices/COMPONENTS.json"])["components"][0]
        for expr in sorted(n.MIT_OPTIONS):
            with self.subTest(expr=expr):
                chosen, proof = n.license_choice(dict(row, license_expression=expr), m)
                self.assertEqual(chosen, "MIT")
                self.assertEqual(proof, {"MIT": [row["notices"]["LICENSE-MIT"]]})
        with self.assertRaisesRegex(ValueError, "no attributable MIT"):
            n.license_choice(dict(row, notices={"LICENSE":row["notices"]["LICENSE-APACHE"]}), m)
        with self.assertRaisesRegex(ValueError, "unreviewed SPDX"):
            n.license_choice(dict(row, license_expression="MIT OR Future-License"), m)

    def test_each_and_requires_both_evidence_files(self):
        s = material()
        m = {"notices/text/rune.txt": s["Rune-MIT.txt"]}
        for (name,expr), (extra,filename) in n.AND_MATERIALS.items():
            row = dict(name=name, license_expression=expr, source="rune:fixture/crates/"+name,
                       notices={"LICENSE":"notices/text/rune.txt"})
            with self.subTest(name=name):
                with self.assertRaisesRegex(ValueError, "missing required AND"):
                    n.license_choice(row, m)
                leaves = dict(m, **{"notices/"+filename:s[filename]})
                chosen,proof = n.license_choice(row,leaves)
                self.assertEqual(chosen,expr)
                self.assertEqual(set(proof),{"MIT",extra})

    def test_root_cannot_be_substituted_by_same_name(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            name = "rune-compare-native"
            package = '[package]\nname="'+name+'"\nversion="0.1.0"\npublish=false\nlicense="'+n.PROJECT_SPDX+'"\n'
            path = root/n.NATIVE_SUBJECTS[name]/"Cargo.toml"
            path.parent.mkdir(parents=True)
            path.write_bytes(package.encode())
            row = {"name":name,"version":"0.1.0","source":None,"license":n.PROJECT_SPDX,"manifest_path":str(path)}
            info = {"origin":"bridge:"+n.NATIVE_SUBJECTS[name],"license":n.PROJECT_SPDX}
            self.assertEqual(n.project_root([row],{(name,"0.1.0"):info},name),root.resolve())
            for wrong in [dict(info,origin="bridge"), dict(info,license=None)]:
                with self.assertRaises(ValueError):
                    n.project_root([row],{(name,"0.1.0"):wrong},name)
            foreign = root/"Cargo.toml"
            foreign.write_bytes(package.encode())
            with self.assertRaises(ValueError):
                n.project_root([dict(row,manifest_path=str(foreign))],{(name,"0.1.0"):info},name)

    def test_verifier_rejects_resealed_packet_after_notice_or_selection_change(self):
        # This small offline fixture isolates one real registry package.
        # Full required target sets are checked separately and by actual archives.
        m = registry_fixture()
        with patch.object(n, "required_crates", return_value={"roxmltree"}):
            n.validate_notice_bundle(m)
            for path in [*n.PROJECT_LICENSE_FILES, "notices/roxmltree-APACHE-2.0.txt"]:
                with self.subTest(missing=path):
                    case = dict(m); del case[path]
                    with self.assertRaises(ValueError): n.validate_notice_bundle(case)
            for mutate in ["digest","license","choice","reference","target","unindexed","pascal"]:
                with self.subTest(mutation=mutate):
                    case = dict(m); idx = json.loads(case["notices/COMPONENTS.json"]); row = idx["components"][0]
                    if mutate=="digest": case[row["notices"]["LICENSE-MIT"]] += b"!"
                    elif mutate=="license": case["LICENSE"] += b"!"
                    elif mutate=="choice": row["selected_license_expression"]="Apache-2.0"
                    elif mutate=="reference": row["supplemental_notices"]=[]
                    elif mutate=="target": idx["targets"]["linux-x64"]=n.NATIVE_TARGETS["win64"]
                    elif mutate=="unindexed": case["notices/text/"+("0"*64)+".txt"]=b"unindexed"
                    else:
                        case.update(n.pascal_special_casing_notices(material()))
                        case["notices/Unicode-15-SpecialCasing.txt"]=material()["Unicode-17.txt"]
                    case["notices/COMPONENTS.json"] = n.json_bytes(idx)
                    with self.assertRaises(ValueError):
                        n.validate_notice_bundle(case, require_pascal=(mutate=="pascal"))

    def test_exact_fpc_and_optional_lazarus_runtime_scope(self):
        s = {k: (ROOT/"licenses"/k).read_bytes() for k in n.PASCAL_RUNTIME_SOURCE_FILES}
        plain = n.fpc_runtime_notices(s, compiler_version="3.2.2")
        lcl = n.fpc_runtime_notices(s, compiler_version="3.2.2", lcl_version="4.4")
        self.assertEqual(len(plain),3); self.assertEqual(len(lcl),6)
        self.assertTrue(all("Lazarus" not in p for p in plain))
        self.assertTrue(any("LGPL-2.0" in p for p in lcl))
        self.assertTrue(any("LGPL-2.1" in p for p in plain))
        for packet, expected_laz in [(plain,None),(lcl,"4.4")]:
            n.validate_fpc_runtime_notices(packet, compiler_version="3.2.2", lcl_version=expected_laz)
            for path in packet:
                broken = dict(packet); del broken[path]
                with self.subTest(path=path):
                    with self.assertRaises(ValueError):
                        n.validate_fpc_runtime_notices(broken, compiler_version="3.2.2", lcl_version=expected_laz)
        polluted = dict(plain, **{k:v for k,v in lcl.items() if "Lazarus" in k})
        with self.assertRaisesRegex(ValueError, "extraneous"):
            n.validate_fpc_runtime_notices(polluted, compiler_version="3.2.2")
        for compiler,laz in [("3.3.1",None),("3.2.2","unknown"),("3.2.2","3.0")]:
            with self.assertRaisesRegex(ValueError, "unreviewed"):
                n.fpc_runtime_notices(s, compiler_version=compiler, lcl_version=laz)

    def test_new_platform_or_mismatched_label_is_rejected(self):
        with self.assertRaisesRegex(ValueError, "unrecognized"):
            n.collect_notices({"win32": ({},{})}, ROOT, {})
        pair = {"target":n.NATIVE_TARGETS["win64"],"packages":[]}
        with self.assertRaisesRegex(ValueError, "target mismatch"):
            n.collect_notices({"linux-x64":(pair,pair)}, ROOT, {})
        with self.assertRaisesRegex(ValueError, "subject mismatch"):
            n.collect_notices({"win64":(dict(pair, subject="other"),pair)}, ROOT, {})

if __name__ == "__main__":
    unittest.main()
