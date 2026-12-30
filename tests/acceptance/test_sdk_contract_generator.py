#!/usr/bin/env python3
"""Contract-driven source/packaged SDK drift tests; no Cargo, compiler or DLL needed."""
from __future__ import annotations

import copy
import hashlib
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("sdk_contract_gen", ROOT / "tools/generate_sdk_contract.py")
gen = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gen)


class ContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.current = gen.parse_manifest(gen.MANIFEST.read_bytes())

    def test_digest_ignores_json_layout_not_array_order_or_semantics(self):
        left = gen.parse_manifest('{"я": [1, 2], "a": {"b": 0,"a": true}}\r\n'.encode("utf-8"))
        right = gen.parse_manifest(' { "a":{"a":true,"b":0}, "\\u044f":[1,2]}'.encode("ascii"))
        canonical = '{"a":{"a":true,"b":0},"я":[1,2]}'.encode("utf-8")
        self.assertEqual(gen.digest(left), hashlib.sha256(canonical).digest())
        self.assertEqual(gen.digest(left), gen.digest(right))
        right["я"].reverse()
        self.assertNotEqual(gen.digest(left), gen.digest(right))

        edit = copy.deepcopy(self.current)
        edit["wire"]["editing"]["caret_unit"] = "UTF-8 byte offset"
        self.assertEqual(self.current["exports"], edit["exports"])
        self.assertNotEqual(gen.digest(self.current), gen.digest(edit))
        self.assertEqual(gen.files(self.current)["include/rune_bridge_exports.inc"],
                         gen.files(edit)["include/rune_bridge_exports.inc"])

    def test_finite_civil_schema_and_exact_raw_boundary(self):
        gen.validate_finite_civil(self.current)
        known = {
            "abi": "07627E9963FCBA477A8FFFEDEB621C58F88CA760B14B148EE4F38C1730FC60BD",
            "callbacks": "BFF0A70A7FB68E5871275478C399E8C4885CFBBCC0EE42C320041485C094DD4A",
            "structs": "5BB8E4687C3CD9C0CAE33B71CD3E548B1314F13EFA1D857C07EEBDE6E43F6AB4",
            "status": "9CC09145A10DDF80A9F75A3E010E7302C80F7E1B3B062B25B8AB1D2FE1DBDF95",
            "exports": "F997C5B64E5BB0FA1692552EA3A239B1A97D98CA34029DB2C5DC2818310AE1AD",
        }
        self.assertEqual(len(self.current["exports"]), 69)
        for k, expected in known.items():
            self.assertEqual(gen.digest(self.current[k]).hex().upper(), expected)
        self.assertNotEqual(gen.digest(self.current).hex(), "408d81a1ad327eafd3d0bd20fb387621d011fb5c2c67ab8cc460985a118f12ea")
        def defs(j):
            return j["wire"]["data_navigation"]["owner_header"]["schema"]["$defs"]
        for mutate in (
            lambda d: d["paged_grouping"]["enum"].pop(),
            lambda d: d["paged_values"]["properties"].pop("finite_universe"),
            lambda d: d["paged_values"]["required"].append("finite_universe"),
            lambda d: d["paged_values"]["properties"]["finite_universe"].update(maxItems=257),
            lambda d: d["paged_values"]["allOf"].pop(),
            lambda d: d["paged_finite_leaf"]["oneOf"].append({"type": "string"}),
            lambda d: d["paged_intent"]["enum"].pop(),
            lambda d: d["facet_intent"]["enum"].append("all_current"),
            lambda d: d["paged_witness"]["allOf"].pop(),
            lambda d: d["receipt"]["allOf"].pop(),
            lambda d: d["receipt"]["allOf"].pop(-2),
            lambda d: d["receipt"]["allOf"][7]["then"]["properties"]["paged_facet_witness"]["properties"]["intent"].update(enum=["selection"]),
        ):
            bad = copy.deepcopy(self.current)
            mutate(defs(bad))
            with self.assertRaises((ValueError, KeyError)):
                gen.validate_finite_civil(bad)

    def test_all_pascal_function_types_and_status_codes_match_manifest(self):
        import sdk_pascal_contract as pas
        src = pas.sources(ROOT)
        pas.check(src, self.current)
        # Negative proof on private copies. Preserve the symbol name/table so
        # only the current-width or calling-convention check can fail.
        for file, before, after in (
            ("RuneBridge.Imports.inc", "TSetValue = function(AHost: PRuneHost; AName: PAnsiChar; AValue: Single)", "TSetValue = function(AHost: PRuneHost; AName: PAnsiChar; AValue: Double)"),
            ("RuneBridge.Imports.inc", "TPatchButtonFacesV1 = function(AHost: PRuneHost; AData: PByte; ALength: NativeUInt)", "TPatchButtonFacesV1 = function(AHost: PRuneHost; AData: PByte; ALength: Cardinal)"),
            ("RuneBridge.Imports.inc", "THostDestroy = function(AHost: PRuneHost): Integer; cdecl;", "THostDestroy = function(AHost: PRuneHost): Integer; stdcall;"),
            ("RuneBridge.pas", "RUNE_BAD_UTF8 = -2;", "RUNE_BAD_UTF8 = -3;"),
            ("RuneBridge.pas", "Position, Target: Single;", "Target, Position: Single;"),
            ("RuneBridge.pas", "    Display: NativeUInt;", "    Window: NativeUInt;"),
            ("RuneBridge.pas", "    TextLen: Cardinal;", "    TextLen: NativeUInt;"),
            ("RuneBridge.pas", "PRuneEmbedSessionId = ^UInt64;", "PRuneEmbedSessionId = ^Cardinal;"),
        ):
            with self.subTest(file=file,before=before):
                changed = dict(src)
                self.assertIn(before, changed[file])
                changed[file] = changed[file].replace(before,after)
                with self.assertRaises((ValueError, KeyError)):
                    pas.check(changed, self.current)

    def test_pascal_import_array_index_ignores_only_trivia(self):
        import re
        import sdk_pascal_contract as pas
        src = pas.sources(ROOT)
        pattern = r"array\s*\[\s*TBridgeSymbol\s*\]\s+of"
        for spelling in ("array[TBridgeSymbol] of", "array [TBridgeSymbol] of",
                         "ARRAY [\n tBrIdGeSyMbOl \n ] OF"):
            with self.subTest(spelling=spelling):
                changed = dict(src)
                changed["RuneBridge.Imports.inc"], count = re.subn(
                    pattern, spelling, changed["RuneBridge.Imports.inc"], flags=re.I)
                self.assertGreaterEqual(count, 1)
                pas.check(changed, self.current)
        changed = dict(src)
        changed["RuneBridge.Imports.inc"] = re.sub(
            r"(BridgeExport\s*:\s*array\s*\[\s*)TBridgeSymbol",
            r"\g<1>OtherSymbol", changed["RuneBridge.Imports.inc"], flags=re.I)
        with self.assertRaisesRegex(ValueError, "missing Pascal import table"):
            pas.check(changed, self.current)

    def test_invalid_fingerprint_inputs_are_not_normalized_away(self):
        for raw in [b'{"x":[{"a":1,"a":2}]}',b'{"x":1.0}',b'{"x":1e4}',
                    b'{"x":NaN}',b'{"x":Infinity}',b"\xef\xbb\xbf{}",b'{"x":"\xff"}']:
            with self.subTest(raw=raw), self.assertRaises((ValueError, UnicodeDecodeError)):
                gen.parse_manifest(raw)

    def test_current_abi_and_real_serde_shapes(self):
        gen.validate(self.current)
        gen.source_check(self.current, ROOT)
        gen.source_wire_check(self.current, ROOT)
        rows = self.current["exports"]
        self.assertEqual(65, sum(r["group"] == "app" for r in rows))
        self.assertEqual(69, len(rows))
        owner_header = next(r for r in rows if r["name"] == "rune_bridge_owner_table_header_v1")
        self.assertEqual(("app", "code", ["host", "bytes", "u32", "bytes_out", "u32", "u32_out"]),
                         (owner_header["group"], owner_header["result"], [t for _, t in owner_header["args"]]))
        source = next(r for r in rows if r["name"] == "rune_bridge_ribbon_claim_event_v1")
        self.assertEqual(["host", "ribbon_source_claim"], [t for _, t in source["args"]])
        source_layout = self.current["structs"]["RuneRibbonSourceClaimV1"]
        self.assertEqual((96, 8), (source_layout["size"], source_layout["alignment"]))
        self.assertEqual([0,4,8,12,16,24,32,40,48,56,64,72,80,84,88,92], [off for _,_,off in source_layout["fields"]])
        self.assertEqual({"reserve":1,"posted":2,"consume":3,"cancel":4,"finish":5,"applied_mask":6,"revoke_applied_mask":7}, self.current["wire"]["ribbon"]["source_claim"]["operations"])
        self.assertEqual({"date":1,"search_submit":2,"multi_select_close":3,"multi_select_toggle":4,"editor_draft":5}, self.current["wire"]["ribbon"]["source_claim"]["kinds"])
        for name,types in {
            "rune_bridge_owner_window_v1":["host","bytes","u32","bytes_out","u32","u32_out"],
            "rune_bridge_owner_editor_v1":["host","bytes","u32","bytes_out","u32","u32_out"],
            "rune_bridge_owner_tree_get_v1":["host","utf8","utf8_out","u32","u32_out"],
            "rune_bridge_owner_tree_patch_v1":["host","utf8","utf8","utf8_out","u32","u32_out"],
        }.items():
            row = next(r for r in rows if r["name"] == name)
            self.assertEqual(("app","code",types),(row["group"],row["result"],[t for _,t in row["args"]]))
        self.assertIn("dateField", self.current["wire"]["ribbon"]["controls"])
        self.assertIn("root_switch_source", self.current["wire"]["ribbon"]["managed_menu"])
        self.assertEqual(7, self.current["wire"]["data_navigation"]["owner_cell"]["claim_action"]["press_region"])
        observed = next(r for r in rows if r["name"] == "rune_bridge_embed_popup_dismiss_v2")
        self.assertEqual(["u64","u32","u64","u64","u64","u32","u32_out"],[t for _,t in observed["args"]])
        menu=self.current["wire"]["ribbon"]["managed_menu"]
        self.assertEqual(65536,menu["max_offer_bytes_including_nul"])
        self.assertEqual({"invalidated":0,"outside_observed":1,"owner_deactivated":2},menu["dismiss_popup_observed_v2"]["cause"])
        self.assertEqual(27,len(menu["offer_fields"]))
        self.assertEqual({"rune_bridge_table_cell_get_v1", "rune_bridge_table_cell_patch_v1",
                          "rune_bridge_table_cell_claim_v1", "rune_bridge_table_cell_reply_v1"},
                         {r["name"] for r in rows if r["name"].startswith("rune_bridge_table_cell_")})
        face = next(r for r in rows if r["name"] == "rune_bridge_patch_button_faces_v1")
        self.assertEqual(["host","bytes","size"], [t for _,t in face["args"]])
        self.assertEqual(2097152, self.current["wire"]["owner_mutations"]["patch_button_faces_v1"]["max_utf8_bytes"])
        cell = self.current["wire"]["data_navigation"]["owner_cell"]
        self.assertEqual(6, cell["claim_action"]["press_icon"])
        self.assertIn("abandon", cell)
        self.assertEqual(1048576, cell["presentation"]["row_height"]["prefix_max_dip"])
        self.assertEqual(4, self.current["wire"]["embedded_surface"]["surface_kind"]["win32_owner_cell_strict"])
        self.assertEqual(2, self.current["wire"]["embedded_surface"]["input_v2"]["flags"]["native_double_down"])
        self.assertEqual({"rune_bridge_stress_protocol_version", "rune_bridge_run_stress",
                          "rune_bridge_run_stress_with_trace", "rune_bridge_animation_bench_stats_v1"},
                         {r["name"] for r in rows if r["group"] == "diagnostic"})
        self.assertEqual(21, len(self.current["wire"]["control"]["kinds"]))

    def test_missing_native_symbol_and_changed_signature_fail(self):
        missing = copy.deepcopy(self.current)
        missing["exports"] = [r for r in missing["exports"] if r["name"] != "rune_bridge_patch_layout_v1"]
        with self.assertRaisesRegex(ValueError, "rune_bridge_patch_layout_v1"):
            gen.source_check(missing, ROOT)

        changed = copy.deepcopy(self.current)
        row = next(r for r in changed["exports"] if r["name"] == "rune_bridge_get_theme_v1")
        row["args"][-1][1] = "u64_out"
        with self.assertRaisesRegex(ValueError, "rune_bridge_get_theme_v1"):
            gen.source_check(changed, ROOT)

    def test_wire_shape_drift_fails_despite_identical_c_abi(self):
        bad = copy.deepcopy(self.current)
        chart = bad["wire"]["control"]["kinds"]
        chart["chart"] = chart["chart"].replace("horizontal:bool", "vertical:bool")
        gen.source_check(bad, ROOT)
        with self.assertRaisesRegex(ValueError, "chart"):
            gen.source_wire_check(bad, ROOT)
        bad = copy.deepcopy(self.current)
        bad["wire"]["control"]["records"]["edge"].remove("from_port")
        with self.assertRaisesRegex(ValueError, "GraphEdge"):
            gen.source_wire_check(bad, ROOT)

    def test_cell_and_face_wire_drift_fails_despite_same_abi_signatures(self):
        for section, field in (("face","caption_visible"), ("cell","icon_action"), ("code","press_icon")):
            with self.subTest(section=section):
                bad = copy.deepcopy(self.current)
                if section == "face":
                    bad["wire"]["tree"]["button_face"]["fields"].remove(field)
                elif section == "cell":
                    bad["wire"]["data_navigation"]["owner_cell"]["presentation"]["cell"]["optional"].remove(field)
                else:
                    bad["wire"]["data_navigation"]["owner_cell"]["claim_action"][field] = 7
                gen.source_check(bad, ROOT)
                with self.assertRaisesRegex(ValueError, "FaceInput|CellInput|claim action code"):
                    gen.source_wire_check(bad, ROOT)

    def test_owner_data_wire_drift_fails_despite_same_export_signatures(self):
        for section in ("window_receipt", "window_profile", "window_readback", "editor_field", "tree_loading", "source_claim_kind"):
            with self.subTest(section=section):
                bad = copy.deepcopy(self.current)
                w = bad["wire"]
                if section == "window_receipt":
                    w["data_navigation"]["owner_window"]["receipt"].remove("input_epoch")
                elif section == "window_profile":
                    w["data_navigation"]["owner_window"]["profiles"]["measured"].remove("runs")
                elif section == "window_readback":
                    w["data_navigation"]["owner_window"]["readback"]["order"].remove("extents")
                elif section == "editor_field":
                    w["editing"]["owner_editor"]["field"].remove("selection")
                elif section == "tree_loading":
                    w["data_navigation"]["owner_tree"]["children"]["loading"].remove("continuation")
                else:
                    w["ribbon"]["source_claim"]["kinds"]["editor_draft"] = 6
                gen.source_check(bad, ROOT)
                with self.assertRaisesRegex(ValueError, "wire shape drift|source claim kind"):
                    gen.source_wire_check(bad, ROOT)

    def test_export_and_argument_identity_are_unambiguous(self):
        for change in ("duplicate", "parameter", "group", "bootstrap"):
            bad = copy.deepcopy(self.current)
            row = bad["exports"][0]
            if change == "duplicate":
                bad["exports"].append(dict(row))
            elif change == "parameter":
                row["args"].append(row["args"][0])
            elif change == "group":
                row["group"] = "optional_compatibility"
            else:
                bad["exports"] = [r for r in bad["exports"] if r["name"] != "rune_bridge_sdk_contract_v1"]
            with self.subTest(change=change), self.assertRaises(ValueError):
                gen.validate(bad)

    def test_public_check_needs_no_source_and_never_repairs_files(self):
        tmp = ROOT / "target/sdk-contract-tests"
        tmp.mkdir(exist_ok=True, parents=True)
        with tempfile.TemporaryDirectory(dir=tmp) as folder:
            root = Path(folder)
            gen.materialize(root, self.current, check=False)
            (root / "src/sdk_contract_generated.rs").unlink()
            self.assertEqual([], gen.materialize(root, self.current, check=True, public_only=True))
            with self.assertRaisesRegex(ValueError, "sdk_contract_generated.rs"):
                gen.materialize(root, self.current, check=True)
            broken = root / "delphi/RuneSdkContract.inc"
            broken.write_bytes(b"stale")
            with self.assertRaisesRegex(ValueError, "RuneSdkContract.inc"):
                gen.materialize(root, self.current, check=True, public_only=True)
            self.assertEqual(b"stale", broken.read_bytes())


if __name__ == "__main__":
    unittest.main()
