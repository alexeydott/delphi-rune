"""Real pointer/key acceptance for generic typed family projection. No synthetic Rune events."""
import asyncio
import time


async def run(ui):
    proof = {"steps": [], "images": []}

    async def until(label, predicate, seconds=9):
        end = time.monotonic() + seconds
        while True:
            s = await ui.state()
            if s:
                assert s["errors"] == s["bound_fallback"] == s["wrong_sender"] == s["protected_reads"] == 0, (label, s)
                assert not s["source_visible"], (label, s)
                if predicate(s):
                    proof["steps"].append(label)
                    return s
            if time.monotonic() >= end:
                raise AssertionError((label, s))
            await asyncio.sleep(.075)

    def pixels(frame, box, stride=2):
        x, y, w, h = box
        return tuple(frame.pixel(a, b) for b in range(y, y+h, stride) for a in range(x, x+w, stride))

    def changed(a, b, box, stride=2):
        return sum(x != y for x, y in zip(pixels(a, box, stride), pixels(b, box, stride)))

    def rgb(p):
        if isinstance(p, int): return ((p >> 16) & 255, (p >> 8) & 255, p & 255)
        return tuple(p[:3])

    def caption_mask(f):
        # Ignore border/focus/hover color. Contrast the actual closed caption's
        # glyph pixels against the empty interior of that same native field.
        bg=rgb(f.pixel(210,145))
        return tuple(sum(abs(a-b) for a,b in zip(rgb(f.pixel(x,y)),bg))>90
                     for y in range(129,152) for x in range(28,198))

    def caption_delta(a,b):
        m,n=caption_mask(a),caption_mask(b)
        if sum(m)<=25 or sum(n)<=10:
            return len(m) # wait for real caption glyphs, not a blank transition
        return sum(x!=y for x,y in zip(m,n))

    async def shot(name, predicate=lambda _: True):
        end = time.monotonic()+6
        while True:
            f = await ui.frame()
            if predicate(f):
                f.save(name)
                proof["images"].append(name)
                return f
            if time.monotonic() >= end:
                f.save(name+"-unexpected")
                raise AssertionError("No rendered witness: "+name)
            await asyncio.sleep(.075)

    async def choose_search(text):
        await ui.click(100, 142)
        await asyncio.sleep(.18)
        for c in text: await ui.char(c)
        await asyncio.sleep(.18)
        await ui.key("Return")

    slider_box = (22, 16, 336, 44)
    number_box = (23, 68, 235, 36)
    choice_box = (23, 126, 250, 45)
    popup_area = (12, 60, 280, 230)
    plus = (244, 84)
    slider_target = (310, 30)

    start = await until("initial exact custom family source and one generation",
        lambda s: s["slider"]==2 and s["number"]==10 and s["choice"]=="A" and s["slider_calls"]==s["number_calls"]==s["choice_calls"]==0)
    gen = start["generation"]
    await ui.move_off()
    first = await shot("family-initial")

    await ui.click(*slider_target)
    slid = await until("real slider click invokes original source exactly once",
        lambda s: s["slider"]>2 and s["slider_calls"]==s["slider_attempts"]==1 and s["generation"]==gen)
    await ui.move_off()
    await shot("family-slider-changed",lambda f:changed(first,f,slider_box)>20)

    await ui.host("ToggleSlider")
    await until("disabled slider accepts quiet owner reset without callback",
        lambda s:not s["slider_enabled"] and s["slider"]==2 and s["slider_calls"]==1 and s["generation"]==gen)
    await ui.click(*slider_target)
    await asyncio.sleep(.2)
    await ui.host("FocusSurface")
    await until("actual disabled slider click cannot reach owner",
        lambda s:not s["slider_enabled"] and s["slider_attempts"]==s["slider_calls"]==1)
    await shot("family-slider-disabled")
    await ui.host("ToggleSlider")
    await until("reenabled slider retains canonical owner value", lambda s:s["slider_enabled"] and s["slider"]==2 and s["generation"]==gen)
    await ui.click(*slider_target)
    await until("same real slider gesture works again in unchanged document",
        lambda s:s["slider"]==slid["slider"] and s["slider_calls"]==s["slider_attempts"]==2 and s["generation"]==gen)
    # One continuous button-held drag crosses multiple distinct steps. If
    # accepted native commits are needlessly echoed back, their token reset
    # can cancel the gesture after its first callback.
    await ui.drag([(319,30),(280,30),(245,30),(205,30),(170,30),(135,30),(100,30)])
    dragged = await until("slider drag survives sequential accepted native value witnesses",
        lambda s:s["slider"]<=3 and s["slider_calls"]>=5 and s["slider_calls"]==s["slider_attempts"] and s["generation"]==gen)
    proof["slider_drag_source_calls"]=dragged["slider_calls"]-2
    await ui.move_off()
    await shot("family-slider-drag")

    await ui.click(*plus)
    await until("number increment proposed 11, source canonicalized to 12",
        lambda s:s["number_proposal"]==11 and s["number"]==12 and s["number_calls"]==s["number_attempts"]==1 and s["generation"]==gen)
    await ui.move_off()
    await shot("family-number-12",lambda f:changed(first,f,number_box)>8)
    await ui.click(*plus)
    await until("next actual increment starts at rendered canonical 12, not 11",
        lambda s:s["number_proposal"]==13 and s["number"]==14 and s["number_calls"]==s["number_attempts"]==2 and s["generation"]==gen)

    await ui.host("ToggleVeto")
    await until("source veto enabled",lambda s:s["number_refuse"])
    await ui.click(*plus)
    await until("live veto observed differing proposed 15 without a source commit",
        lambda s:s["number_proposal"]==15 and s["number"]==14 and s["number_attempts"]==3 and s["number_calls"]==2)
    await ui.host("ToggleVeto") # intentionally no explicit RefreshProjection
    await until("source veto released without rebuilding document",lambda s:not s["number_refuse"] and s["generation"]==gen)
    await ui.click(*plus)
    await until("owner veto reconciled optimistic display: next step is again 15",
        lambda s:s["number_proposal"]==15 and s["number"]==16 and s["number_attempts"]==4 and s["number_calls"]==3 and s["generation"]==gen)

    await ui.host("ToggleNumber")
    await until("hidden number source reflected without callback",lambda s:not s["number_visible"] and s["number_calls"]==3)
    await ui.click(*plus)
    await asyncio.sleep(.22)
    await ui.host("FocusSurface")
    await until("actual click at hidden number slot has no source action",lambda s:s["number_attempts"]==4 and s["number_calls"]==3)
    await shot("family-number-hidden")
    await ui.host("ToggleNumber")
    await until("number shown again in same document",lambda s:s["number_visible"] and s["generation"]==gen)
    await ui.click(*plus)
    await until("shown number resumes current canonical value",lambda s:s["number_proposal"]==17 and s["number"]==18 and s["number_calls"]==4 and s["number_attempts"]==5)

    await ui.move_off()
    closed = await shot("family-before-combo")
    await ui.click(100,142)
    await shot("family-combo-open",lambda f:changed(closed,f,popup_area)>80)
    await ui.key("Down")
    await ui.key("Return")
    await until("identical labels select exact distinct key a and source once",
        lambda s:s["choice"]==s["choice_proposal"]=="a" and s["choice_calls"]==s["choice_attempts"]==1 and s["generation"]==gen)
    await ui.move_off()
    chosen = await shot("family-combo-owner-caption",lambda f:changed(first,f,choice_box)>12)
    await choose_search("Unavailable")
    await ui.key("Escape")
    await asyncio.sleep(.18)
    await ui.host("FocusSurface")
    await until("disabled option cannot become an interactive source selection",
        lambda s:s["choice"]=="a" and s["choice_calls"]==s["choice_attempts"]==1)

    await ui.host("ScheduleChoices")
    await ui.click(100,142)
    await shot("family-combo-before-reorder",lambda f:changed(chosen,f,popup_area)>80)
    await ui.key("Down")
    await until("timed owner option reorder retains stable key and generation",
        lambda s:s["choice_updates"]==1 and s["choice"]=="a" and s["choice_calls"]==s["choice_attempts"]==1 and s["generation"]==gen)
    await ui.move_off()
    await shot("family-combo-reordered")
    await ui.key("Return")
    await ui.key("Escape")
    await asyncio.sleep(.2)
    await ui.host("FocusSurface")
    await until("old popup draft cannot create a delayed committed selection",lambda s:s["choice"]=="a" and s["choice_calls"]==s["choice_attempts"]==1)
    await choose_search("New")
    await until("new dynamic option is genuinely selectable through same projection",
        lambda s:s["choice"]==s["choice_proposal"]=="new" and s["choice_calls"]==s["choice_attempts"]==2 and s["generation"]==gen)
    await ui.move_off()
    await asyncio.sleep(.25)
    accepted_caption = await shot("family-combo-new-key")

    await ui.host("ReplaceChild")
    await until("same-name compound implementation child replaced without reprojecting",
        lambda s:s["child_replacements"]==1 and s["generation"]==gen and s["choice"]=="new")
    await choose_search("First")
    await ui.key("Escape")
    await asyncio.sleep(.25)
    await ui.host("FocusSurface")
    await until("actual stale compound combo event consumed without owner or fallback",
        lambda s:s["child_replacements"]==1 and s["choice"]=="new" and s["choice_calls"]==s["choice_attempts"]==2 and s["generation"]==gen)
    await ui.move_off()
    await asyncio.sleep(.22)
    stale = await shot("family-stale-compound",lambda f:caption_delta(accepted_caption,f)<=8)
    proof["stale_caption_mask_delta"]=caption_delta(accepted_caption,stale)
    proof["steps"].append("stale rejected native optimistic selection returned to cached owner caption")
    await ui.host("ScheduleReload")
    await ui.click(100,142)
    await shot("family-old-generation-popup",lambda f:changed(stale,f,popup_area)>80)
    await ui.key("Down")
    await until("new generation installed while old popup pending",
        lambda s:s["reloads"]==1 and s["generation"]!=gen and s["choice"]=="new" and s["choice_calls"]==2)
    await ui.key("Return")
    await ui.key("Escape")
    await asyncio.sleep(.2)
    await ui.host("FocusSurface")
    await until("old-generation popup draft cannot replay against fresh source",
        lambda s:s["generation"]!=gen and s["choice"]=="new" and s["choice_calls"]==2)
    await choose_search("First")
    await until("new valid generation with current compound identity accepts actual choice once",
        lambda s:s["choice"]==s["choice_proposal"]=="A" and s["choice_calls"]==s["choice_attempts"]==3 and s["reloads"]==1 and s["generation"]!=gen)
    await ui.move_off()
    reloaded = await shot("family-reloaded-choice")
    await ui.host("ScheduleChoices")
    await until("quiet owner clears selected key without source callback",
        lambda s:s["choice_updates"]==2 and s["choice"]=="" and s["choice_calls"]==s["choice_attempts"]==3 and s["generation"]!=gen)
    await ui.move_off()
    await shot("family-closed-prompt",lambda f:changed(reloaded,f,choice_box)>8)
    # With no selected identity, the first enabled option is the exact key a.
    # Use its normal keyboard activation, not a heuristic text search of an
    # owner-renamed caption.
    await ui.click(100,142)
    await asyncio.sleep(.18)
    await ui.key("Return")
    await until("closed authored prompt supports a genuine first choice",
        lambda s:s["choice"]==s["choice_proposal"]=="a" and s["choice_calls"]==s["choice_attempts"]==4 and s["reloads"]==1)
    proof["final"] = await ui.state()
    return proof
