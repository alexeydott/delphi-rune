"""The PID-scoped Autopilot build and observation helpers for Field Atlas."""

from __future__ import annotations

import asyncio
import json
import os
import sys
import time
from pathlib import Path

from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from isolated_win32 import TestDesktop
from native_gui_probe import WindowSystem

ROOT = HERE.parents[2]
TARGET = ROOT / "target/autopilot"
APP = "RuneAutopilotDemo.exe"

__all__ = [
    "APP",
    "ROOT",
    "TARGET",
    "PaintObserver",
    "TestDesktop",
    "WindowSystem",
    "build",
    "check",
    "compiler_config",
    "json_call",
]


def check(ok, error):
    if not ok:
        raise RuntimeError(error)


def json_call(response):
    payload = response.model_dump(by_alias=True)
    lines = [b["text"] for b in payload["content"] if b["type"] == "text"]
    if payload.get("isError") or len(lines) != 1:
        raise RuntimeError(f"MCP failure: {str(lines)[:1000]}")
    value = json.loads(lines[0])
    if not isinstance(value, dict) or value.get("error") or value.get("stoppedReason"):
        raise RuntimeError(f"MCP failure: {str(value)[:1000]}")
    return value


def compiler_config(override):
    if override is not None:
        return json.loads(override.read_text(encoding="utf-8-sig"))["mcpServers"][
            "delphi-compiler-mcp"
        ]
    root = Path(os.environ["LOCALAPPDATA"]) / "delphi-compiler-mcp"
    active = json.loads(
        (root / "active-installation.json").read_text(encoding="utf-8-sig")
    )
    expected = os.path.normcase(os.path.normpath(active["delphi_root"]))
    candidates = []
    for path in (root / "installations").glob("*/mcp_config.json"):
        conf = json.loads(path.read_text(encoding="utf-8-sig"))["mcpServers"].get(
            "delphi-compiler-mcp"
        )
        if conf and "--delphi-path" in conf["args"]:
            args = conf["args"]
            if (
                os.path.normcase(
                    os.path.normpath(args[args.index("--delphi-path") + 1])
                )
                == expected
            ):
                candidates.append(conf)
    check(
        len(candidates) == 1,
        "The active Delphi MCP profile is ambiguous; pass --compiler-config.",
    )
    return candidates[0]


async def build(conf, bridge):
    params = StdioServerParameters(
        command=conf["command"],
        args=conf["args"],
        env=dict(os.environ) | conf.get("env", {}) | {"AUTOPILOT_BRIDGE": str(bridge)},
    )
    (TARGET / "dcu").mkdir(parents=True, exist_ok=True)
    async with (
        stdio_client(params) as (reader, writer),
        ClientSession(reader, writer) as client,
    ):
        await client.initialize()
        info = json_call(await client.call_tool("toolchain_info", {}))
        check(
            info["ide_version"] == "23.0",
            "This acceptance run targets RAD Studio 23.0.",
        )
        platforms = json_call(await client.call_tool("list_build_platforms", {}))[
            "platforms"
        ]
        check(
            any(x["platform"] == "Win64" and x["available"] for x in platforms),
            "Win64 RTL/compiler missing.",
        )
        result = json_call(
            await client.call_tool(
                "build",
                {
                    "project": str(HERE / "RuneAutopilotDemo.dproj"),
                    "platform": "Win64",
                    "config": "Debug",
                    "timeout": 120,
                },
            )
        )
        check(
            result.get("success") is True and result.get("exit_code") == 0,
            str(result.get("diagnostics", result))[:3000],
        )
        return {
            "compiler": info["delphi_root"],
            "diagnostics": result.get("diagnostics", []),
        }


class PaintObserver:
    """Read only the private child's client pixels; every mutation still goes through MCP."""

    def __init__(self, desktop, child, initial, title):
        self.win, self.child = WindowSystem(desktop), child
        self.title = title
        self.set_geometry(initial)

    def capture(self):
        wins = [
            h for h, title in self.win.windows(self.child.pid) if title == self.title
        ]
        check(
            len(wins) == 1,
            "Expected exactly one Rune window with the fixture title in this PID.",
        )
        return self.win.capture(wins[0], self.width, self.height)

    def set_geometry(self, state):
        self.width, self.height, self.dpi = (
            state["width_px"],
            state["height_px"],
            state["dpi"],
        )

    async def stable(self, box, before=None):
        # A PostMessage acknowledgement is NOT an application-side outcome.
        # Wait for the intended region to change, then persist across frames.
        limit = time.monotonic() + 6
        last, since = None, 0
        while time.monotonic() < limit and self.child.poll() is None:
            f = self.capture()
            if f.is_nonblank():
                cur = f.region(*(round(v * self.dpi / 96) for v in box))
                different = (
                    before is None
                    or sum(
                        before[i : i + 3] != cur[i : i + 3]
                        for i in range(0, len(cur), 3)
                    )
                    > 32
                )
                if different:
                    now = time.monotonic()
                    if cur == last and now - since >= 0.06:
                        return cur
                    if cur != last:
                        last, since = cur, now
            await asyncio.sleep(0.035)
        raise AssertionError(f"Rune did not paint the expected change at {box}.")
