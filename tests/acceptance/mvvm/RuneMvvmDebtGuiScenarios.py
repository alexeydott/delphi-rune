"""Cross-platform physical GUI scenarios. Drivers provide only native input, telemetry and captures."""
import asyncio
import time


async def run(mode, ui):
    proof = {"steps": [], "images": []}

    async def until(label, predicate, seconds=9):
        end = time.monotonic() + seconds
        while True:
            s = await ui.state()
            assert not s.get("errors"), (label, s)
            assert not s.get("bound_fallback"), (label, s)
            assert not s.get("internal_text_reads"), (label, s)
            if predicate(s):
                proof["steps"].append(label)
                return s
            if time.monotonic() >= end:
                raise AssertionError((label, s))
            await asyncio.sleep(.075)

    async def shot(tag, predicate=lambda frame: True):
        end=time.monotonic()+6
        while True:
            f=await ui.frame()
            if predicate(f):
                f.save(tag);proof["images"].append(tag);return f
            if time.monotonic()>=end:
                f.save(tag+"-unexpected")
                raise AssertionError("No visual witness for "+tag)
            await asyncio.sleep(.075)

    def region(f, box, stride=3):
        x,y,w,h=box
        return tuple(f.pixel(a,b) for b in range(y,y+h,stride) for a in range(x,x+w,stride))

    def changed(a,b,box,stride=3):
        return sum(x!=y for x,y in zip(region(a,box,stride),region(b,box,stride)))

    async def choose(key, x=60):
        await ui.click(x,30)
        await asyncio.sleep(.15)
        await ui.key(key)
        await ui.key("Return")

    async def search_choice(query,x=60):
        await ui.click(x,30)
        await asyncio.sleep(.18)
        for c in query: await ui.char(c)
        await asyncio.sleep(.25)
        await ui.key("Return")

    if mode=="combo":
        popup=(14,68,190,156)
        closed=await until("initial identity",lambda s:s.get("selected")=="c1")
        before=await shot("combo-initial")
        n=closed["requests"]; m=closed["changes"]
        # The popup opens with the current selected option active. One Down chooses
        # the next *identity*, despite identical visible labels.
        await ui.click(65,30)
        await shot("combo-duplicates-open",lambda f:changed(before,f,popup)>40)
        await ui.key("Down");await ui.key("Return")
        await until("duplicate caption resolves to c2 exactly once",lambda s:s["selected"]=="c2" and s["requests"]==n+1 and s["changes"]==m+1)
        await ui.move_off()
        selected=await shot("combo-c2",lambda f:changed(before,f,popup)<20)
        await choose("Up",300)
        await asyncio.sleep(.18)
        await ui.click(388,255)
        await until("one-way combo restores canonical selection without asking model",lambda s:s["fallback"]==1 and s["selected"]=="c2" and s["requests"]==n+1 and s["changes"]==m+1)
        await ui.host("Veto")
        await choose("Up")
        await ui.click(388,255)
        await until("model veto consumes one attempted selection and restores c2",lambda s:s["fallback"]==2 and s["selected"]=="c2" and s["requests"]==n+2 and s["changes"]==m+1)
        await ui.host("Schedule")
        await ui.click(60,30)
        await shot("combo-open-before-reorder",lambda f:changed(selected,f,popup)>40)
        await until("reordered options preserve key and discard stale popup token",lambda s:s["transitions"]==1 and s["selected"]=="c2" and s["requests"]==n+2 and s["changes"]==m+2)
        await ui.move_off()
        renamed=await shot("combo-after-reorder",lambda f:changed(selected,f,popup)<20 and
                           changed(selected,f,(20,13,145,35))>20 and changed(selected,f,(253,13,145,35))>20)
        # A search query belongs to the popup, not to the domain property. A
        # disabled matching row must not become active or be accepted by Enter.
        await search_choice("Unavailable")
        await ui.key("Escape")
        await ui.click(388,255)
        await until("disabled filtered option cannot become selected",lambda s:s["fallback"]==3 and s["selected"]=="c2" and s["requests"]==n+2 and s["changes"]==m+2)
        await ui.host("Remove")
        await until("removing selected option clears both bindings",lambda s:s["selected"]=="" and s["changes"]==m+3 and s["requests"]==n+2)
        await ui.move_off()
        await shot("combo-cleared",lambda f:changed(renamed,f,(20,13,145,35))>20 and changed(renamed,f,(253,13,145,35))>20)
        await search_choice("Alpha")
        await until("new popup options accept the surviving key",lambda s:s["selected"]=="c1" and s["requests"]==n+3 and s["changes"]==m+4)
        await shot("combo-new-selection")

    elif mode=="custom":
        start=await until("registered custom edit and action resolved in one source generation",lambda s:s.get("title")=="A" and s["edit"]["text"]=="A" and not s["source_visible"] and not s["action_enabled"])
        initial=await shot("custom-initial")
        await ui.click(80,120)
        await ui.click(75,24);await ui.key("End");await ui.char("b")
        await until("custom editor normalizes immediate Rune input and enables sibling",lambda s:s["title"]==s["edit"]["text"]=="AB" and s["changes"]==1 and s["calls"]==0 and s["action_enabled"])
        await ui.char("!")
        await until("custom edit rejection is canonical and uses original source",lambda s:s["title"]==s["edit"]["text"]=="AB" and s["changes"]==2 and s["wrong_sender"]==0)
        ready=await shot("custom-enabled",lambda f:changed(initial,f,(14,57,230,28),1)>12 and changed(initial,f,(20,108,140,26))>40)
        await ui.click(80,122)
        await until("adapter press invokes business action once and syncs custom caption",lambda s:s["calls"]==1 and s["summary"]=="Saved AB" and s["action_caption"]=="Saved" and not s["action_enabled"])
        await shot("custom-saved",lambda f:changed(ready,f,(16,57,230,28),1)>12 and changed(ready,f,(20,108,140,26))>40)
        await ui.click(80,122)
        await ui.host("Unknown")
        await until("unregistered exact class cannot replace the loaded generation",lambda s:s["rejected"]==1 and s["generation"]==start["generation"] and s["calls"]==1 and s["wrong_sender"]==0)
        await ui.host("Veto")  # enables and shows the custom action in its native source
        await until("explicit custom state refresh",lambda s:s["action_enabled"] and s["action_visible"])
        await ui.host("Remove")
        await ui.click(80,122)
        await until("hidden custom button has no event",lambda s:not s["action_visible"] and s["calls"]==1)
        await shot("custom-hidden",lambda f:changed(ready,f,(20,108,140,26))>40)
        await ui.host("Veto")
        await ui.click(80,122)
        await until("same exact adapter survives hide and show",lambda s:s["calls"]==2 and s["generation"]==start["generation"] and not s["source_visible"])
        await ui.host("Veto")
        await until("compound action is visible and enabled before replacement",lambda s:s["action_enabled"] and s["action_visible"] and s["child_replacements"]==0)
        await ui.host("ReplaceChild")
        await until("native implementation child replaced without replacing Rune generation",lambda s:s["child_replacements"]==1 and s["generation"]==start["generation"] and s["action_enabled"] and s["action_visible"])
        await shot("custom-before-stale-press")
        await ui.click(80,122)
        # A real click at the still-rendered action plus a separate native-shell
        # round trip. The retired identity must not invoke the old source or fallback.
        await asyncio.sleep(.25)
        await ui.host("FocusSurface")
        await until("stale compound identity consumes actual Rune click without invoking source",lambda s:s["calls"]==2 and s["generation"]==start["generation"] and s["child_replacements"]==1 and s["internal_text_reads"]==0 and s["wrong_sender"]==0)
        await shot("custom-after-stale-press")

    elif mode in ("dock","dockhidden"):
        starts_visible=mode=="dock"
        proof["edit_rectangles"]=[]
        start=await until("initial dock visibility and canonical edit",lambda s:
            s.get("dock_visible") is starts_visible and s["edit"]["text"]=="ABCDEF" and not s["source_visible"])
        home_y=72 if starts_visible else 12
        alternate_y=12 if starts_visible else 72

        def edit_rect(frame,y,w_limit):
            # Measure connected interior color at several rows near the top and
            # bottom of the field, taking the widest uninterrupted horizontal run.
            # This excludes glyphs, caret and the selection highlight from the box.
            seed_x,seed_y=300,y+16
            def span(row):
                ink=frame.pixel(seed_x,row);l=r=seed_x
                while l>0 and frame.pixel(l-1,row)==ink: l-=1
                while r+1<w_limit and frame.pixel(r+1,row)==ink: r+=1
                return l,r
            l,r=max((span(y+i) for i in (3,4,5,6,25,26,27,28)),key=lambda e:e[1]-e[0])
            ink=frame.pixel(seed_x,seed_y);t=b=seed_y
            while t>0 and frame.pixel(seed_x,t-1)==ink: t-=1
            while b+1<300 and frame.pixel(seed_x,b+1)==ink: b+=1
            return l,t,r+1,b+1

        async def measured(tag,y,w_limit=480):
            expected=(12,y,12+420+(w_limit-480),y+32)
            def correct(f):
                rect=edit_rect(f,y,w_limit)
                return all(abs(a-b)<=3 for a,b in zip(rect,expected))
            captured=await shot(tag,correct)
            proof["edit_rectangles"].append(dict(tag=tag,measured=edit_rect(captured,y,w_limit),expected=expected))
            return captured

        await measured("dock-original",home_y)
        await ui.host("Schedule")
        await ui.click(130,home_y+13);await ui.key("Home");await ui.key("Right");await ui.key("Right");await ui.key("Right",shift=True)
        focus=await until("set mid-string selection before scheduled dock mutation",lambda s:s["scheduled"] and s["edit"]["text"]=="ABCDEF")
        await measured("dock-focused-before-change",home_y)
        await until("dock visibility change does not replace document or edit snapshot",lambda s:
            s["dock_visible"] != starts_visible and s["transitions"]==1 and
            s["generation"]==start["generation"] and s["edit"]==focus["edit"])
        if not await ui.surface_focused(): raise AssertionError("unrelated edit lost native surface focus")
        await measured("dock-changed",alternate_y)
        await ui.char("q")
        await until("reflow preserves live selected character",lambda s:s["edit"]["text"]==s["title"]=="ABqDEF" and s["changes"]==1 and s["wrong_sender"]==0)
        await ui.host("Schedule")
        await ui.click(130,alternate_y+13);await ui.key("End")
        end=await until("caret in alternate dock layout",lambda s:s["scheduled"] and s["edit"]["text"]=="ABqDEF")
        await until("restored dock retains current edit snapshot and generation",lambda s:
            s["dock_visible"] is starts_visible and s["transitions"]==2 and s["generation"]==start["generation"] and s["edit"]==end["edit"])
        if not await ui.surface_focused(): raise AssertionError("surface lost focus on second visibility change")
        await measured("dock-restored",home_y)
        await ui.char("z")
        await until("typing continues at preserved caret after restored geometry",lambda s:s["edit"]["text"]==s["title"]=="ABqDEFz" and s["changes"]==2 and s["generation"]==start["generation"] and not s["source_visible"])
        # Resize follows both visibility changes; immutable references must not drift.
        await ui.host("ResizeSurface")
        await ui.click(320,home_y+13);await ui.key("End");await ui.char("w")
        await until("resized original generation still routes actual edit",lambda s:s["edit"]["text"]==s["title"]=="ABqDEFzw" and s["changes"]==3 and s["generation"]==start["generation"])
        await measured("dock-resized",home_y,600)
    else:
        raise ValueError(mode)
    proof["final"]=await ui.state()
    assert proof["final"]["errors"]==proof["final"]["bound_fallback"]==0
    assert not proof["final"].get("internal_text_reads")
    return proof
