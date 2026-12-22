"""Exercise native Field Atlas (instrumented build) using the real Autopilot MCP on an inactive desktop."""

import argparse
import asyncio
import base64
import hashlib
import json
import shutil
import tempfile
import time
import uuid
from pathlib import Path

from autopilot_support import (
    APP,
    ROOT,
    TARGET,
    TestDesktop,
    WindowSystem,
    build,
    compiler_config,
    json_call,
)
from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client

TITLE = "Rune FMX - Field Atlas"


async def until(function, reason, timeout=8):
    until_ = time.monotonic() + timeout
    while time.monotonic() < until_:
        v = function()
        if v:
            return v
        await asyncio.sleep(0.035)
    raise AssertionError(reason)


async def run(build_first, bundle, config_path=None):
    config = compiler_config(config_path)
    args = config["args"]
    server = Path(args[args.index("--autopilot-exe") + 1])
    if build_first:
        await build(config, server.parents[2] / "Bridge")
    out = TARGET / "runs" / uuid.uuid4().hex
    out.mkdir(parents=True)
    exe = out / APP
    shutil.copyfile(TARGET / APP, exe)
    dll = out / "rune_bridge.dll"
    shutil.copyfile(bundle / "rune_bridge.dll", dll)
    samples = bundle / "atlas-samples"
    ev = {
        "ok": False,
        "transport": "Autopilot MCP on an inactive desktop",
        "steps": [],
        "sha256_dll": hashlib.sha256(dll.read_bytes()).hexdigest(),
    }
    print("Evidence:", out, flush=True)
    try:
        with TestDesktop() as desktop:
            child = desktop.spawn(exe, ["--atlas", str(samples)], out)
            try:
                sys = WindowSystem(desktop)
                await until(
                    lambda: any(t == TITLE for _, t in sys.windows(child.pid)),
                    "Native Atlas window did not appear.",
                    15,
                )
                await until(
                    lambda: (
                        Path(tempfile.gettempdir())
                        / "Autopilot/active"
                        / f"{child.pid}.pipe"
                    ).is_file(),
                    "No PID-specific Autopilot discovery.",
                )
                async with (
                    stdio_client(StdioServerParameters(command=str(server))) as (
                        reader,
                        writer,
                    ),
                    ClientSession(reader, writer) as client,
                ):
                    await client.initialize()
                    info = json_call(
                        await client.call_tool("attach", {"pid": child.pid})
                    )
                    assert any(t["pid"] == child.pid for t in info["targets"])

                    async def op(command, **args):
                        r = json_call(
                            await client.call_tool(
                                "call_method",
                                {
                                    "pid": child.pid,
                                    "name": "RuneFixture",
                                    "args": {"op": command} | args,
                                    "timeoutms": 3500,
                                },
                            )
                        )
                        result = r["result"]["result"]
                        assert result["pid"] == child.pid
                        return result

                    st = await op("state")
                    assert st["window_class"] == "RuneWindow"
                    dpi = st["dpi"]
                    hwnd = next(h for h, t in sys.windows(child.pid) if t == TITLE)
                    ev.update(pid=child.pid, dpi=dpi, desktop=desktop.name)
                    w, h = st["width_px"], st["height_px"]

                    def pixels(box):
                        f = sys.capture(hwnd, w, h)
                        return f.region(*(round(x * dpi / 96) for x in box))

                    async def paint(box, action, name):
                        prev = pixels(box)
                        await action

                        def differs():
                            data = pixels(box)
                            return sum(x != y for x, y in zip(prev, data)) > 70

                        await until(differs, "No painted change: " + name)
                        await asyncio.sleep(0.09)
                        ev["steps"].append(name)

                    async def click(n):
                        return await op("click", control="atlas" + n)

                    async def type_(s):
                        return await op("type", text=s)

                    async def filecmd(name, path):
                        await click("Path")
                        await type_(str(path))
                        await asyncio.sleep(0.18)
                        await click(name)

                    window_w = round(w * 96 / dpi)
                    window_h = round(h * 96 / dpi)
                    image = (196, 207, 285, 120)
                    ev["steps"].append("attach PID and inspect real Rune HWND")
                    await paint(
                        image, click("Row2"), "select Copper dunes changes picture"
                    )
                    await click("Title")
                    await paint(
                        (window_w - 196, 202, 163, 32),
                        type_(" " + chr(0x0416) + chr(0x5149)),
                        "Unicode title",
                    )
                    await paint(
                        (window_w - 211, 325, 42, 37),
                        click("Check"),
                        "checkbox toggles",
                    )
                    await paint(
                        (window_w - 206, 451, 180, 28),
                        click("Apply"),
                        "Apply updates collection progress",
                    )
                    source = samples / "polar.png"
                    await paint(
                        image,
                        filecmd("Import", source),
                        "import actual PNG into draft",
                    )
                    saved = out / ("trip-" + chr(0x03A9) + ".atlas.json")
                    await filecmd("Save", saved)
                    await until(saved.is_file, "No saved document")
                    data = json.loads(saved.read_text(encoding="utf-8-sig"))
                    card = data["cards"][1]
                    assert (
                        chr(0x0416) + chr(0x5149) in card["title"]
                        and card["key"] == "dunes"
                        and card["ready"] is True
                    ), card
                    assert (
                        base64.b64decode(card["png"], validate=True)
                        == source.read_bytes()
                    )
                    ev["steps"].append(
                        "Save As contains exact Unicode, key, ready flag and PNG"
                    )
                    await paint(image, click("New"), "New clears old picture")
                    await paint(image, filecmd("Open", saved), "Open saved atlas")
                    await paint(image, click("Row2"), "reopened illustration")
                    png = out / "proof.png"
                    await filecmd("Export", png)
                    await until(png.is_file, "Export did not write PNG")
                    assert png.read_bytes().startswith(b"\x89PNG\r\n\x1a\n")
                    ev["steps"].append("export real PNG")

                    async def wheel(target, direction):
                        # On an inactive desktop an OS mouse-leave can race a single
                        # posted notch. A short wheel burst still has to alter the
                        # observed viewport; no application command is retried.
                        for notch in range(3):
                            if notch:
                                await asyncio.sleep(0.06)
                            await op(
                                "wheel", control="atlas" + target, direction=direction
                            )

                    await paint(
                        (200, window_h - 51, 650, 40),
                        wheel("Ribbon", "down"),
                        "wheel horizontal study ribbon",
                    )
                    await paint(
                        (window_w - 202, 180, 185, 315),
                        wheel("Inspector", "down"),
                        "wheel vertical inspector",
                    )
                    await paint(
                        image, wheel("Board", "down"), "wheel down two-axis proof"
                    )
                    await paint(
                        image, wheel("Board", "right"), "wheel right two-axis proof"
                    )
                    await op("resize")
                    st = await op("state")
                    assert st["width_px"] < w and st["height_px"] < h
                    ev["steps"].append("resize native window")
                    await op("close")
                assert child.wait(10) == 0
                ev["steps"].append("clean close")
                ev["ok"] = True
            finally:
                if child.poll() is None:
                    child.kill()
                    child.wait(4)
                child.close()
    except Exception as e:
        ev["failure"] = str(e)
        raise
    finally:
        exe.unlink(missing_ok=True)
        dll.unlink(missing_ok=True)
        (out / "atlas-autopilot.json").write_text(
            json.dumps(ev, ensure_ascii=False, indent=2), encoding="utf-8"
        )
    print("PASS", len(ev["steps"]), "Atlas Autopilot checks")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--build", action="store_true")
    p.add_argument("--bundle", type=Path, default=ROOT / "build/win64")
    p.add_argument("--compiler-config", type=Path)
    options = p.parse_args()
    asyncio.run(
        run(options.build, options.bundle.resolve(strict=True), options.compiler_config)
    )
