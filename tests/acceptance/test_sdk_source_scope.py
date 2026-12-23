"""Independent regressions for the source allowlist, Pascal grammar and idempotent application."""
from pathlib import Path
import tempfile
import unittest
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "ci"))
import sdk_source_scope as scope

UNIT = "delphi/RuneErrors.pas"
PREFIX = scope.AUTHOR + "\n" + scope.TAG + "\n"


class SourceScopeTests(unittest.TestCase):
    def test_counts_are_derived_from_exact_explicit_paths(self):
        for p in ("build.rs", "crates/rune-frame-meter/src/lib.rs", "examples/rust/rusigns-native/src/catalog.rs",
                  "examples/pascal/shared/RuneSignCatalog.pas", "src/sdk_contract_generated.rs",
                  "delphi/RuneSdkContract.inc"):
            self.assertTrue(scope.is_owned_source(p), p)
        for p in ("include/rune_bridge_exports.inc", "delphi/RuneMfcUpperSpecial.inc",
                  "tests/ru-signs-font/RuSignsFont-Regular.ttf", "include/rune_bridge.h",
                  "examples/pascal/RuneRibbonGallery/samples/ribbon-sample-mfc-bim.xml",
                  "src/unreviewed.rs", "tests/fixtures/imported.pas"):
            self.assertFalse(scope.is_owned_source(p), p)
        self.assertEqual(scope.source_kind("delphi/RuneMfcUpperSpecial.inc"), "external-unicode")

    def test_hook_only_after_real_unit_interface(self):
        text = ("// interface\n(* unit Trash; interface *)\nUnIt A.B;\n"
                "{$IFDEF FPC}{$mode Delphi}{$ENDIF}\niNtErFaCe\n" + scope.HOOK +
                "\ntype IFoo = interface; implementation\n"
                "const marker = '{$I user_defines.inc}';\nend.\n")
        i = text.index(scope.INNER)
        self.assertEqual(scope.canonical_optional_include_span(UNIT, text), (i, i + len(scope.INNER)))
        self.assertEqual(scope.canonical_optional_include_span(UNIT, text.replace("\n", "\r\n"))[0],
                         text.replace("\n", "\r\n").index(scope.INNER))
        for p in ("include/rune_bridge_exports.inc", "delphi/RuneSdkContract.inc", "untrusted.pas",
                  "examples/pascal/RuneSdkExample.dpr"):
            self.assertIsNone(scope.canonical_optional_include_span(p, text), p)
        for revised in (text.replace("iNtErFaCe", "type IFoo = interface"),
                        text.replace("UnIt A.B;", "program Demo;"),
                        text.replace("iNtErFaCe", "{$IFDEF MAYBE}\niNtErFaCe"),
                        text.replace("iNtErFaCe\n", "iNtErFaCe\n\n"),
                        text.replace(scope.HOOK, scope.HOOK + "\n" + scope.HOOK),
                        text.replace(scope.HOOK, " " + scope.HOOK),
                        text.replace(scope.HOOK, scope.HOOK + "\n(*$include './USER_DEFINES.INC'*)"),
                        text.replace(scope.HOOK, scope.INNER),
                        text.replace(scope.HOOK, "{$IFNDEF USER_DEFINES_INC}" + scope.INNER + "{$ENDIF}")):
            self.assertIsNone(scope.canonical_optional_include_span(UNIT, revised), revised)

    def test_apply_preserves_encoding_newlines_and_semantics(self):
        original = b"\xef\xbb\xbfunit RuneErrors;\r\n{$B-}\r\ninterface\r\nuses SysUtils;\nimplementation\r\nend."
        first = scope._check_labeled_source(UNIT, original, apply=True)
        expected = (scope.AUTHOR + "\r\n" + scope.TAG + "\r\nunit RuneErrors;\r\n{$B-}\r\ninterface\r\n"
                    + scope.HOOK + "\r\nuses SysUtils;\nimplementation\r\nend.")
        self.assertEqual(first, scope.BOM + expected.encode())
        self.assertEqual(scope._check_labeled_source(UNIT, first, apply=True), first)
        self.assertEqual(scope._check_labeled_source(UNIT, first), first)
        with self.assertRaises(ValueError):
            scope._check_labeled_source(UNIT, first.replace(scope.INNER.encode(), b"{$i 'user_defines.inc'}"))
        with self.assertRaises(ValueError):
            scope._check_labeled_source(UNIT, original.replace(b"interface", b"(* interface *)"))
        with self.assertRaises(ValueError):
            scope._check_labeled_source(UNIT, original.replace(b"unit", b"// Copyright Other\nunit"), True)

    def test_no_hook_in_program_or_fragment(self):
        for p in ("examples/pascal/RuneSdkExample.dpr", "delphi/RuneSdkContract.inc"):
            data = (PREFIX + scope.HOOK + "\n").encode()
            with self.assertRaises(ValueError):
                scope._check_labeled_source(p, data)
        # Generated files must be fixed in their generator, never synthesized by --apply.
        with self.assertRaises(ValueError):
            scope._check_labeled_source("src/sdk_contract_generated.rs", b"const X: u8 = 0;\n", True)

    def test_real_unit_cannot_bypass_hook_by_reclassification(self):
        disguised = (PREFIX + "unit ReallyAUnit;\ninterface\nimplementation\nend.\n").encode()
        with self.assertRaisesRegex(ValueError, "source is not a Pascal program"):
            scope._check_labeled_source("examples/pascal/RuneSdkExample.dpr", disguised)
        with self.assertRaisesRegex(ValueError, "declares a Pascal module"):
            scope._check_labeled_source("delphi/RuneSdkContract.inc", disguised)

    def test_actual_header_not_quoted_markdown_or_prose(self):
        for name in ("script.py", "docs/manual.md", "data.mfcribbon-ms", "font.ttf", "core.patch", "include/api.h"):
            self.assertTrue(scope._foreign_header(name, (PREFIX + "body").encode()), name)
        self.assertTrue(scope._foreign_header("manifest.xml",
                        ("<!-- SPDX-License-Identifier: " + scope.LICENSE_ID + " -->").encode()))
        self.assertFalse(scope._foreign_header("docs/manual.md",
                         ("\x60\x60\x60pascal\n" + PREFIX + "\x60\x60\x60\nSee NOTICE").encode()))
        self.assertFalse(scope._foreign_header("NOTICE", (scope.AUTHOR[3:] + "\n").encode()))
        self.assertFalse(scope._foreign_header("script.py", ('ID = "' + scope.LICENSE_ID + '"').encode()))

    def test_unclassified_file_and_tracked_private_include_abort_whole_apply(self):
        # A narrowly scoped miniature checkout tests rollback-by-preflight, without editing the real tree.
        from unittest.mock import patch
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for path, data in {"a.rs":b"const A: i32 = 1;\n", "new.pas":b"unit New; interface\n",
                               "user_defines.inc":b"// local"}.items():
                (root / path).write_bytes(data)
            with patch.object(scope, "SCOPE", {"a.rs":"rust"}), patch.object(scope, "MANIFESTS", set()):
                issues, _ = scope.check(root, {"a.rs", "new.pas", "user_defines.inc"}, apply=True)
                self.assertIn("new.pas", "\n".join(issues))
                self.assertIn("private include", "\n".join(issues))
                self.assertEqual((root / "a.rs").read_bytes(), b"const A: i32 = 1;\n")


if __name__ == "__main__":
    unittest.main()
