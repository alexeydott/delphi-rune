"""Deliver real OS close requests to the signed-up, process-owned Rune window.
Usage: python verify_projection_close_window.py COMPILED_CONTROLLER_TESTS LIBRARY REPORT_DIR
Both GUI runs are isolated: an inactive Windows desktop or a new Xvfb server.
"""
import json
import os
from pathlib import Path
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

# One entry per WM_CLOSE/WM_DELETE request. The final request must actually close the window.
SCENARIOS = {
    "matrix": [["P1G", "U1A"], ["P2A", "U2V"], ["P3E", "U3A"], ["P4A", "U4E"], ["P5A", "U5A"]],
    "alone": [["P1V"], ["P2A"]],
    # A previous vote cannot close under a newly installed or removed policy.
    "replace-ordinary": [["U1R"], ["N1V"], ["N2A"]],
    "remove-ordinary": [["U1C"], []],
    "same-ordinary": [["U1S"]],
}

def lines(file):
    try:
        return file.read_text(encoding="ascii").splitlines()
    except (FileNotFoundError, PermissionError):
        return []

def verify(mode, trace, post, wait_observed, alive, wait_exit):
    expected = ["ready"]
    for ix, stage in enumerate(SCENARIOS[mode]):
        alive()
        post()
        expected += stage
        if ix < len(SCENARIOS[mode]) - 1:
            wait_observed(lambda: lines(trace) == expected, "native close veto and exact ordered callbacks")
            alive()  # the very same OS window must still exist
    if wait_exit() != 0:
        raise AssertionError(f"Consumer failed: {lines(trace)}")
    if lines(trace) != [*expected, "done"]:
        raise AssertionError(f"Incomplete close trace: expected {expected}, observed {lines(trace)}")
    return {"os_close_requests": len(SCENARIOS[mode]), "callbacks": expected[1:], "normal_exit": True}

def windows(exe, lib, report):
    from feature_module_witness import witness
    from isolated_win32 import TestDesktop
    import native_gui_probe as ng
    result = {}
    os.environ["RUNE_BRIDGE_LIB_PATH"] = str(lib)
    os.environ["PATH"] = str(lib.parent) + (os.pathsep + os.environ["PATH"] if os.environ.get("PATH") else "")
    os.environ["RUNE_CPU_FIRST"] = "only"
    with tempfile.TemporaryDirectory(prefix="own-close-",dir=report) as tmp, TestDesktop() as desktop:
        host = ng.WindowSystem(desktop)
        for mode in SCENARIOS:
            title = "Rune projection close: " + mode
            trace = Path(tmp) / (mode + ".trace")
            with ng.Demo(host,exe,title,Path(tmp)/mode,["--projection-close-window",mode,title,"--trace",str(trace)]) as app:
                app.start()
                receipt = witness(app.process.pid,lib)
                result[mode] = verify(mode,trace,lambda:app.post(ng.WM_CLOSE),
                      lambda predicate,label:ng.await_observed(label,predicate),
                      app.check_target, lambda:app.process.wait(10))
                result[mode].update(receipt, hwnd=int(app.hwnd))
    (report/"os-close-win64.json").write_text(json.dumps(result, indent=2)+"\n", encoding="utf-8")

def linux(exe,lib,report,scratch):
    from LinuxRibbonX11 import Window
    result = {}
    for mode in SCENARIOS:
        d=scratch/mode;d.mkdir()
        title = "Rune projection close: " + mode
        env={"LD_LIBRARY_PATH":str(lib.parent)+(os.pathsep+os.environ["LD_LIBRARY_PATH"] if os.environ.get("LD_LIBRARY_PATH") else "")}
        with Window(exe,["--projection-close-window",mode,title],title,lib,d,env=env) as app:
            def alive():
                if app.proc.poll() is not None or app.xid != app.window():
                    raise AssertionError("The original test-owned viewable window disappeared after a veto")
            result[mode]=verify(mode,app.trace,app.request_close,app.wait,alive,lambda:app.proc.wait(10))
            result[mode].update(pid=app.proc.pid, xid=int(app.xid), module=str(lib), source="/proc/pid/maps")
    (report/"os-close-linux64.json").write_text(json.dumps(result, indent=2)+"\n", encoding="utf-8")

if __name__=="__main__":
    usage="verify_projection_close_window.py COMPILED_CONTROLLER_TESTS LIBRARY REPORT_DIR"
    if os.name=="nt":
        if len(sys.argv)!=4: raise SystemExit(usage)
        windows(*(Path(arg).resolve(strict=True) for arg in sys.argv[1:]))
    else:
        from LinuxRibbonX11 import private_x11
        sys.exit(private_x11(__file__,3,linux,usage))
