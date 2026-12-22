"""Verify Controls and the adaptive FMX layout on a Rune HWND through Autopilot MCP."""

import argparse
import asyncio
import base64
import hashlib
import json
import shutil
import tempfile
import uuid
from pathlib import Path
from types import SimpleNamespace

from atlas import TITLE, until
from autopilot_support import (
    APP,
    ROOT,
    TARGET,
    PaintObserver,
    TestDesktop,
    WindowSystem,
    build,
    check,
    compiler_config,
    json_call,
)
from gallery_adaptive_native import verify_geometry
from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client

ATLAS_MARKER = (203, 31, 80, 2)
GALLERY_MARKER = (310, 31, 91, 2)
LAYOUT_MARKER = (430, 31, 80, 2)
ATLAS_IMAGE = (196, 207, 284, 121)
GALLERY_IMAGE = (181, 285, 116, 55)
CAPTION = (178, 360, 127, 17)
PROGRESS = (150, 255, 75, 8)
UNICODE_DRAFT = " " + chr(0x0416) + chr(0x5149)


async def run(build_first: bool, bundle: Path, config_path: Path | None = None) -> None:
    config = compiler_config(config_path)
    args = config["args"]
    server = Path(args[args.index("--autopilot-exe") + 1])
    if build_first:
        await build(config, server.parents[2] / "Bridge")
    out = TARGET / "runs" / ("gallery-" + uuid.uuid4().hex)
    out.mkdir(parents=True)
    exe, dll = out / APP, out / "rune_bridge.dll"
    shutil.copyfile(TARGET / APP, exe)
    shutil.copyfile(bundle / dll.name, dll)
    samples = bundle / "atlas-samples"
    evidence = {
        "ok": False,
        "transport": "Autopilot MCP on an inactive desktop",
        "sha256_dll": hashlib.sha256(dll.read_bytes()).hexdigest(),
        "steps": [],
    }
    print("Evidence:", out, flush=True)

    def done(name):
        evidence["steps"].append(name)
        print(name, flush=True)

    try:
        with TestDesktop() as desktop:
            child = desktop.spawn(exe, ["--atlas", str(samples)], out)
            try:
                pipe = (
                    Path(tempfile.gettempdir())
                    / "Autopilot/active"
                    / f"{child.pid}.pipe"
                )
                win = WindowSystem(desktop)
                await until(
                    lambda: any(t == TITLE for _, t in win.windows(child.pid)),
                    "No native Rune window.",
                    15,
                )
                await until(pipe.is_file, "No PID-scoped Autopilot discovery.", 15)
                async with (
                    stdio_client(StdioServerParameters(command=str(server))) as (
                        reader,
                        writer,
                    ),
                    ClientSession(reader, writer) as client,
                ):
                    await client.initialize()
                    attached = json_call(
                        await client.call_tool("attach", {"pid": child.pid})
                    )
                    check(
                        any(t["pid"] == child.pid for t in attached["targets"]),
                        "Attached wrong PID.",
                    )

                    async def op(command, **args):
                        frame = json_call(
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
                        check(
                            frame.get("ok") is True,
                            f"Autopilot rejected {command}: {frame}",
                        )
                        info = frame["result"]["result"]
                        check(info["pid"] == child.pid, "Unexpected test window PID.")
                        return info

                    async def click(control):
                        return await op("click", control=control)

                    async def wheel(control, direction):
                        return await op("wheel", control=control, direction=direction)

                    start = await op("state")
                    check(
                        start["window_class"] == "RuneWindow",
                        "Expected the production renderer.",
                    )
                    evidence.update(
                        pid=child.pid, desktop=desktop.name, initial_window=start
                    )
                    view = PaintObserver(desktop, child, start, title=TITLE)

                    async def paint(label, box, action):
                        before = await view.stable(box)
                        await action()
                        await view.stable(box, before=before)
                        done(label)

                    def turquoise(marker):
                        frame = view.capture()
                        x, y, w, h = marker
                        r, g, b = frame.pixel(
                            round((x + w / 2) * view.dpi / 96),
                            round((y + h / 2) * view.dpi / 96),
                        )
                        return g > 155 and g > r + 30 and b > 140

                    await view.stable(ATLAS_IMAGE)
                    view.capture().save(out / "atlas-start.png")
                    check(
                        turquoise(ATLAS_MARKER) and not turquoise(GALLERY_MARKER),
                        "Atlas should be selected on startup.",
                    )
                    done("Atlas starts selected with its own view")
                    await click("tabAtlas")
                    await asyncio.sleep(0.10)

                    async def tab_to_gallery():
                        await op("key", key="tab")
                        await asyncio.sleep(0.12)
                        await op("key", key="enter")

                    await paint(
                        "Tab and Enter open the Controls tab",
                        GALLERY_MARKER,
                        tab_to_gallery,
                    )
                    check(
                        turquoise(GALLERY_MARKER) and not turquoise(ATLAS_MARKER),
                        "Wrong active indicator.",
                    )
                    await view.stable(GALLERY_IMAGE)
                    view.capture().save(out / "gallery-default.png")
                    await click("galleryEdit")
                    await paint(
                        "Unicode entry in gallery edit",
                        (42, 149, 160, 20),
                        lambda: op("type", text=UNICODE_DRAFT.strip()),
                    )
                    await paint(
                        "button applies separate preview caption",
                        CAPTION,
                        lambda: click("galleryApply"),
                    )
                    await paint(
                        "checkbox fills progress",
                        PROGRESS,
                        lambda: click("galleryCheck"),
                    )
                    await paint(
                        "list selection swaps real PNG",
                        GALLERY_IMAGE,
                        lambda: click("galleryDunes"),
                    )
                    selected_png = await view.stable(GALLERY_IMAGE)
                    selected_caption = await view.stable(CAPTION)
                    gallery_progress = await view.stable(PROGRESS)
                    await click("galleryLocked")
                    await click("galleryDisabled")
                    check(
                        await view.stable(GALLERY_IMAGE) == selected_png
                        and await view.stable(CAPTION) == selected_caption,
                        "Disabled examples changed the selected image or caption.",
                    )
                    done("disabled button and row do not act")

                    await paint(
                        "horizontal viewport scrolls",
                        (353, 194, 340, 39),
                        lambda: wheel("galleryX", "down"),
                    )
                    await paint(
                        "vertical viewport scrolls",
                        (350, 278, 96, 95),
                        lambda: wheel("galleryY", "down"),
                    )
                    await paint(
                        "2D viewport scrolls down",
                        (478, 278, 277, 95),
                        lambda: wheel("galleryXY", "down"),
                    )
                    await paint(
                        "2D viewport scrolls right",
                        (478, 278, 277, 95),
                        lambda: wheel("galleryXY", "right"),
                    )

                    scroll_boxes = [
                        (353, 194, 340, 39),
                        (350, 278, 96, 95),
                        (478, 278, 277, 95),
                    ]
                    scrolled = [await view.stable(box) for box in scroll_boxes]
                    await paint(
                        "pointer returns to Atlas",
                        ATLAS_MARKER,
                        lambda: click("tabAtlas"),
                    )
                    await paint(
                        "pick second Atlas card",
                        ATLAS_IMAGE,
                        lambda: click("atlasRow2"),
                    )
                    await click("atlasTitle")
                    await op("type", text=UNICODE_DRAFT)
                    dest = out / ("tab-" + chr(0x03A9) + ".atlas.json")
                    await click("atlasPath")
                    await op("type", text=str(dest))
                    await paint(
                        "Atlas draft can stay pending while opening Controls",
                        GALLERY_MARKER,
                        lambda: click("tabGallery"),
                    )
                    check(
                        await view.stable(GALLERY_IMAGE) == selected_png,
                        "Gallery did not keep its selection.",
                    )
                    check(
                        await view.stable(PROGRESS) == gallery_progress,
                        "Gallery progress was reset.",
                    )
                    done("Gallery retained its image and progress after tab switching")
                    for box, expected_scroll in zip(
                        scroll_boxes, scrolled, strict=True
                    ):
                        check(
                            await view.stable(box) == expected_scroll,
                            f"Scroll viewport reset at {box}.",
                        )
                    done(
                        "all three gallery viewports restore their scrolled pixels after switching back"
                    )
                    await paint(
                        "return without resetting Atlas",
                        ATLAS_MARKER,
                        lambda: click("tabAtlas"),
                    )
                    await click("atlasSave")
                    await until(
                        dest.is_file,
                        "Saved path was not retained across the two switches.",
                    )
                    cards = json.loads(dest.read_text(encoding="utf-8-sig"))["cards"]
                    check(
                        cards[1]["title"] == "Copper dunes" + UNICODE_DRAFT,
                        "Atlas Unicode draft or card selection was lost.",
                    )
                    check(
                        cards[1]["ready"] is False,
                        "Gallery toggle modified an Atlas card.",
                    )
                    check(
                        base64.b64decode(cards[1]["png"], validate=True)
                        == (samples / "dunes.png").read_bytes(),
                        "Gallery changed Atlas PNG.",
                    )
                    done(
                        "saved document keeps Unicode, selected card, path, original PNG and checkbox independently"
                    )

                    await paint(
                        "reopen gallery for minimum-size test",
                        GALLERY_MARKER,
                        lambda: click("tabGallery"),
                    )

                    async def drag(target):
                        await op("drag", phase="down", target="source")
                        await asyncio.sleep(0.10)
                        await op("drag", phase="move", target="mid")
                        await asyncio.sleep(0.10)
                        await op("drag", phase="move", target=target)

                    def gold(x, y):
                        f = view.capture()
                        rgb = f.pixel(
                            round(x * view.dpi / 96), round(y * view.dpi / 96)
                        )
                        return all(
                            abs(a - b) <= 4
                            for a, b in zip(rgb, (255, 202, 112), strict=True)
                        )

                    await drag("A")
                    await op("drag", phase="up", target="A")
                    await until(
                        lambda: gold(292, 489), "Autopilot did not place the card in A."
                    )
                    done(
                        "mouse down, motion and release place the card by Autopilot MCP"
                    )
                    await drag("B")
                    await op("key", key="escape")
                    await asyncio.sleep(0.16)
                    await op("drag", phase="up", target="B")
                    await asyncio.sleep(0.22)
                    check(
                        gold(292, 489) and not gold(438, 489),
                        "Esc allowed a late drop.",
                    )
                    done("Autopilot Esc cancels the gesture without moving the card")
                    await click("galleryDragReset")
                    await until(
                        lambda: not gold(292, 489), "Reset did not clear the zone."
                    )
                    done("Autopilot reset clears placement")
                    new = await op("resize_min")
                    check(
                        (
                            round(new["width_px"] * 96 / new["dpi"]),
                            round(new["height_px"] * 96 / new["dpi"]),
                        )
                        == (640, 420),
                        f"Wrong client size {new}",
                    )
                    view.set_geometry(new)
                    await view.stable(GALLERY_IMAGE)
                    check(
                        turquoise(GALLERY_MARKER),
                        "Gallery marker was clipped on resize.",
                    )
                    view.capture().save(out / "gallery-minimum.png")
                    await paint(
                        "interactive list after actual resize",
                        GALLERY_IMAGE,
                        lambda: click("galleryTide"),
                    )
                    await paint(
                        "Autopilot opens Layout at the minimum client size",
                        LAYOUT_MARKER,
                        lambda: click("tabLayout"),
                    )
                    layout_paints = {}
                    evidence["layout_paints"] = layout_paints

                    def physical(x, y):
                        return round(x * view.dpi / 96), round(y * view.dpi / 96)

                    def logical_size():
                        return (
                            round(view.width * 96 / view.dpi),
                            round(view.height * 96 / view.dpi),
                        )

                    observer = SimpleNamespace(
                        d=SimpleNamespace(
                            physical=physical,
                            frame=view.capture,
                            logical_size=logical_size,
                        ),
                        out=out,
                        pix=lambda frame, x, y: frame.pixel(*physical(x, y)),
                    )
                    alternate = False
                    layout_steps = (
                        ("layout-minimum", (640, 420), None),
                        ("layout-expanded", (1120, 700), "resize_layout_large"),
                        ("layout-reference", (940, 640), "resize_layout_reference"),
                    )
                    for tag, size, operation in layout_steps:
                        if operation:
                            view.set_geometry(await op(operation))
                        check(
                            logical_size() == size,
                            f"Bad client geometry: {logical_size()}",
                        )
                        layout_paints[tag] = verify_geometry(
                            observer, tag, size, alternate
                        )
                        done(
                            f"{tag}: actual paints agree with Align, Anchors and readable text"
                        )
                        if tag != "layout-reference":
                            await paint(
                                f"{tag}: Autopilot clicks the relocated anchor button",
                                (160, 189, 180, 17),
                                lambda: click("layoutAccent"),
                            )
                            alternate = not alternate
                            clicked = tag + "-button"
                            layout_paints[clicked] = verify_geometry(
                                observer, clicked, size, alternate
                            )
                    await paint(
                        "return to Controls after adaptive layout checks",
                        GALLERY_MARKER,
                        lambda: click("tabGallery"),
                    )
                    await op("close")

                check(
                    child.wait(10) == 0,
                    "Clean Gallery close should return exit code zero.",
                )
                done(
                    "closed real window from gallery without uncommitted Atlas changes"
                )
                evidence["ok"] = True
            finally:
                if child.poll() is None:
                    child.kill()
                    child.wait(4)
                child.close()
    except Exception as exc:
        evidence["failure"] = str(exc)
        raise
    finally:
        exe.unlink(missing_ok=True)
        dll.unlink(missing_ok=True)
        (out / "gallery-autopilot.json").write_text(
            json.dumps(evidence, ensure_ascii=False, indent=2), encoding="utf-8"
        )
    print("PASS", len(evidence["steps"]), "gallery Autopilot checks")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build", action="store_true")
    parser.add_argument("--bundle", type=Path, default=ROOT / "build/win64")
    parser.add_argument("--compiler-config", type=Path)
    selected = parser.parse_args()
    asyncio.run(
        run(
            selected.build,
            selected.bundle.resolve(strict=True),
            selected.compiler_config,
        )
    )
