"""Focused real Win64 readiness checks for VCL/FMX, independent of pointer/input tests."""
import asyncio
import json
import os
import time
from binding_probe_support import (
    Windows, TestDesktop, await_observed, ClientSession, stdio_client,
    StdioServerParameters, json_call, artifact, parse_args,
)

async def run(opts):
    fw = opts.toolkit
    os.environ["RUNE_BRIDGE_LIB_PATH"] = str(opts.lib)
    evidence = {"exe": artifact(opts.exe), "lib": artifact(opts.lib), "toolkit": fw, "private_desktop": True}
    with TestDesktop() as desktop:
        app = desktop.spawn(opts.exe, [], opts.exe.parent)
        try:
            win = Windows(desktop, app.pid)
            ah = await_observed("Alpha form", lambda: next(
                (h for h, t in win.sys.windows(app.pid) if t == f"Controller {fw.upper()} Alpha"), None), 15)
            async with stdio_client(StdioServerParameters(command=str(opts.autopilot))) as (rd, wr):
                async with ClientSession(rd, wr) as m:
                    await m.initialize()
                    async def op(cmd, **args):
                        x = json_call(await m.call_tool(cmd, dict(pid=app.pid, **args)))
                        assert x.get("ok", True), x
                        return x.get("result", x)
                    async def state():
                        v = (await op("read_property", path="AlphaForm", propName="State"))["value"]
                        return dict(k.split("=", 1) for k in v.split(";"))
                    async def button(name):
                        await op("click", path=f"AlphaForm.{name}")
                    async def wait(predicate, phase):
                        until = time.monotonic() + 12
                        while time.monotonic() < until:
                            x = await state()
                            if predicate(x):
                                evidence[phase] = {k: x[k] for k in (
                                    "drawn", "frames", "currentSurfaceDrawn", "serial", "sid", "gen")}
                                return x
                            await asyncio.sleep(.05)
                        raise AssertionError((phase, x))
                    ready = lambda x: x["currentSurfaceDrawn"] == "True"
                    first = await wait(ready, "initial")
                    assert 0 < int(first["drawn"]) <= int(first["frames"])
                    await button("Recreate")
                    recreated = await wait(lambda x: ready(x) and int(x["gen"]) > int(first["gen"])
                                     and int(x["drawn"]) > int(first["drawn"]), "recreated")
                    assert recreated["serial"] == first["serial"] and recreated["sid"] == first["sid"]
                    win.show(ah, 0)
                    hidden = await wait(lambda x: not ready(x) and x["timer"] == "False", "hidden")
                    await asyncio.sleep(.4)
                    z = await state()
                    assert not ready(z) and z["drawn"] == hidden["drawn"]
                    win.show(ah, 5)
                    restored = await wait(lambda x: ready(x) and int(x["drawn"]) > int(hidden["drawn"]), "restored")
                    await button("Detach")
                    retired = await wait(lambda x: not ready(x) and x["lease"] == "False", "detached")
                    assert int(retired["drawn"]) >= int(restored["drawn"]) and retired["sid"] == "0"
                    await button("Rebind")
                    rebound = await wait(lambda x: ready(x) and int(x["drawn"]) > int(retired["drawn"]), "rebound")
                    assert int(rebound["serial"]) > int(retired["serial"])
                    await button("FreeController")
                    await wait(lambda x: not ready(x) and x["sid"] == "0", "owner_destroyed")
                    await button("ReplaceController")
                    new = await wait(lambda x: ready(x) and int(x["serial"]) > int(rebound["serial"])
                                and int(x["drawn"]) > int(rebound["drawn"]), "replacement")
                    assert new["lease"] == "True"
                    win.sys.post(ah, 0x10, 0, 0)
            assert app.wait(12) == 0
            evidence["normal_exit"] = True
        finally:
            if app.poll() is None:
                app.kill()
            app.close()
    (opts.out / "surface-readiness.json").write_text(json.dumps(evidence, indent=2), encoding="utf-8")
    print("PASS:", fw, "current-surface readiness, recreate, visibility and attachment lifecycle")
if __name__ == "__main__":
    asyncio.run(run(parse_args(__doc__, configure=lambda p:
        p.add_argument("--toolkit", choices=("vcl", "fmx"), required=True))))
