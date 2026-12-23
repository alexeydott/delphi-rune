#!/usr/bin/env python3
"""Verify the cross-compiler fixture with an independent JSON parser and the actual bridge."""
import argparse
import ctypes as C
import json
import pathlib
import subprocess

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("executable", type=pathlib.Path)
    parser.add_argument("library", type=pathlib.Path)
    parser.add_argument("--capture", type=pathlib.Path)
    args = parser.parse_args()
    data = subprocess.check_output([str(args.executable.resolve()), "--fixture"]).rstrip(b"\r\n")
    assert data.isascii()
    root = json.loads(data)
    assert root["kind"] == "form" and root["w"] == 400 and root["h"] == 264
    a, b = root["children"]
    assert (a["name"], b["name"]) == ("FrameA", "FrameB")
    assert a["enabled"] and not b["visible"]
    label, button, edit = a["children"]
    assert (label["x"], label["y"]) == (2.5, 3.25)
    assert label["text"] == 'quote " slash \\ line\n\t\u03b1\U0001f642'
    assert button["name"] == "FrameA/Apply" and button["text"] == "Apply & save"
    assert edit["text"] == 'A\U0001f642' and edit["placeholder"] == "input"
    assert edit["read_only"] and not edit["enabled"] and edit["max_length"] == 3
    checkbox, button_b, nonascii = b["children"]
    assert checkbox["value"] == 1 and checkbox["text"] == "Ready" and checkbox["x"] == -5
    assert button_b["name"] == "FrameB/Apply" and nonascii["name"] == "FrameB/%D0%AF"
    assert not {"fmx_layout", "source", "path"}.intersection(root)
    lib = C.CDLL(str(args.library.resolve()))
    lib.rune_host_create.argtypes = [C.c_void_p, C.c_void_p]
    lib.rune_host_create.restype = C.c_void_p
    lib.rune_host_destroy.argtypes = [C.c_void_p]
    lib.rune_host_destroy.restype = C.c_int32
    lib.rune_bridge_load_tree.argtypes = [C.c_void_p, C.c_char_p]
    lib.rune_bridge_load_tree.restype = C.c_int32
    host = lib.rune_host_create(None, None)
    assert host
    try:
        assert lib.rune_bridge_load_tree(host, data) == 0
        # An independent negative from the same scene. The writer rejects this too.
        edit["max_length"] = 2
        assert lib.rune_bridge_load_tree(host, json.dumps(root).encode()) < 0
    finally:
        assert lib.rune_host_destroy(host) == 0
    if args.capture:
        args.capture.write_bytes(data)
    print("PASS: fixed portable snapshot decoded independently; genuine shared library accepts the fixture and rejects a UTF-16 overflow")

if __name__ == "__main__":
    main()
