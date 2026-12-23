"""Shared path, DLL and PID-scoped Autopilot options for the real Win64 controller probes."""
import argparse
import os
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tests" / "acceptance" / "autopilot"))
# These are common Win32 private-desktop primitives; they do not look up arbitrary desktop windows.
from hybrid_fmx import (Windows, TestDesktop, await_observed, ClientSession, stdio_client,
                        StdioServerParameters, json_call, artifact, GuiThreadInfo)


def parse_args(description, *, autopilot=True, configure=None):
    p = argparse.ArgumentParser(description=description)
    p.add_argument("--exe", required=True, type=Path, help="the compiled probe or consumer being verified")
    default_lib = os.environ.get("RUNE_BRIDGE_LIB_PATH")
    p.add_argument("--lib", required=not default_lib, default=default_lib, type=Path,
                   help="exact SDK DLL (or RUNE_BRIDGE_LIB_PATH)")
    p.add_argument("--out", required=True, type=Path, help="new, empty receipt directory")
    if autopilot:
        env_tool = os.environ.get("AUTOPILOT_MCP")
        p.add_argument("--autopilot", type=Path, required=not env_tool, default=env_tool,
                       help="installed Autopilot.Mcp.exe (or AUTOPILOT_MCP)")
    if configure is not None:
        configure(p)
    a = p.parse_args()
    a.exe = a.exe.resolve(strict=True)
    a.lib = a.lib.resolve(strict=True)
    if autopilot:
        a.autopilot = a.autopilot.resolve(strict=True)
    a.out = a.out.resolve()
    a.out.mkdir(parents=True, exist_ok=False)
    return a
