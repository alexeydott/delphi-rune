#!/usr/bin/env python3
"""Build the pinned bridge alone, without RAD Studio or FPC. Python 3.11+."""
from __future__ import annotations

import argparse
import ctypes as C
import hashlib
import gzip
import io
import json
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import tomllib
import zipfile

import native_release_paths as native_paths
import verify_native_contract as sdk_contract
import distribution_notices as dist
import native_inventory
import rune_date_patch_cache as date_cache

ROOT = Path(__file__).resolve().parents[1]
PIN = "d2cf2fd99fc7b7307d5809ee8af0edaabce84461"
PATCHES = {
    "rune-live-render.patch": "e81306b910c536dbe907529943b5fb802d7d15fd512960d801df7a7c46b62555",
    "rune-win32-explicit-hide.patch": "7719b94a2be52358e3a9122608b49d608afabaf3d7761615f8ba730acd3b13a8",
    "rune-gst-appsrc-pull.patch": "5c98c88d30d61374f56e6eceac0b69cf4345106764d13a86163a81b4e3e53c17",
    "rune-native-input-owner-tag.patch": "15a4268a408868f2dc2a45b0696a5e1b9c34f3a1a746d46a6b9c6b3e9ff20622",
    "rune-ribbon-datepicker.patch": "3cdebedcf6f0a89f65ee3fc72045b9b8f4f933797004840246d2fd5ffa899c7c",
    "rune-ribbon-datefield-stable-cumulative.patch": "cb020cf0f74fabfdbacc29ed4347da75b282bbc1c82c57a20fec54b3cf05e63f",
}
MEDIA_SOURCE = Path("crates/rune-media-av/src/video/linux/ffi/element.rs")
MEDIA_SOURCE_SHA256 = "83d01cd09e0182d3a3ffb3d38747fd8023076e5146b072b04db54440904fccaf"
FEATURES = "live-render-switch,bench-telemetry"
UPSTREAM = "https://github.com/anomalyco/rune"


def run(*args, cwd=ROOT, capture=False, env=None):
    command = [str(x) for x in args]
    print("+", subprocess.list2cmdline(command), flush=True)
    return subprocess.run(command, cwd=cwd, check=True, env=env,
                          stdout=subprocess.PIPE if capture else None,
                          text=capture).stdout


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def registry_entries(path):
    with path.open("rb") as f:
        packages = tomllib.load(f)["package"]
    result = []
    for p in packages:
        if p.get("source", "").startswith("registry+"):
            result.append((p["name"], p["version"], p["source"], p["checksum"]))
    return sorted(result)


def resolved_media(metadata, upstream):
    """Prove the selected bridge actually uses the patched media dependency."""
    graph = metadata["resolve"]
    edges = {node["id"]: node["deps"] for node in graph["nodes"]}
    packages = {p["id"]: p for p in metadata["packages"]}
    seen, pending = set(), [graph["root"]]
    while pending:
        package = pending.pop()
        if package not in seen:
            seen.add(package)
            pending.extend(dep["pkg"] for dep in edges[package])
    matches = [packages[k] for k in seen if packages[k]["name"] == "rune-media-av"]
    expected = (upstream / "crates/rune-media-av/Cargo.toml").resolve(strict=True)
    source = (upstream / MEDIA_SOURCE).resolve(strict=True)
    if (len(matches) != 1 or matches[0]["source"] is not None
            or Path(matches[0]["manifest_path"]).resolve(strict=True) != expected
            or digest(source) != MEDIA_SOURCE_SHA256):
        raise RuntimeError("The bridge did not resolve the exact patched Rune media provider")
    return {"package_id": matches[0]["id"], "manifest": str(expected),
            "source_path": str(source), "source_sha256": MEDIA_SOURCE_SHA256,
            "patch_sha256": PATCHES["rune-gst-appsrc-pull.patch"]}


def prepare_upstream(upstream, source):
    """Populate one caller-owned, empty directory from the fixed revision and patchset."""
    upstream=date_cache.ordinary_path(upstream,missing_leaf=True)
    upstream.mkdir()
    def git(*args, **options):
        return run("git", "-c", "core.autocrlf=false", "-c", "core.fsmonitor=false", *args,
                   cwd=upstream,env=date_cache.clean_git_environment(),**options)
    git("init", "--quiet", "--template=")
    git("fetch", "--depth=1", "--", source, PIN)
    git("checkout", "--detach", PIN)
    if git("rev-parse", "HEAD", capture=True).strip() != PIN:
        raise RuntimeError("Wrong Rune source revision")
    for name, expected in PATCHES.items():
        patch = ROOT / "benchmarks" / "rune-compare" / name
        if digest(patch) != expected:
            raise RuntimeError(f"Patch hash mismatch: {patch}")
        # Even with Windows core.autocrlf=true the Rust postimage must match
        # the LF bytes from the pinned upstream tree on all build hosts.
        git("apply", "--check", patch)
        git("apply", patch)
    for name in PATCHES:
        git("apply", "--reverse", "--check", ROOT / "benchmarks" / "rune-compare" / name)


