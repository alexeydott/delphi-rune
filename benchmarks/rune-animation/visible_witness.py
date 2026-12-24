"""Supplementary *window-only* WGC raster witness. Never a timing trial/monitor capture.

Run with --capture-dll ABS and the normal run_animation.py run arguments:
--purpose witness --desktop visible --foreground. Actual foreground and occlusion
are recorded for every image. --require-focus fails closed if Windows denies it.
The normal benchmark never loads this observer; the app is never injected into.
"""

import argparse
import ctypes as C
import hashlib
import sys
import time
from pathlib import Path

import run_animation as app


def source_qpc(stamp_100ns, frequency):
    """Integer nearest conversion: QPC epoch, 100ns quantization, no inferred offset."""
    if stamp_100ns <= 0 or frequency <= 0:
        raise ValueError("invalid WGC/host clock")
    return (stamp_100ns * frequency + 5_000_000) // 10_000_000


class WindowPixels:
    def __init__(self, path, require_focus):
        if not path.is_absolute():
            raise ValueError("--capture-dll must be absolute")
        self.libpath = path.resolve(strict=True)
        self.libhash = hashlib.sha256(self.libpath.read_bytes()).hexdigest()
        self.lib = C.CDLL(str(self.libpath))
        # Reject similarly named legacy capture DLLs before invoking incompatible
        # calling signatures, which can corrupt memory in the witness process.
        try:
            version = self.lib.wgc_abi_version
        except AttributeError as exc:
            raise RuntimeError("capture DLL has no animation WGC ABI version; rebuild build-wgc.cmd") from exc
        version.argtypes = []
        version.restype = C.c_uint32
        if version() != 1:
            raise RuntimeError("incompatible animation WGC ABI version")
        self.require_focus = require_focus
        self.lib.wgc_start.argtypes = [C.c_void_p, C.c_uint32, C.POINTER(C.c_void_p)]
        self.lib.wgc_start.restype = C.c_int32
        self.lib.wgc_read.argtypes = [
            C.c_void_p,
            C.c_void_p,
            C.c_int,
            C.c_int,
            C.POINTER(C.c_int64),
            C.POINTER(C.c_int),
        ]
        self.lib.wgc_read.restype = C.c_int32
        self.lib.wgc_close.argtypes = [C.c_void_p]
        self.lib.wgc_close.restype = None
        self.handle = C.c_void_p()
        self.log = []
        self.pid = None
        self.last_good = None

    def close(self):
        if self.handle:
            self.lib.wgc_close(self.handle)
            self.handle = C.c_void_p()
        self.pid = None
        self.last_good = None

    def capture(self, w, win, min_source=0):
        from native_gui_probe import ClientFrame

        def gate():
            win.check()
            visible, focused = win.visibility(), win.focused()
            if visible["minimized"] or visible["sample_count"] != 9:
                raise RuntimeError(
                    "owned window minimized or nine-point probe unavailable"
                )
            if self.require_focus and not focused:
                raise RuntimeError("Windows did not grant foreground to our own HWND")
            return bool(focused), visible["samples_owned"]

        focused_before, unobscured_before = gate()
        width, height = win.size()
        if not self.handle:
            self.pid = win.p.pid
            rc = self.lib.wgc_start(win.h, self.pid, C.byref(self.handle))
            if rc:
                raise OSError(
                    f"WGC creation failed on owned HWND: HRESULT 0x{rc & 0xFFFFFFFF:08x}"
                )
        elif self.pid != win.p.pid:
            raise RuntimeError("stale capture handle across applications")
        buff = C.create_string_buffer(3 * width * height)
        stamp, fresh = C.c_int64(), C.c_int()
        begin = w.qpc()
        future = []
        precondition = []
        while True:
            rc = self.lib.wgc_read(
                self.handle, buff, width, height, C.byref(stamp), C.byref(fresh)
            )
            receipt = w.qpc()
            if rc and (rc & 0xFFFFFFFF) != 0x800700E8:
                raise OSError(f"WGC raster read failed: HRESULT 0x{rc & 0xFFFFFFFF:08x}")
            if not rc:
                source = source_qpc(stamp.value, w.F)
                if min_source <= source <= receipt + 2:
                    break
                # A compositor surface may carry a predicted presentation time.
                # Discard this observation until its unmodified QPC is no longer
                # in the future. Never relabel it with the receipt clock.
                if source > receipt + 2:
                    future.append([source, receipt])
                else:
                    precondition.append([source, receipt])
            if (receipt - begin) / w.F > 2:
                raise TimeoutError("no WGC frame meeting the causal source timestamp")
            time.sleep(0.003)
        focused_after, unobscured_after = gate()
        rejected = None
        if self.last_good is not None and source < self.last_good[0]:
            # Compositor pools can deliver a late surface. Reject pixels *and* stamp;
            # never pair a new image and old time (or count the retained buffer as Drawn).
            rejected = source
            source, raw_stamp, pixels = self.last_good
            fresh_flag = False
        elif self.last_good is not None and source == self.last_good[0]:
            source, raw_stamp, pixels = self.last_good
            fresh_flag = False
        else:
            raw_stamp = stamp.value
            pixels = buff.raw
            fresh_flag = bool(fresh.value) or any(tick == source for tick, _ in future)
            self.last_good = (source, raw_stamp, pixels)
        self.log.append(
            {
                "pid": self.pid,
                "hwnd": int(getattr(win.h, "value", win.h)),
                "sample": len(self.log),
                "width": width,
                "height": height,
                "source_tick": source,
                "source_time_100ns": raw_stamp,
                "new_frame_obtained": fresh_flag,
                "rejected_late_source_tick": rejected,
                "rejected_future_samples": future,
                "rejected_precondition_samples": precondition,
                "read_begin": begin,
                "read_end": receipt,
                "capture_age_ms": 1000 * (receipt - source) / w.F,
                "foreground_before": focused_before,
                "foreground_after": focused_after,
                "unobscured_before": unobscured_before,
                "unobscured_after": unobscured_after,
                "unobscured_samples": min(unobscured_before, unobscured_after),
                "probe_count": 9,
                "sample_count": 9,
            }
        )
        # If WGC repeats an unchanged surface, keep the exact original source timestamp and pixels.
        return source, source, ClientFrame(width, height, pixels)

    def evidence(self):
        return {
            "source": "Windows Graphics Capture: CreateForWindow(our validated HWND+PID); no monitor",
            "clock": "Direct3D11CaptureFrame.SystemRelativeTime (absolute QPC, units 100ns)",
            "capture_dll": str(self.libpath),
            "sha256": self.libhash,
            "capture_source_sha256": {
                n: hashlib.sha256((Path(__file__).parent / n).read_bytes()).hexdigest()
                for n in ("visible_witness.py", "window_capture.cpp")
            },
            "required_foreground": self.require_focus,
            "samples": self.log,
            "note": "Window-only compositor images; a repeated buffer is not another completed frame.",
        }


def main(argv=None):
    """Compatibility entrypoint: the common runner now owns observer lifetime and flushes before offline replay."""
    wrapper = argparse.ArgumentParser(add_help=False)
    wrapper.add_argument("--capture-dll", type=Path, required=True)
    wrapper.add_argument(
        "--require-focus", action="store_true", help="foreground is now always required"
    )
    opts, rest = wrapper.parse_known_args(argv)
    if "run" not in rest:
        wrapper.error("use run --purpose witness --desktop visible --foreground")
    old = sys.argv
    try:
        sys.argv = [
            __file__,
            *rest,
            "--capture-dll",
            str(opts.capture_dll),
            *(["--require-focus"] if opts.require_focus else []),
        ]
        return app.main()
    finally:
        sys.argv = old


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
