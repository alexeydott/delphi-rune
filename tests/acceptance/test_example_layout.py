"""Guard runnable example placement and repository-relative build inputs."""
from pathlib import Path
import subprocess
import sys
import tempfile
import tomllib
import unittest
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "ci"))
import build_bridge_release as release

NS = {"m": "http://schemas.microsoft.com/developer/msbuild/2003"}


def project_path(project, value):
    value = value.replace("$(RuneFmxRoot)", str(ROOT)).replace(
        "$(MSBuildProjectDirectory)", str(project.parent))
    return (project.parent / value.replace("\\", "/")).resolve()


class ExampleLayout(unittest.TestCase):
    def test_examples_are_not_split_across_legacy_directories(self):
        tracked = subprocess.check_output(["git", "ls-files", "-z"], cwd=ROOT).decode("utf-8").split("\0")
        forbidden = ("delphi/demo/", "demos/", "benchmarks/rune-compare/native/", "benchmarks/rune-animation/native/")
        self.assertFalse([p for p in tracked if p.startswith(forbidden)])
        self.assertNotIn("benchmarks/render-stress/main.rs", tracked)
        for path in ("examples/pascal", "examples/rust", "examples/c"):
            self.assertTrue((ROOT / path).is_dir(), path)

    def test_delphi_example_references_resolve_inside_checkout(self):
        examples = list((ROOT / "examples/pascal").glob("*/*.dproj"))
        self.assertTrue(examples)
        for project in examples:
            root = ET.parse(project).getroot()
            main = root.find(".//m:MainSource", NS)
            self.assertIsNotNone(main, project)
            self.assertTrue(project_path(project, main.text).is_file(), project)
            for node in root.findall(".//m:DCCReference", NS):
                target = project_path(project, node.attrib["Include"])
                self.assertTrue(target.is_relative_to(ROOT) and target.is_file(), (project, target))
            search = []
            for node in root.findall(".//m:DCC_UnitSearchPath", NS):
                for part in node.text.split(";"):
                    if part in ("", "$(DCC_UnitSearchPath)", "$(AUTOPILOT_BRIDGE)", "$(AutopilotBridgePath)"):
                        continue
                    # The optional, source-only Win64 Skia benchmark is built against an
                    # independently supplied pinned Skia API and licensed RAD support units.
                    # Do not exempt any other project or arbitrary external search path.
                    if (
                        project.relative_to(ROOT).as_posix()
                        == "examples/pascal/RuneAnimationFmx/RuneAnimationFmxSkia.dproj"
                        and part in ("$(SkiaSourceRoot)", "$(SkiaSourceRoot)\\FMX", "$(SkiaRadSupportRoot)")
                    ):
                        continue
                    target = project_path(project, part)
                    self.assertTrue(target.is_relative_to(ROOT) and target.is_dir(), (project, target))
                    search.append(target)
            self.assertIn(ROOT / "delphi", search, project)

    def test_rust_example_targets(self):
        cargo = tomllib.loads((ROOT / "Cargo.toml").read_text(encoding="utf-8"))
        stress = next(b for b in cargo["bin"] if b["name"] == "RuneRenderStress")
        self.assertEqual(stress["path"], "examples/rust/render-stress/main.rs")
        self.assertTrue((ROOT / stress["path"]).is_file())
        for path in (ROOT / "examples/rust").glob("*/Cargo.toml"):
            manifest = tomllib.loads(path.read_text(encoding="utf-8"))
            self.assertTrue((path.parent / "Cargo.lock").is_file(), path)
            targets = manifest.get("bin", [{"path": "src/main.rs"}])
            for target in targets:
                self.assertTrue((path.parent / target.get("path", "src/main.rs")).is_file(), path)

    def test_shared_meter_is_a_private_dependency_not_a_bridge_or_example_module(self):
        helper = ROOT / "crates/rune-frame-meter"
        info = tomllib.loads((helper / "Cargo.toml").read_text(encoding="utf-8"))
        self.assertIs(info["package"]["publish"], False)
        self.assertEqual(set(info["dependencies"]), {"rune"})
        self.assertIn("full-runtime", info["dependencies"]["rune"]["features"])
        cargo = tomllib.loads((ROOT / "Cargo.toml").read_text(encoding="utf-8"))
        dep = cargo["target"]['cfg(target_os = "windows")']["dependencies"]["rune-frame-meter"]
        self.assertIs(dep["optional"], True)
        self.assertIn("dep:rune-frame-meter", cargo["features"]["bench-telemetry"])
        native = ROOT / "examples/rust/rune-compare-native"
        package = tomllib.loads((native / "Cargo.toml").read_text(encoding="utf-8"))
        self.assertNotIn("rune_bridge", package["dependencies"])
        self.assertEqual((ROOT / dep["path"]).resolve(), helper)
        self.assertEqual((native / package["dependencies"]["rune-frame-meter"]["path"]).resolve(), helper)
        self.assertEqual(info["dependencies"]["rune"]["rev"], package["dependencies"]["rune"]["rev"])
        self.assertEqual(info["dependencies"]["rune"]["rev"], cargo["dependencies"]["rune"]["rev"])

    def test_native_stage_copies_actual_example_inputs(self):
        temp_parent = ROOT / "target"
        temp_parent.mkdir(exist_ok=True)
        with tempfile.TemporaryDirectory(prefix="layout-stage-", dir=temp_parent) as work:
            work = Path(work)
            stage, _ = release.stage_bridge(work, work / "upstream")
            for path in ("examples/rust/render-stress/main.rs", "crates/rune-frame-meter/Cargo.toml", "crates/rune-frame-meter/src/lib.rs",
                         "examples/pascal/RuneGuiDemo/assets/alpine.png", "examples/pascal/RuneGuiDemo/assets/observatory-transit.mp4"):
                self.assertEqual((stage / path).read_bytes(), (ROOT / path).read_bytes(), path)


if __name__ == "__main__":
    unittest.main()