def stage_bridge(work, upstream):
    """Stage the complete bridge input inventory against the caller's verified Rune tree."""
    stage = work / "bridge"
    stage.mkdir()
    for name in ("Cargo.toml", "Cargo.lock", "build.rs"):
        shutil.copy2(ROOT / name, stage / name)
    shutil.copytree(ROOT / "src", stage / "src")
    (stage / ".cargo").mkdir()
    shutil.copy2(ROOT / ".cargo" / "config.toml", stage / ".cargo" / "config.toml")
    helper = Path("crates/rune-frame-meter")
    shutil.copytree(ROOT / helper / "src", stage / helper / "src")
    shutil.copy2(ROOT / helper / "Cargo.toml", stage / helper / "Cargo.toml")
    # Cargo recognises the binary targets even for --lib. Native tests embed both original image/media fixtures.
    for rel in ("examples/pascal/RuneGuiDemo/assets/alpine.png", "examples/pascal/RuneGuiDemo/assets/observatory-transit.mp4",
                "examples/rust/render-stress/main.rs"):
        dest = stage / rel
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(ROOT / rel, dest)
    patch_cfg = stage / "rune-patch.toml"
    lines = ['[patch."https://github.com/anomalyco/rune"]']
    for name in ("rune", "rune-host", "rune-i18n", "rune-kit-core", "rune-svg"):
        path = (upstream / "crates" / name).as_posix()
        lines.append(f'{name} = {{ path = {json.dumps(path)} }}')
    patch_cfg.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return stage, patch_cfg


def prepare(work, source):
    upstream = work / "upstream"
    prepare_upstream(upstream, source)
    return stage_bridge(work, upstream)


def check_payload(lib, work, is_windows):
    if not is_windows:
        return _check_payload_in_process(lib, work, False)
    # A ctypes-loaded DLL remains mapped in its interpreter. The release
    # parent must outlive packaging AND be able to delete its source stage.
    run(sys.executable, "-B", Path(__file__).resolve(), "--check-win64-payload", lib, work)
    # The PE check writes this receipt before the render smoke. Only consume
    # it once the entire child (including host destruction) succeeded.
    sdk = json.loads((work / "sdk-contract-check.json").read_bytes())
    if sdk["binary_sha256"] != digest(lib):
        raise RuntimeError("Payload receipt does not identify the staged Win64 DLL")
    return sdk


