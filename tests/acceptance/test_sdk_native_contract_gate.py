"""Contract, metadata and path gates using bounded fixtures (no older library needed)."""
from __future__ import annotations

import ctypes as C
import hashlib
import json
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/"ci"))
import native_release_paths as native_paths
import verify_native_contract as gate


class NativeSdkGate(unittest.TestCase):
    def test_digest_independent_of_json_whitespace_not_ordered_arguments(self):
        obj = json.loads(gate.MANIFEST.read_bytes())
        rows, expected = gate.contract()
        with tempfile.TemporaryDirectory(dir=self.work) as tmp:
            p=Path(tmp)/"contract.json"
            p.write_text(json.dumps(obj,indent=3),"utf8")
            self.assertEqual(gate.contract(p)[1],expected)
            obj["exports"][0],obj["exports"][1]=obj["exports"][1],obj["exports"][0]
            p.write_text(json.dumps(obj),"utf8")
            self.assertNotEqual(gate.contract(p)[1],expected)
            for raw in ('{"exports":[],"exports":[]}', '{"x":0.5}'):
                p.write_text(raw,"utf8")
                with self.assertRaises(gate.ContractError):gate.contract(p)

    def test_only_exact_own_exports_match(self):
        rows,_ = gate.contract()
        wanted = [r["name"] for r in rows]
        gate.require_exact_exports(rows,wanted[::-1])
        for bad in (wanted[:-1], [*wanted,"unlisted_function"], [*wanted,wanted[0]]):
            with self.assertRaises(gate.ContractError):gate.require_exact_exports(rows,bad)
        text="1: 0 0 FUNC GLOBAL DEFAULT UND provider\n2: 40 1 FUNC GLOBAL DEFAULT 1 owned\n3: 0 9 FUNC LOCAL DEFAULT 1 other"
        self.assertEqual(gate.elf_symbols(text),["owned"])
        with self.assertRaises(gate.ContractError):gate.elf_symbols("1: 4 8 OBJECT GLOBAL DEFAULT 1 data")

    def test_exact_capacity_and_no_host_marker(self):
        digest=bytes([0xa5,0,*range(2,32)])
        proto=C.CFUNCTYPE(C.c_int32,C.POINTER(C.c_uint8),C.c_uint32)
        def make(case):
            @proto
            def fn(p,cap):
                if not p:return -1
                if cap<32:
                    if case=="short":p[0]=201
                    return -8
                for i,x in enumerate(digest):
                    if case!="skip_guard_value" or i!=0:p[i]=x
                if case=="wrong":p[9]=200
                if case=="extra" and cap==39:p[32]=0
                return 0
            return fn
        gate.check_marker(make("good"),digest)
        for case in ("short","wrong","extra","skip_guard_value"):
            with self.assertRaises(gate.ContractError):gate.check_marker(make(case),digest)

    def test_private_paths_ascii_utf16_and_public_virtual_names(self):
        with tempfile.TemporaryDirectory(dir=self.work) as tmp:
            p=Path(tmp)/"result"
            roots=[(str(Path(tmp)/"private folder"),"/rune-build/source")]
            for encoding in ("utf-8","utf-16-le"):
                for tail in ("src", ""):
                    p.write_bytes(str(Path(tmp)/"private folder"/tail).encode(encoding))
                    with self.assertRaises(RuntimeError):native_paths.verify_binary(p,roots)
            p.write_bytes(b"/rune-build/source/src and /rustc/0123")
            self.assertTrue(native_paths.verify_binary(p,roots)["remapped"])
            f=native_paths.flags("x86_64-pc-windows-msvc",roots)
            self.assertIn("target-feature=+crt-static",f)
            self.assertTrue(any(x.startswith("--remap-path-prefix=") for x in f))

    @classmethod
    def setUpClass(cls):
        cls.work=ROOT/"target"/"sdk-gate-tests"
        cls.work.mkdir(parents=True,exist_ok=True)


if __name__=="__main__":
    unittest.main()
