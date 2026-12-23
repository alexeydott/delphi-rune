"""Negative packaging checks against the actual GUI executable without opening a window."""
from pathlib import Path
import argparse, hashlib, json, os, shutil, subprocess


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--exe", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    args = parser.parse_args()
    exe = args.exe.resolve(strict=True)
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    unrelated = out / "empty-cwd"
    unrelated.mkdir()
    original_sha = hashlib.sha256(exe.read_bytes()).hexdigest()
    files = ("Inter-Regular.ttf", "ru-signs-font/RuSignsFont-Regular.ttf", "ru-signs-font/signs-catalog.json")
    results = []
    for case, message in (("missing-sign", "RuSignsFont-Regular.ttf"),
                          ("corrupt-inter", "Wrong font bytes"),
                          ("permuted-catalog", "Catalog bindings differ")):
        package = out / case
        (package / "ru-signs-font").mkdir(parents=True)
        try:
            os.link(exe, package / exe.name)  # executable only; never modify a linked file
        except OSError:
            shutil.copyfile(exe, package / exe.name)
        for name in files:
            if case == "missing-sign" and name.endswith("/RuSignsFont-Regular.ttf"):
                continue
            data = (exe.parent / name).read_bytes()
            if case == "corrupt-inter" and name == "Inter-Regular.ttf":
                data = data[:-1] + bytes([data[-1] ^ 1])
            if case == "permuted-catalog" and name.endswith(".json"):
                catalog = json.loads(data.decode("utf-8-sig"))
                first, second = catalog["signs"][:2]
                first["pua"], second["pua"] = second["pua"], first["pua"]
                data = json.dumps(catalog).encode("utf-8")
            (package / name).write_bytes(data)
        evidence = out / (case + "-unexpected-evidence")
        run = subprocess.run([str(package / exe.name), "--verify-font", str(evidence)],
                             cwd=unrelated, capture_output=True, timeout=30, check=False)
        error = run.stderr.decode("utf-8", errors="replace")
        if run.returncode != 1 or message not in error or evidence.exists():
            raise SystemExit(f"{case}: exit={run.returncode}, expected {message!r}, got {error!r}")
        results.append({"case": case, "exit": run.returncode, "expected_error": message})
    (out / "result.json").write_text(json.dumps({"exe_sha256": original_sha, "passed": results}, indent=2), encoding="utf-8")
    print(f"{len(results)} packaging error paths passed")


if __name__ == "__main__":
    main()