def _check_payload_in_process(lib, work, is_windows):
    # Bind only the current complete application + diagnostic contract.
    if is_windows:
        # The existing project checker parses PE32+/AMD64 imports and exports;
        # also verifies Cargo version-resource fields, not just file naming.
        ps = str(ROOT / "ci" / "verify_bridge_win64.ps1")
        report = work / "sdk-contract-check.json"
        run("pwsh", "-NoProfile", "-File", ps, "-Dll", lib, "-ContractReceipt", report)
        sdk = json.loads(report.read_text("utf-8"))
    else:
        header = run("readelf", "-h", lib, capture=True)
        if not (re.search(r"Class:\s+ELF64", header) and re.search(r"Type:\s+DYN", header)
                and re.search(r"Machine:\s+Advanced Micro Devices X86-64", header)):
            raise RuntimeError("Expected Linux x86_64 ELF shared object")
        deps = run("ldd", lib, capture=True)
        print(deps, flush=True)
        if "not found" in deps:
            raise RuntimeError("Linux shared-library dependency missing")
        sdk = sdk_contract.verify(lib)
    dll = C.CDLL(str(lib))
    dll.rune_host_create.argtypes = [C.c_void_p, C.c_void_p]
    dll.rune_host_create.restype = C.c_void_p
    dll.rune_host_destroy.argtypes = [C.c_void_p]
    dll.rune_host_destroy.restype = C.c_int32
    dll.rune_bridge_load_tree.argtypes = [C.c_void_p, C.c_char_p]
    dll.rune_bridge_load_tree.restype = C.c_int
    dll.rune_bridge_render_headless_png.argtypes = [C.c_void_p, C.c_uint32, C.c_uint32, C.c_char_p]
    dll.rune_bridge_render_headless_png.restype = C.c_int
    # The icon gallery uses a process-private real font. Register once before
    # any Rune renderer seals the private-font registry.
    font_bytes = (ROOT / "tests" / "ru-signs-font" / "RuSignsFont-Regular.ttf").read_bytes()
    font_data = C.create_string_buffer(font_bytes)
    dll.rune_bridge_register_font_v1.argtypes = [C.c_void_p, C.c_size_t, C.c_char_p]
    dll.rune_bridge_register_font_v1.restype = C.c_int
    if dll.rune_bridge_register_font_v1(font_data, len(font_bytes), b"RuSignsFont Hybrid") != 0:
        raise RuntimeError("Private Ribbon icon font registration failed")
    h = dll.rune_host_create(None, None)
    if not h:
        raise RuntimeError("ABI host creation failed")
    preview = work / "smoke.png"
    try:
        tree = b'{"name":"root","kind":"form","w":100,"h":60,"children":[{"name":"marker","kind":"rect","w":20,"h":20,"fill":"#ff0000"}]}'
        if dll.rune_bridge_load_tree(h, tree) != 0:
            raise RuntimeError("ABI tree load failed")
        if dll.rune_bridge_render_headless_png(h, 100, 60, str(preview).encode("utf-8")) != 0:
            raise RuntimeError("ABI headless render failed")
        if not preview.read_bytes().startswith(b"\x89PNG\r\n\x1a\n"):
            raise RuntimeError("ABI smoke returned no PNG")
        # Same real loaded DLL/SO, now exercise the Ribbon ABI separately.
        for name in ("rune_bridge_ribbon_load_v1", "rune_bridge_ribbon_patch_v1"):
            fn = getattr(dll, name)
            fn.argtypes = [C.c_void_p, C.c_char_p, C.c_char_p]
            fn.restype = C.c_int
        dll.rune_bridge_ribbon_get_v1.argtypes = [C.c_void_p, C.c_char_p, C.c_void_p, C.c_uint32, C.POINTER(C.c_uint32)]
        dll.rune_bridge_ribbon_get_v1.restype = C.c_int
        ribbon_tree = b'{"name":"root","kind":"form","w":300,"h":120,"children":[{"name":"Tools","kind":"ribbon","w":300,"h":120}]}'
        xml = b'<customUI><ribbon><tabs><tab id="home" label="Home"><group id="doc" label="Document"><button id="save" label="Save" onAction="OnSave"/></group></tab></tabs></ribbon></customUI>'
        if dll.rune_bridge_load_tree(h, ribbon_tree) != 0 or dll.rune_bridge_ribbon_load_v1(h, b"Tools", xml) != 0:
            raise RuntimeError("Ribbon ABI XML import failed")
        if dll.rune_bridge_ribbon_patch_v1(h, b"Tools", b'{"controls":[{"id":"save","label":"Save draft","enabled":false}]}') != 0:
            raise RuntimeError("Ribbon ABI patch failed")
        needed = C.c_uint32()
        if dll.rune_bridge_ribbon_get_v1(h, b"Tools", None, 0, C.byref(needed)) != 0 or not 1 < needed.value < 1024 * 1024:
            raise RuntimeError("Ribbon ABI read size failed")
        buf = C.create_string_buffer(needed.value)
        if dll.rune_bridge_ribbon_get_v1(h, b"Tools", buf, len(buf), C.byref(needed)) != 0:
            raise RuntimeError("Ribbon ABI read failed")
        saved = json.loads(buf.value)["controls"]["save"]
        if saved["label"] != "Save draft" or saved["enabled"] is not False:
            raise RuntimeError("Ribbon ABI state mismatch")
        ribbon_preview = work / "ribbon-smoke.png"
        if dll.rune_bridge_render_headless_png(h, 300, 120, str(ribbon_preview).encode("utf-8")) != 0 or not ribbon_preview.read_bytes().startswith(b"\x89PNG\r\n\x1a\n"):
            raise RuntimeError("Ribbon headless smoke failed")
        print("Ribbon ABI smoke passed: XML import, owner patch, state query and PNG", flush=True)
        # Every shipped example exercises actual XML parsing/painting on both OSes.
        examples = sorted((ROOT / "examples" / "pascal" / "RuneRibbonGallery" / "samples").glob("ribbon-sample-*.xml"))
        if len(examples) < 9:
            raise RuntimeError("Ribbon gallery examples missing")
        # Atlas is a distinct application resource, not an 11th Gallery example.
        def ribbon_snapshot(sample):
            needed = C.c_uint32()
            if dll.rune_bridge_ribbon_get_v1(h, b"Tools", None, 0, C.byref(needed)) != 0 or not 1 < needed.value < 8 * 1024 * 1024:
                raise RuntimeError(f"Ribbon example size query failed: {sample.name}")
            model = C.create_string_buffer(needed.value)
            if dll.rune_bridge_ribbon_get_v1(h, b"Tools", model, len(model), C.byref(needed)) != 0:
                raise RuntimeError(f"Ribbon example snapshot failed: {sample.name}")
            return json.loads(model.value)

        for sample in [*examples, ROOT / "examples" / "pascal" / "RuneGuiDemo" / "assets" / "atlas-ribbon.xml"]:
            code = dll.rune_bridge_ribbon_load_v1(h, b"Tools", sample.read_bytes())
            if code != 0:
                raise RuntimeError(f"Ribbon example failed: {sample.name}, status {code}")
            data = ribbon_snapshot(sample)
            if not data["tabs"] or not data["controls"]:
                raise RuntimeError(f"Ribbon example is empty: {sample.name}")
            if sample.name == "atlas-ribbon.xml":
                # Bind the actual resources, select the contextual tab and require exact
                # ID/PNG readback. This is ABI coverage, not an interactive FMX test.
                keys = ("alpine", "dunes", "tidal", "midnight", "mesa", "polar")
                entries = data["controls"]["studyGallery"]["collection"]["entries"]
                if [(e["id"], e["tag"]) for e in entries] != [(k, k) for k in keys]:
                    raise RuntimeError("Unexpected Atlas study identity in the loaded model")
                for entry in entries:
                    art = (sample.parent / f"atlas-thumb-{entry['id']}.png").read_bytes()
                    entry["icon"] = {"kind": "png", "png": art.hex()}
                changes = {"controls": [{"id":"pictureTools", "visible":True},
                                        {"id":"studyGallery", "collection":{"entries":entries}}],
                           "active_tab":"picture"}
                if dll.rune_bridge_ribbon_patch_v1(h, b"Tools", json.dumps(changes).encode()) != 0:
                    raise RuntimeError("Native bridge rejected the real Atlas thumbnails")
                data = ribbon_snapshot(sample)
                if (data["active_tab"] != "picture" or
                        data["controls"]["studyGallery"]["collection"]["entries"] != entries):
                    raise RuntimeError("Native bridge lost an Atlas thumbnail or item identity")
            png = work / (sample.stem + ".png")
            if dll.rune_bridge_render_headless_png(h, 300, 120, str(png).encode("utf-8")) != 0 or not png.read_bytes().startswith(b"\x89PNG\r\n\x1a\n"):
                raise RuntimeError(f"Ribbon example render failed: {sample.name}")
            print(f"Ribbon markup {sample.name}: {len(data['tabs'])} tabs, {len(data['controls'])} controls", flush=True)
    finally:
        if dll.rune_host_destroy(h) != 0:
            raise RuntimeError("ABI smoke: idle host was not consumed")
    print(f"ABI smoke passed; exactly {len(sdk['exports'])} own exports and the current SDK digest are present", flush=True)
    return sdk


