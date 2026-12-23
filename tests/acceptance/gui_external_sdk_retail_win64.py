"""Focused retail paths for the final Pascal SDK consumer, not a media suite rerun."""
from dataclasses import asdict
from pathlib import Path
import time

import gui_atlas_ribbon_win64 as atlas
import gui_controls_wave5_win64 as retail
import native_gui_probe as ng
from atlas_content_theme_win64 import box_in_client
from gui_controls_wave4_win64 import Lab
from observatory_pixels import fit_video, picture
from visual_probe import require


def final_paths(g, rec):
    rec["scenario"]="SDK final retail: File cancel, actual Expedition link, Observatory start and stop"
    assets=Path(g.d.process.args[0]).resolve(strict=True).with_name("atlas-samples")
    atlas.retail_smoke(g,rec,assets)
    rec["real_expedition_sheet"]=g.sheet("TabFieldLab")
    link=g.one("real authored Expedition guide",ident="labLink",kinds=retail.SHOWN_LINK,
               name="Team checklist",enabled=True)
    view=box_in_client(g.d,Lab.viewport(g))
    tx,ty,tr,tb=box_in_client(g.d,link)
    require(view[0]<=(tx+tr)//2<view[2] and view[1]<=(ty+tb)//2<view[3],
            "actual Expedition guide is clipped outside its worksheet")
    a=len(g.events())
    g.click(link)
    rec["expedition_owner_callback"]=g.widget_event(a,"labLink","activate",retail.APP)
    rec["expedition_owner_feedback"]=Lab.outcome(g,"Checklist: check the map, check the kit, then assign a contact.")
    media_smoke(g,rec)


def media_smoke(g,rec):
    rec.setdefault("scenario","SDK final retail: focused native Observatory start/stop")
    rec["real_observatory_sheet"]=g.enter()
    g.within("obsMedia",where=lambda r:(r["id"] or "").endswith("-"+'obsMedia'.encode().hex()))
    first=len(g.events())
    idle=g.media_clock("Stopped")
    time.sleep(.34)
    require(idle["position_s"]==0 and g.media_clock("Stopped")==idle and not any(
        e.get("id")=="obsMedia" and e.get("action") in ("play","seek") for e in g.events()[first:]),
        "new Observatory autoplayed")
    rec["idle_clock"]=idle
    node=g.one("live native video slot",where=lambda r:atlas.body_id(r,"obsMedia") and
               (r["id"] or "").endswith("-viewer:primary-media"))
    x,y,r,b=fit_video(box_in_client(g.d,node))
    a=len(g.events())
    g.click(g.media_control("Play","Play",enabled=True))

    def observe():
        f=g.d.visible_frame()
        if f is None: return None
        for dx,dy in [(0,0),(1,1),(0,1),(1,0),(-1,0),(0,-1),(-1,-1),(-1,1),(1,-1)]:
            try: obs=picture(f.rgb,f.width,f.height,(x+dx,y+dy,r+dx,b+dy),already_fitted=True)
            except AssertionError: continue
            if obs.phase=="blue": return f,obs
        return None

    actual,blue=ng.await_observed("real source-bound blue paint after Play",observe,4)
    actual.save(g.d.evidence/"retail-starts-real-blue.png")
    rec["played"]=g.widget_event(a,"obsMedia","play")
    rec["playing_status"]=g.widget_event(a,"obsMedia","status",retail.STATUS,status="playing")
    rec["first_video_phase"]=blue.phase
    rec["native_frame"]=asdict(blue)
    rec["real_duration_s"]=g.media_clock("Playing")["duration_s"]
    require(rec["real_duration_s"]==5.0,"wrong physical clip source")
    a=len(g.events())
    g.click(g.media_control("Stop","Stop",enabled=True))
    rec["stopped"]=g.widget_event(a,"obsMedia","stop")
    rec["loaded_stop_status"]=g.widget_event(a,"obsMedia","status",retail.STATUS,status="ready")
    clock=g.media_clock("Ready")
    require(clock["position_s"]==0 and clock["duration_s"]==5.0,
            "a loaded decoder did not reset to the first position after Stop")
    rec["loaded_stop_clock"]=clock
    rec["owner_stopped_feedback"]=g.outcome("Playback stopped.")


if __name__=="__main__":
    # Use the same hash guard, true stock startup and private desktop as the
    # comprehensive media harness. This revision exercises only the named scope.
    retail.SCENARIOS={"media":final_paths}
    retail.DEFAULT_SCOPES=["media"]
    raise SystemExit(retail.main())
