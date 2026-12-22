"""Run release-DLL/real-Autopilot tests on a new private Windows desktop per suite."""
from __future__ import annotations
import argparse,subprocess,sys,uuid
from pathlib import Path
from stage import stage,root,here
ALL=("inputs","data","overlays","events","lower","pointer","grid","animation")
if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("bundle",type=Path,help="Directory containing the final RuneGuiDemo.exe, rune_bridge.dll and atlas-samples")
    p.add_argument("--source",type=Path,default=root,help="Exact source checkout under this repository (default: current repo)")
    p.add_argument("--profiles",nargs="+",choices=ALL,default=ALL)
    a=p.parse_args();label="features-"+uuid.uuid4().hex;stage(a.source.resolve(strict=True),label,here/"sites.json")
    for i,profile in enumerate(a.profiles):
        args=[sys.executable,"-B",str(here/"run_profile.py"),"--stage",label,"--bundle",str(a.bundle.resolve(strict=True)),"--plan",str(here/(profile+"_profile.json"))]
        if not i:args+=["--build"]
        subprocess.run(args,cwd=root,check=True)