def check_fpc(lib, work):
    """Compile and execute the real Free Pascal consumer and extended ABI tests."""
    stage = work / "fpc"
    units = stage / "units"
    units.mkdir(parents=True)
    env = os.environ.copy()
    env.pop("LD_LIBRARY_PATH", None)
    env["RUNE_BRIDGE_LIB_PATH"] = str(lib)
    gallery_font = (ROOT / "tests" / "ru-signs-font" / "RuSignsFont-Regular.ttf").resolve(strict=True)
    gallery_samples = ROOT / "examples" / "pascal" / "RuneRibbonGallery" / "samples"
    env["RUNE_RIBBON_TEST_FONT"] = str(gallery_font)
    for name, source in (("rune-fpc-demo", "examples/pascal/RuneFpcDemo/RuneFpcDemo.lpr"),
                         ("rune-fpc-extended-tests", "tests/acceptance/RuneFpcExtendedTests.lpr"),
                         ("rune-projection-tests", "tests/acceptance/RuneProjectionTests.dpr"),
                         ("rune-projection-layout-tests", "tests/acceptance/RuneProjectionLayoutTests.dpr"),
                         ("rune-mvvm-example", "examples/pascal/RuneMvvmExample/RuneMvvmExample.dpr"),
                         ("rune-view-model-tests", "tests/acceptance/mvvm/RuneViewModelTests.dpr"),
                         ("rune-claimed-host-tests", "tests/acceptance/mvvm/RuneClaimedHostTests.dpr"),
                         ("rune-bindings-tests", "tests/acceptance/mvvm/RuneBindingsTests.dpr"),
                         ("rune-ribbon-command-bindings-tests", "tests/acceptance/mvvm/RuneRibbonCommandBindingsTests.dpr"),
                         ("rune-table-model-tests", "tests/acceptance/mvvm/RuneTableModelTests.dpr"),
                         ("rune-table-controller-tests", "tests/acceptance/mvvm/RuneTableControllerTests.dpr"),
                         ("rune-projection-family-tests", "tests/acceptance/mvvm/RuneProjectionFamilyTests.dpr"),
                         ("rune-projection-family-document-tests", "tests/acceptance/mvvm/RuneProjectionFamilyDocumentTests.dpr"),
                         ("rune-owner-table-example", "examples/pascal/RuneOwnerTableExample/RuneOwnerTableExample.dpr"),
                         ("rune-controller-demo", "examples/pascal/RuneControllerDemo/RuneControllerDemo.dpr"),
                         ("rune-theme-demo", "examples/pascal/RuneThemeDemo/RuneThemeDemo.dpr"),
                         ("rune-control-gallery", "examples/pascal/RuneControlGallery/RuneControlGallery.dpr"),
                         ("rune-fpc-full-fenv", "tests/acceptance/RuneFpcFloatEnvTests.lpr"),
                         ("rune-ribbon-demo", "examples/pascal/RuneRibbonDemo/RuneRibbonDemo.dpr"),
                         ("rune-ribbon-gallery", "examples/pascal/RuneRibbonGallery/RuneRibbonGallery.dpr"),
                         ("mfc-ribbon-to-ribbonx", "examples/pascal/MfcRibbonToRibbonX/MfcRibbonToRibbonX.dpr"),
                         ("rune-ribbon-wave-tests", "tests/acceptance/RuneRibbonWaveTests.dpr"),
                         ("rune-managed-menu-wire-tests", "tests/acceptance/RuneManagedMenuWireTests.dpr"),
                         ("rune-ribbon-date-wire-tests", "tests/acceptance/RuneRibbonDateWireTests.dpr"),
                         ("rune-applied-mask-wire-tests", "tests/acceptance/RuneAppliedMaskWireTests.dpr"),
                         ("rune-ribbon-source-api-probe", "tests/acceptance/RuneRibbonSourceApiProbe.dpr"),
                         ("rune-table-cell-model-tests", "tests/acceptance/RuneTableCellModelTests.dpr"),
                         ("rune-button-face-wire-tests", "tests/acceptance/RuneButtonFaceWireTests.dpr"),
                         ("rune-projection-button-face-tests", "tests/acceptance/mvvm/RuneProjectionButtonFaceTests.dpr"),
                         ("rune-ribbon-surface-tests", "tests/acceptance/RuneRibbonSurfaceTests.dpr"),
                         ("rune-ribbon-utilities-tests", "tests/acceptance/RuneRibbonUtilitiesTests.dpr"),
                         ("rune-controls-consumer-tests", "tests/acceptance/RuneControlsConsumerTests.dpr"),
                         ("rune-controls-interaction-probe", "tests/acceptance/RuneControlsInteractionProbe.dpr"),
                         ("rune-rich-controls-tests", "tests/acceptance/RuneRichControlsTests.dpr"),
                         ("rune-rich-interaction-probe", "tests/acceptance/RuneRichInteractionProbe.dpr"),
                         ("rune-fpc-minimal-client", "tests/acceptance/RuneFpcMinimalClient.dpr"),
                         ("mfc-ribbon-api-tests", "tests/acceptance/RuneMfcRibbonApiTests.dpr"),
                         ("mfc-parser-contract", "tests/acceptance/RuneMfcParserContract.dpr")):
        run("fpc", "-B", "-uUSER_DEFINES_INC", "-O2", f"-Fu{ROOT / 'delphi'}", f"-FU{units}", f"-FE{stage}",
            f"-o{name}", *(["-dRUNE_MANAGED_MENU_WIRE_TESTS"] if name == "rune-managed-menu-wire-tests" else []),
            *([f"-Fu{ROOT / 'examples/pascal/shared'}", f"-Fu{(ROOT / source).parent}"] if source.startswith("examples/pascal/") else []),
            ROOT / source, cwd=stage)
    # Bare Pascal consumer: no extra link flags or process-wide Unicode manager.
    # The binary directory and runner system directories contain no installed bridge.
    bare_env = dict(env, PATH="/usr/bin:/bin")
    bare_env.pop("RUNE_BRIDGE_LIB_PATH", None)
    run(stage / "rune-fpc-minimal-client", "--missing", cwd=stage, env=bare_env)
    run(stage / "rune-fpc-minimal-client", lib, cwd=stage, env=bare_env)
    run(stage / "rune-ribbon-surface-tests", ROOT / "tests" / "acceptance" / "RibbonSurfaceConsumer.xml", cwd=stage, env=env)
    run(stage / "rune-ribbon-utilities-tests", ROOT / "tests" / "acceptance" / "RibbonUtilitiesConsumer.xml", cwd=stage, env=dict(env, LC_ALL="C", LANG="C"))
    run(stage / "rune-controls-consumer-tests", "--native", lib, cwd=stage, env=dict(bare_env, LC_ALL="C", LANG="C"))
    # Decode-free: five real rich types, media byte roundtrip and atomic owner CAS.
    run(stage / "rune-rich-controls-tests", "--native", lib, ROOT / "examples" / "pascal" / "RuneGuiDemo" / "assets" / "observatory-transit.mp4",
        cwd=stage, env=dict(bare_env, LC_ALL="C", LANG="C"))
    preview = stage / "fpc-preview.png"
    run(stage / "rune-fpc-demo", "--png", preview, cwd=stage, env=env)
    if not preview.read_bytes().startswith(b"\x89PNG\r\n\x1a\n"):
        raise RuntimeError("Free Pascal smoke produced no PNG")
    run(stage / "rune-fpc-extended-tests", cwd=stage, env=env)
    run(stage / "rune-projection-tests", cwd=stage, env=env)
    run(sys.executable, "-B", ROOT / "tests/acceptance/verify_projection.py", stage / "rune-projection-tests", lib, cwd=stage, env=env)
    run(stage / "rune-projection-layout-tests", cwd=stage, env=env)
    run(sys.executable, "-B", ROOT / "tests/acceptance/verify_projection_layout.py", stage / "rune-projection-layout-tests",
        stage / "rune-projection-tests", lib, cwd=stage, env=env)
    run(stage / "rune-mvvm-example", "--selftest", cwd=stage, env=env)
    run(stage / "rune-view-model-tests", cwd=stage, env=env)
    run(stage / "rune-claimed-host-tests", cwd=stage, env=env)
    run(stage / "rune-bindings-tests", cwd=stage, env=env)
    run(stage / "rune-ribbon-command-bindings-tests", cwd=stage, env=env)
    run(stage / "rune-table-model-tests", cwd=stage, env=env)
    run(stage / "rune-table-controller-tests", cwd=stage, env=env)
    for probe in ("rune-projection-family-tests", "rune-projection-family-document-tests"):
        scratch = stage / (probe + "-evidence")
        scratch.mkdir()
        run(stage / probe, cwd=stage, env=bare_env)
        run(stage / probe, "--native", lib, scratch, cwd=stage, env=bare_env)
    run(stage / "rune-owner-table-example", "--selftest", cwd=stage, env=env)
    run(stage / "rune-controller-demo", "--headless-out", stage / "controller.png", cwd=stage, env=env)
    if not (stage / "controller.png").read_bytes().startswith(b"\x89PNG\r\n\x1a\n"):
        raise RuntimeError("Controller demo did not produce PNG")
    run(sys.executable, "-B", ROOT / "tests/acceptance/controller/run_controller.py", lib,
        "--output", work / "controller-acceptance", cwd=stage, env=env)
    # Exercise both FPC import modes against this exact prebuilt ELF. The loader
    # matrix builds its small probes/fixtures only; no second Cargo or GPU run.
    run(sys.executable, "-B", ROOT / "tests" / "acceptance" / "dynamic_bridge" / "run_native.py",
        "--root", ROOT, "--library", lib, "--output", work / "loader-acceptance", cwd=stage, env=env)
    run(stage / "rune-theme-demo", "--selftest", cwd=stage, env=env)
    run(stage / "rune-control-gallery", "--selftest", "--media",
        ROOT / "examples/pascal/RuneGuiDemo/assets/observatory-transit.mp4", cwd=stage, env=env)
    # A valid ftyp prefix is not a valid MP4. Confirm rejected optional media
    # cannot prevent opening/using the other five gallery pages.
    invalid_clip = stage / "gallery-invalid.mp4"
    invalid_clip.write_bytes(bytes.fromhex("000000106674797069736F6D00000000"))
    gallery_trace = stage / "gallery-invalid.trace"
    run(stage / "rune-control-gallery", "--selftest", "--media", invalid_clip,
        "--trace", gallery_trace, cwd=stage, env=env)
    if "media source rejected" not in gallery_trace.read_text(encoding="utf-8"):
        raise RuntimeError("Control gallery did not isolate the invalid video source")
    # Use the distro Python for apt's dbus/gi modules. This starts its own Xvfb
    # and session bus, never the CI runner's or a developer's real desktop.
    run("/usr/bin/python3", "-B", ROOT / "tests" / "acceptance" / "LinuxThemePortal.py",
        lib, cwd=stage, env=env)
    # An exception-mask-only smoke can pass even though a real FPC window exits
    # before the first click. Exercise the calling-thread flags and both XIDs.
    run(stage / "rune-fpc-full-fenv", cwd=stage, env=env)
    run("/usr/bin/python3", "-B", ROOT / "tests" / "acceptance" / "LinuxRibbonFloatGui.py",
        stage / "rune-ribbon-gallery", stage / "rune-ribbon-demo", lib,
        gallery_samples, cwd=stage, env=env)
    run("/usr/bin/python3", "-B", ROOT / "tests" / "acceptance" / "LinuxRibbonWaveGui.py",
        stage / "rune-ribbon-gallery", lib, gallery_samples, cwd=stage, env=env)
    # Exercise actual editing, blur/commit order, selection identity and no-echo
    # callbacks in the packaged FPC GUI on a fresh X server, not a headless snapshot.
    run("/usr/bin/python3", "-B", ROOT / "tests" / "acceptance" / "LinuxRibbonEditorGui.py",
        stage / "rune-ribbon-gallery", lib, gallery_samples, cwd=stage, env=env)
    run("/usr/bin/python3", "-B", ROOT / "tests" / "acceptance" / "LinuxRibbonSurfaceGui.py",
        stage / "rune-ribbon-gallery", lib, gallery_samples, cwd=stage, env=env)
    run("/usr/bin/python3", "-B", ROOT / "tests" / "acceptance" / "LinuxRibbonUtilitiesGui.py",
        stage / "rune-ribbon-gallery", lib, gallery_samples, cwd=stage, env=env)
    run("/usr/bin/python3", "-B", ROOT / "tests" / "acceptance" / "LinuxStandaloneControlsGui.py",
        stage / "rune-controls-interaction-probe", lib, cwd=stage, env=env)
    run("/usr/bin/python3", "-B", ROOT / "tests" / "acceptance" / "LinuxRichControlsGui.py",
        stage / "rune-rich-interaction-probe", lib, cwd=stage, env=env)
    # C exercises mismatched x87/SSE rounding and sticky flags that cannot be
    # distinguished by FPC's portable GetExceptionMask alone.
    probe = stage / "linux-svg-fenv"
    run("cc", "-std=c11", "-O2", "-Wall", "-Wextra", "-Werror",
        ROOT / "tests" / "acceptance" / "LinuxSvgFenv.c", "-o", probe, "-ldl", "-lm")
    run(probe, lib, cwd=stage, env=env)
    run(stage / "rune-ribbon-demo", "--selftest", cwd=stage, env=env)
    # Exercise checkout discovery as well as the explicit asset used by the GUI harness.
    discovery_env = env.copy()
    discovery_env.pop("RUNE_RIBBON_TEST_FONT", None)
    run(stage / "rune-ribbon-gallery", "--samples-dir", gallery_samples, "--selftest", cwd=stage, env=discovery_env)
    run(stage / "rune-ribbon-gallery", "--samples-dir", gallery_samples, "--font", gallery_font, "--selftest", cwd=stage, env=env)
    run(stage / "rune-ribbon-wave-tests", cwd=stage, env=env)
    run(stage / "rune-managed-menu-wire-tests", cwd=stage, env=env)
    # Pure structural codecs: never exercise the native loader in this gate.
    run(stage / "rune-ribbon-date-wire-tests", cwd=stage, env=bare_env)
    run(stage / "rune-applied-mask-wire-tests", cwd=stage, env=bare_env)
    run(stage / "rune-ribbon-source-api-probe", cwd=stage, env=bare_env)
    run(stage / "rune-table-cell-model-tests", cwd=stage, env=env)
    run(stage / "rune-button-face-wire-tests", cwd=stage, env=env)
    face_evidence = stage / "button-face-evidence"
    face_evidence.mkdir()
    run(stage / "rune-projection-button-face-tests", lib, face_evidence, cwd=stage, env=bare_env)
    run(stage / "mfc-ribbon-api-tests", cwd=stage, env=env)
    run(sys.executable, "-B", ROOT / "tests" / "acceptance" / "verify_mfc_parser_contract.py",
        "--probe", stage / "mfc-parser-contract", "--check-linux-providers", cwd=stage, env=env)
    run(sys.executable, "-B", ROOT / "tests" / "acceptance" / "verify_mfc_ribbon_pascal.py",
        "--converter", stage / "mfc-ribbon-to-ribbonx", cwd=stage, env=env)


