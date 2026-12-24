"""Build the private VCL GUI fixture with the configured Delphi compiler MCP."""
import argparse
import asyncio
import json
import os
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
sys.path.insert(0, str(ROOT / "tests/acceptance/autopilot"))
from autopilot_support import (ClientSession, StdioServerParameters, compiler_config,
                               json_call, stdio_client)


async def build(args):
    out = ROOT / ".tmp/mvvm-debt/gui/win64"
    (out / "dcu").mkdir(parents=True, exist_ok=True)
    cfg = compiler_config(args.compiler_config)
    env = dict(os.environ, **cfg.get("env", {}))
    env["AUTOPILOT_BRIDGE"] = str(args.bridge.resolve(strict=True))
    server = StdioServerParameters(command=cfg["command"], args=cfg["args"], env=env)
    async with stdio_client(server) as (rd, wr), ClientSession(rd, wr) as client:
        await client.initialize()
        info = json_call(await client.call_tool("toolchain_info", {}))
        if info["ide_version"] != "23.0":
            raise RuntimeError("RAD Studio 23.0 is required")
        report = json_call(await client.call_tool("build", {
            "project": str(HERE / "RuneMvvmDebtGuiVcl.dproj"), "config": "Release",
            "platform": "Win64", "timeout": 120,
        }))
        if not report.get("success") or report.get("exit_code") != 0:
            raise RuntimeError(str(report.get("diagnostics", report))[:5000])
        print(json.dumps(dict(compiler=info["delphi_root"], diagnostics=report["diagnostics"],
                              exe=str((out / "RuneMvvmDebtGuiVcl.exe").resolve(strict=True)))))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bridge", required=True, type=Path,
                        help="Autopilot Source/Bridge directory")
    parser.add_argument("--compiler-config", type=Path)
    asyncio.run(build(parser.parse_args()))
