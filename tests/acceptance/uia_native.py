"""Check the real Windows UI Automation provider on an inactive private desktop.
Usage: python -B tests/acceptance/uia_native.py build/win64/RuneGuiDemo.exe
Requires 64-bit Windows, .NET Framework v4 with WPF UIAutomationClient, and Python 3.11+.
"""
import argparse
import ctypes as C
import os
from pathlib import Path
import subprocess
import uuid

from atlas_native_edges import Session
from feature_module_witness import witness
from feature_test_paths import WORK
from isolated_win32 import TestDesktop
import native_gui_probe as ng


def compile_client(work):
    framework = Path(os.environ["SystemRoot"]) / "Microsoft.NET/Framework64/v4.0.30319"
    compiler = framework / "csc.exe"
    references = [framework / "WPF" / name for name in
                  ("UIAutomationClient.dll", "UIAutomationTypes.dll", "WindowsBase.dll")]
    for item in [compiler, *references]:
        if not item.is_file():
            raise FileNotFoundError(f"Native UI Automation test dependency not installed: {item}")
    output = work / "RuneUiAccessProbe.exe"
    argv = [str(compiler), "/nologo", "/target:exe", "/platform:x64",
            *(f"/r:{ref}" for ref in references), f"/out:{output}",
            str(Path(__file__).with_name("RuneUiAccessProbe.cs"))]
    subprocess.run(argv, check=True, cwd=work, timeout=60)
    return output


def run(exe):
    exe = exe.resolve(strict=True)
    work = WORK / "evidence" / ("uia-" + uuid.uuid4().hex)
    work.mkdir(parents=True, exist_ok=False)
    print(work, flush=True)
    probe = compile_client(work)
    result = work / "result.txt"
    with TestDesktop() as desktop:
        win = ng.WindowSystem(desktop)
        old = win.set_dpi(C.c_void_p(-4))
        session = proc = None
        try:
            session = Session(win, exe, work / "demo")
            witness(session.d.process.pid, exe.with_name("rune_bridge.dll"))
            proc = desktop.spawn(probe, [str(session.d.hwnd), str(session.d.process.pid), str(result)], work)
            rc = proc.wait(25)
            if rc != 0:
                raise RuntimeError(result.read_text(encoding="utf-8-sig") if result.is_file()
                                   else f"Native UI Automation client exited with {rc}")
            session.finished()
            session = None
        finally:
            if proc is not None:
                if proc.poll() is None:
                    proc.kill()
                    proc.wait(4)
                proc.close()
            if session:
                session.abort()
            if old:
                win.set_dpi(old)
    print("PASS: named native Rune controls, InvokePattern, and updated feature tabs.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("exe", type=Path)
    run(parser.parse_args().exe)