def write_archive(path, items, *, executable):
    """Stable archive metadata and ordering; gzip header has no clock or path."""
    items=dict(items)
    for name in items:
        dist.clean_member(name)
    if path.suffix==".zip":
        with zipfile.ZipFile(path,"x",compression=zipfile.ZIP_STORED) as z:
            for name,data in sorted(items.items()):
                info=zipfile.ZipInfo(name,date_time=(1980,1,1,0,0,0))
                info.create_system=3
                info.external_attr=(0o100755 if name==executable else 0o100644)<<16
                z.writestr(info,data,compress_type=zipfile.ZIP_STORED)
    else:
        with path.open("xb") as file, gzip.GzipFile(filename="",fileobj=file,mode="wb",mtime=0) as compressed:
            with tarfile.open(fileobj=compressed,mode="w",format=tarfile.USTAR_FORMAT) as z:
                for name,data in sorted(items.items()):
                    info=tarfile.TarInfo(name)
                    info.mode=0o755 if name==executable else 0o644
                    info.size=len(data)
                    z.addfile(info,io.BytesIO(data))


def package(out, lib, version, target, toolchain, sdk, privacy, notices, *, source, source_manifest):
    label = dist.PLATFORM[target]
    dist.validate_bundle(notices,label=label)
    binary=lib.read_bytes()
    if dist.notices.digest(binary)!=sdk["binary_sha256"]:
        raise RuntimeError("Archive library does not match the live ABI proof")
    metadata = {"version": version, "target": target, "rust": toolchain,
                "source":source, "native_source_manifest_sha256":source_manifest, "rune_revision": PIN, "patches": PATCHES, "features": FEATURES,
                "linux_appsrc_source_sha256": MEDIA_SOURCE_SHA256,
                "cargo_lock_sha256": digest(ROOT / "Cargo.lock"),
                "binary_sha256": dist.notices.digest(binary), "sdk_contract_sha256": sdk["abi_sha256"],
                "app_exports": sdk["app_exports"], "diagnostic_exports": sdk["diagnostic_exports"],
                "normal_dependencies_sha256":dist.notices.digest(notices["notices/dependencies-"+label+".json"]),
                "licensing":dist.packaged_legal_metadata(notices,owned_binary_portions=[lib.name]),
                "privacy": privacy}
    items={**notices, lib.name:binary,"build-metadata.json":dist.notices.json_bytes(metadata)}
    items["SHA256SUMS.txt"]=dist.checksum_map(items)
    out.mkdir(parents=True, exist_ok=False)
    # This raw leaf is solely for downstream local CI smoke tests.
    shutil.copy2(lib, out / lib.name)
    ext=".zip" if label=="win64" else ".tar.gz"
    archive=out/f"rune-bridge-v{version}-{label}{ext}"
    write_archive(archive,items,executable=lib.name if label=="linux-x64" else None)
    dist.verify_platform_archive(archive,expected_binary_sha=sdk["binary_sha256"])
    (out / f"SHA256SUMS-{label}.txt").write_text(f"{digest(archive)}  {archive.name}\n",
                                                encoding="ascii", newline="\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=ROOT / "target" / "ci-release" / "out")
    parser.add_argument("--rune-repo", default=UPSTREAM,
                        help="Optional local Git mirror (still checks out exact pinned commit)")
    parser.add_argument("--prepare-only", action="store_true", help="Validate patch and staged registry lock only")
    parser.add_argument("--check-win64-payload", nargs=2, type=Path, metavar=("DLL", "WORK"),
                        help=argparse.SUPPRESS)
    args = parser.parse_args()
    if args.check_win64_payload is not None:
        if platform.system() != "Windows":
            parser.error("--check-win64-payload requires Windows")
        lib, work = args.check_win64_payload
        _check_payload_in_process(lib.resolve(strict=True), work.resolve(strict=True), True)
        return
    with (ROOT / "Cargo.toml").open("rb") as f:
        manifest = tomllib.load(f)
    version = manifest["package"]["version"]
    toolchain = manifest["package"]["rust-version"]
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        raise RuntimeError("Expected numeric Cargo package version")
    ref = os.environ.get("GITHUB_REF", "")
    if ref.startswith("refs/tags/") and ref != f"refs/tags/v{version}":
        raise RuntimeError(f"Release tag must be v{version}, got {ref}")
    is_windows = platform.system() == "Windows"
    if platform.system() not in ("Windows", "Linux") or platform.machine().lower() not in ("amd64", "x86_64"):
        raise RuntimeError("Only native x86_64 Windows and Linux builds are supported")
    target = "x86_64-pc-windows-msvc" if is_windows else "x86_64-unknown-linux-gnu"
    # Both hosts validate data/markup. The FMX Atlas EXE itself is Windows-only.
    run(sys.executable, "-B", ROOT / "tests" / "acceptance" / "test_atlas_assets.py", cwd=ROOT)
    run(sys.executable, "-B", ROOT / "tools/generate_sdk_contract.py", "--check")
    for test in ("test_sdk_contract_generator.py", "test_sdk_native_contract_gate.py", "test_private_sdk_package.py"):
        run(sys.executable, "-B", ROOT / "tests" / "acceptance" / test, cwd=ROOT)
    target_root = ROOT / "target" / "ci-release"
    target_root.mkdir(parents=True, exist_ok=True)
    os.environ.setdefault("CARGO_TARGET_DIR", str(target_root / "compile"))
    os.environ["CARGO_TARGET_DIR"] = str(Path(os.environ["CARGO_TARGET_DIR"]).resolve())
    os.environ.setdefault("CARGO_INCREMENTAL", "0")
    if is_windows and not args.prepare_only and not os.environ.get("RUNE_RC"):
        os.environ["RUNE_RC"] = run("pwsh", "-NoProfile", "-Command",
            ". ./build-win64-common.ps1; Find-RuneResourceCompiler", capture=True).strip()
    rust = ("rustup", "run", toolchain, "cargo")
    original_lock = digest(ROOT / "Cargo.lock")
    with tempfile.TemporaryDirectory(prefix="source-", dir=target_root) as tmp:
        work = Path(tmp)
        stage, cfg = prepare(work, args.rune_repo)
        # Bind original staged source bytes before Cargo substitutes local paths
        # in its private copy of Cargo.lock.
        rows=sorted((p.relative_to(stage).as_posix(),digest(p)) for p in stage.rglob("*") if p.is_file() and p!=cfg)
        source_manifest=hashlib.sha256(json.dumps(rows,separators=(",",":")).encode()).hexdigest()
        # One unlocked metadata operation is intentional to substitute Rune's
        # local path crates. Registry packages (with checksums) must match exactly.
        base = (*rust, "--config", cfg)
        run(*base, "metadata", "--format-version", "1", "--filter-platform", target, cwd=stage, capture=True)
        if registry_entries(stage / "Cargo.lock") != registry_entries(ROOT / "Cargo.lock"):
            raise RuntimeError("Patched build changed registry package versions/checksums")
        resolution = json.loads(run(*base, "metadata", "--locked", "--format-version", "1",
                                    "--features", FEATURES, "--filter-platform", target,
                                    cwd=stage, capture=True))
        resolved_media(resolution, work / "upstream")
        if not args.prepare_only:
            # Separate final-output dirs prevent another manifest with this package
            # name/version from supplying the release leaf. Only dependencies are shared.
            import cargo_win64_artifacts as witness
            shared = Path(os.environ["CARGO_TARGET_DIR"])
            release_env, roots = native_paths.release_environment(target, shared, work/"upstream")
            release_env["CARGO_BUILD_BUILD_DIR"] = str(shared)
            options = ["--locked", "--release", "--target", target, "--features", FEATURES]
            release_env["RUNE_BRIDGE_BUILD_INPUT_ID"] = witness.build_input_id(
                stage/"Cargo.toml", [p for p in stage.rglob("*") if p.is_file()])
            run(*base, "test", "--lib", "-p", "rune_bridge", "-p", "rune-frame-meter", *options, "--target-dir", work/"cargo-tests", cwd=stage, env=release_env)
            if is_windows:
                linked = witness.build(stage/"Cargo.toml", shared, toolchain, cfg)
                lib = Path(linked["leaves"]["rune_bridge"]["path"])
            else:
                from build_fpc_native import compile_leaf
                os.utime(stage/"build.rs", None)
                lib = compile_leaf(list(base), options, stage, shared, resolution["resolve"]["root"], release_env)
            privacy = native_paths.verify_binary(lib, roots)
            sdk = check_payload(lib, work, is_windows)
            test_env = dict(os.environ, RUNE_BRIDGE_LIB_PATH=str(lib.resolve()))
            run(sys.executable, "-B", ROOT / "tests" / "acceptance" / "test_mfc_ribbon_converter.py", cwd=ROOT, env=test_env)
            run(sys.executable, "-B", ROOT / "tests" / "acceptance" / "verify_ribbon_controls_wave1.py",
                "--bridge", lib.resolve(), cwd=ROOT, env=test_env)
            run(sys.executable, "-B", ROOT / "tests" / "acceptance" / "verify_ribbon_editors_wave2.py",
                "--bridge", lib.resolve(), cwd=ROOT, env=test_env)
            run(sys.executable, "-B", ROOT / "tests" / "acceptance" / "verify_ribbon_surfaces_wave3.py",
                "--bridge", lib.resolve(), cwd=ROOT, env=test_env)
            run(sys.executable, "-B", ROOT / "tests" / "acceptance" / "verify_ribbon_studio_sample.py",
                "--bridge", lib.resolve(), cwd=ROOT, env=test_env)
            run(sys.executable, "-B", ROOT / "tests" / "acceptance" / "verify_controls_wave4.py",
                "--bridge", lib.resolve(), "--bridge-sha", digest(lib),
                "--out", work / "standalone-controls-wave4", cwd=ROOT, env=test_env)
            # ABI/retained pixels are deterministic without a window or decoder.
            # Actual keyboard, pointer, compositor and playback have separate gates.
            run(sys.executable, "-B", ROOT / "tests" / "acceptance" / "verify_controls_wave5.py",
                "--bridge", lib.resolve(), "--bridge-sha", digest(lib),
                "--out", work / "standalone-controls-wave5", cwd=ROOT, env=test_env)
            if not is_windows:
                check_fpc(lib, work)
            records=[json.loads(line) for line in (stage/"release-artifacts.jsonl").read_text(encoding="utf-8").splitlines()]
            native_inventory.collect(resolution,records,stage,work/"upstream",PIN,target,work)
            inventory=(json.loads((work/"normal-dependencies.json").read_bytes()),
                       json.loads((work/"normal-dependencies-portable.json").read_bytes()))
            revision=run("git","rev-parse","--verify","HEAD",capture=True).strip()
            materials=dist.bundle_from_inventory({dist.PLATFORM[target]:inventory},work/"upstream",
                                                dist.repo_reader(rev=revision),dist.toolchain_notice(toolchain))
            package(args.out.resolve(), lib, version, target, toolchain, sdk, privacy, materials, source=revision,source_manifest=source_manifest)
    if digest(ROOT / "Cargo.lock") != original_lock:
        raise RuntimeError("Original Cargo.lock unexpectedly changed")
    print(f"Verified patched Rune {PIN}, original registry lock unchanged", flush=True)


if __name__ == "__main__":
    main()
