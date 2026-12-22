"""Check only the modules of the identified, test-owned Win64 process. No process memory reads."""
import ctypes as C, ctypes.wintypes as W,hashlib,os,time
from pathlib import Path
if os.name!="nt": raise ImportError("Win64 module witness")
class MODULEENTRY32W(C.Structure):
    _fields_=[("dwSize",W.DWORD),("th32ModuleID",W.DWORD),("th32ProcessID",W.DWORD),("GlblcntUsage",W.DWORD),("ProccntUsage",W.DWORD),("modBaseAddr",C.c_void_p),("modBaseSize",W.DWORD),("hModule",W.HMODULE),("szModule",W.WCHAR*256),("szExePath",W.WCHAR*260)]
k=C.WinDLL("kernel32",use_last_error=True)
snapshot=k.CreateToolhelp32Snapshot;snapshot.argtypes=[W.DWORD,W.DWORD];snapshot.restype=W.HANDLE
first=k.Module32FirstW;first.argtypes=[W.HANDLE,C.POINTER(MODULEENTRY32W)];first.restype=W.BOOL
next_=k.Module32NextW;next_.argtypes=first.argtypes;next_.restype=W.BOOL
close=k.CloseHandle;close.argtypes=[W.HANDLE];close.restype=W.BOOL
def witness(pid,expected):
    """Call only for the child this test just spawned. Validate path, not just basename/hash."""
    pid=int(pid);expected=Path(expected).resolve(strict=True)
    if pid<=0 or expected.name.casefold()!="rune_bridge.dll":raise ValueError("Invalid expected Rune child/module")
    h=C.c_void_p(-1).value
    for _ in range(8):
        h=snapshot(0x00000008|0x00000010,pid)
        if h!=C.c_void_p(-1).value: break
        if C.get_last_error()!=24:raise C.WinError(C.get_last_error())
        time.sleep(.025)
    else: raise C.WinError(C.get_last_error())
    try:
        m=MODULEENTRY32W();m.dwSize=C.sizeof(m);ok=first(h,C.byref(m));found=[]
        while ok:
            if m.th32ProcessID!=pid:raise OSError("Foreign process record in scoped module witness")
            if m.szModule.casefold()=="rune_bridge.dll":found.append(Path(m.szExePath).resolve(strict=True))
            ok=next_(h,C.byref(m))
        if C.get_last_error()!=18:raise C.WinError(C.get_last_error())
        if len(found)!=1 or not found[0].samefile(expected):
            raise OSError(f"Wrong packaged bridge loaded by PID {pid}: {found}; expected {expected}")
        with found[0].open("rb") as f:sha=hashlib.file_digest(f,"sha256").hexdigest()
        return {"pid":pid,"module":str(found[0]),"sha256":sha,"source":"CreateToolhelp32Snapshot(Module32FirstW/NextW)"}
    finally:close(h)
