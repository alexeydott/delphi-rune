"""Exercise untraced interactive and traced comparison UIs on an inactive test desktop.

Pointer input here is posted to the owned HWND, not injected into the user's desktop.
The separate check_installed_win64.py proves genuine no-argument startup.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import time
import re
import ctypes as C

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "benchmarks" / "rune-compare"))
from win_driver import Target, TestDesktop, F, qpc, get_modules, WindowSystem, pack_pt, px
from visual_oracle import check_pair, read

CASES = (
    ("fmx", "RuneCompareFmx.exe", "Rune Compare - FMX", False),
    ("bridge", "RuneCompareBridge.exe", "Rune Compare - Bridge", True),
    ("rune", "RuneCompareNative.exe", "Rune Compare - Rune", False),
)
TRACE_VARS = ("RUNE_COMPARE_TRACE", "RUNE_COMPARE_RENDERER", "RUNE_FMX_STRESS_TRACE", "RUNE_BRIDGE_LIB_PATH", "RUNE_COMPARE_INTERACTIVE", "RUNE_CPU_FIRST")

class InteractiveTarget(Target):
    # The window title deliberately changes with actual measured results.
    def __init__(self, desktop, child, title):
        self.p=child
        self.win=WindowSystem(desktop)
        self.dpi_context=self.win.set_dpi(C.c_void_p(-4))
        self.title=title
        end=time.monotonic()+15
        while time.monotonic()<end:
            if child.poll() is not None: raise RuntimeError(f"window exited {child.poll()}")
            matches=[h for h,t in self.win.windows(child.pid) if t.startswith(title+" | ")]
            if len(matches)==1:
                self.h=matches[0]
                self.dpi=self.win.get_dpi(self.h)
                return
            time.sleep(.05)
        raise TimeoutError("live comparison title did not appear")
    def check(self):
        if self.p.poll() is not None or not self.win.is_window(self.h) or self.win.owner(self.h)!=self.p.pid or not self.win.title(self.h).startswith(self.title+" | "):
            raise RuntimeError("live comparison HWND changed")
    def toggle(self):
        point=pack_pt(px(459,self.dpi),px(36,self.dpi))
        for msg,wp in [(0x200,0),(0x201,1),(0x202,0)]:
            self.post(msg,wp,point)
            time.sleep(.075)
    def wait_title(self, pattern, seconds=10):
        end=time.monotonic()+seconds
        while time.monotonic()<end:
            self.check()
            label=self.win.title(self.h)
            if re.search(pattern,label): return label
            time.sleep(.1)
        raise RuntimeError(f"no title match {pattern}: {self.win.title(self.h)}")

def trial(base, out, case, explicit, mode="cpu"):
    name, file, title, uses_bridge = case
    cwd = out / (name + ("-"+mode+"-cli" if explicit else "-manual"))
    cwd.mkdir()
    with (base / file).open("rb") as f:
        exe_sha = hashlib.file_digest(f, "sha256").hexdigest()
    app_trace = cwd / "trace.csv"
    for var in TRACE_VARS:
        os.environ.pop(var, None)
    if explicit:
        args = ["--"+mode, "--profile", "labels", "--trace", str(app_trace)]
    else:
        args = ["--cpu"]
        # An inherited diagnostic setting must not unexpectedly write a file in
        # an ordinary GUI session. Never use a real user's environment values.
        os.environ["RUNE_COMPARE_TRACE"] = str(cwd / "inherited.csv")
        os.environ["RUNE_FMX_STRESS_TRACE"] = str(cwd / "legacy.csv")
    if name == "fmx":
        # The real global cursor belongs to a different desktop. This test-only
        # route refreshes FMX hover at the addressed release coordinate before
        # normal WM_LBUTTONUP; it does not dispatch Step or synthesize a paint.
        args.append("--posted-wheel")
    before_path, after_path = out / f"{cwd.name}-before.png", out / f"{cwd.name}-after.png"
    with TestDesktop() as desktop:
        child = desktop.spawn(base / file, args, cwd)
        target = None
        try:
            target = Target(desktop, child, title) if explicit else InteractiveTarget(desktop, child, title)
            time.sleep(.65)
            dlls = [x for x in get_modules(child) if x.name.lower() in (
                "rune_bridge.dll", "rune_compare_bridge.dll", "rune_stress_bridge.dll")]
            if uses_bridge:
                assert len(dlls) == 1 and dlls[0].samefile(base / "rune_bridge.dll"), dlls
            else:
                assert not dlls, dlls
            target.capture(before_path)
            before = read(before_path)
            target.click(1, "single", qpc() + round(.07 * F), 45)
            end=time.monotonic()+5
            while True:
                time.sleep(.2)
                target.capture(after_path)
                verdict = check_pair(before, read(after_path), target.dpi, 1)
                if verdict["pass_"]: break
                if time.monotonic() > end:
                    raise RuntimeError(f"{cwd.name}: Step did not visibly change exactly one cell: {verdict}")
            if not explicit:
                target.toggle()
                loading_title=target.wait_title(r"LOAD \| [1-9]\d* FPS (drawn|painted) \| p95 gap [0-9.]+ ms")
                target.toggle()
                idle_title=target.wait_title(r"IDLE \| 0 FPS (drawn|painted)")
            else:
                loading_title=idle_title=None
            target.post(0x10,0,0)
            assert child.wait(timeout=12) == 0, cwd.name
        finally:
            if child.poll() is None: child.kill()
            child.close()
            if target:
                target.win.set_dpi(target.dpi_context)
    if explicit:
        trace_lines = app_trace.read_text(encoding="utf-8-sig").splitlines()
        ops = [line for line in trace_lines if line.startswith("op,")]
        assert len(ops) == 1 and ops[0].startswith("op,1,single,1,"), (cwd.name, ops)
        if name == "fmx":
            assert any(line.startswith("meta,button_route,") and "normal WM_LBUTTONUP" in line for line in trace_lines), cwd.name
        if uses_bridge:
            assert (cwd/"trace.csv.render.csv").is_file(), cwd.name
    elif list(cwd.iterdir()):
        raise RuntimeError(f"manual launch wrote unexpected files: {list(cwd.iterdir())}")
    print("PASS", cwd.name, "Step, proper module, clean exit", flush=True)
    return dict(case=cwd.name,sha256=exe_sha,trace=explicit,modules=[str(x) for x in dlls],
                step=verdict["pass_"],changed_cells=verdict["actual_count"],
                input="addressed FMX mouse-up" if name=="fmx" else "posted mouse",
                load=loading_title,idle=idle_title,exit=0)

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bin",type=Path,required=True)
    parser.add_argument("--out",type=Path,required=True)
    parser.add_argument("--trace-modes",nargs="+",choices=("cpu","gpu","auto"),default=["cpu"])
    opt=parser.parse_args()
    base=opt.bin.resolve(strict=True)
    out=opt.out.resolve()
    out.mkdir(parents=True,exist_ok=False)
    result=[]
    saved={k:os.environ.get(k) for k in TRACE_VARS}
    try:
        for case in CASES:
            result.append(trial(base,out,case,False))
            for mode in opt.trace_modes:
                result.append(trial(base,out,case,True,mode))
            for var in TRACE_VARS:
                os.environ.pop(var,None)
            failed=subprocess.run([str(base/case[1]),"--cpu","--trace"],cwd=out,capture_output=True,timeout=10)
            assert failed.returncode!=0 and b"trace" in failed.stderr.lower(), (case[0],failed.returncode,failed.stderr)
    finally:
        for k,v in saved.items():
            if v is None: os.environ.pop(k,None)
            else: os.environ[k]=v
        (out/"report.json").write_text(json.dumps(result,indent=2),encoding="utf-8")
    print("PASS: all three untraced interactive and traced comparison UIs; malformed trace arguments rejected")

if __name__=="__main__":
    main()
