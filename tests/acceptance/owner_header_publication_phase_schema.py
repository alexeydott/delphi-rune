"""Structural regressions for the integrated chooser publication/transaction split."""
import argparse
import json
from pathlib import Path
from jsonschema import Draft202012Validator

def run(manifest: Path, standalone: Path | None) -> int:
    schema = json.loads(manifest.read_text(encoding="utf-8"))["wire"]["data_navigation"]["owner_header"]["schema"]
    Draft202012Validator.check_schema(schema)
    if standalone is not None:
        assert schema == json.loads(standalone.read_text(encoding="utf-8"))
    v = Draft202012Validator(schema)
    checked = 0
    def check(value, valid: bool) -> None:
        nonlocal checked
        assert v.is_valid(value) == valid, (value, valid)
        checked += 1
    scope = {"instance": {"root": "Grid", "path": []}, "lease": 1, "owner_incarnation": 7,
             "attachment": 2, "document_generation": 3}
    old = {"version": {"generation": 4, "revision": 1}, "data_epoch": 1, "source_epoch": 7}
    body = {"version": {"generation": 4, "revision": 2}, "data_epoch": 2, "source_epoch": 7}
    header = {"source": 1, "columns": 1, "filters": 1, "order": 1, "choices": 1}
    actual = {"header": header, "body": body}
    identity = {"serial": 8, "kind": "install", "scope": scope, "prior": {"body": old, "header": None},
                "actual": actual}
    refresh = {**identity, "serial": 9, "kind": "refresh", "prior": {"body": old, "header": header}}
    for issued in (identity, refresh):
        for phase in ("pending_adoption", "adopted", "retired"):
            check({"publication": {"identity": issued, "phase": phase}}, True)
        # This was an unreachable output state, never caller authority.
        check({"publication": {"identity": issued, "phase": "cleanup_pending"}}, False)
        check({"publication": {"identity": issued, "phase": "executing"}}, False)
    check({"publication": None}, True)
    receipt = {"serial": 10, "scope": scope, "expected": actual,
               "action": {"kind": "set_column_visible", "column": "i:1", "visible": False}}
    tx = {"receipt": receipt, "phase": "cleanup_pending", "effect": "indeterminate",
          "view": "cleanup_pending", "actual": None}
    # Transaction-level cleanup is reachable and still represents debt.
    check({"transaction": tx}, True)
    check({"transaction": {**tx, "phase": "pending_adoption"}}, False)
    check({"op": "finish", "receipt": receipt, "effect": "indeterminate", "view": "cleanup_pending"}, True)
    check({"op": "retire_publication", "publication": identity}, True)
    check({"op": "retire_publication", "publication": {**identity, "phase": "cleanup_pending"}}, False)
    return checked

if __name__ == "__main__":
    root = Path(__file__).resolve().parents[2]
    parser = argparse.ArgumentParser()
    parser.add_argument("--manifest", type=Path, default=root / "sdk/rune_bridge_contract.json")
    parser.add_argument("--wire", type=Path)
    args = parser.parse_args()
    print(f"Integrated publication/transaction structural checks: {run(args.manifest, args.wire)} PASS")
