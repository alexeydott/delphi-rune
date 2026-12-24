"""Toolkit-independent oracles for the stock Rune list exercised by real GUI drivers."""
import asyncio
from collections import Counter
import time


def row_palette(rgb_at):
    # Sample empty interiors, away from text, focus borders and scrollbars.
    # Each widget supplies its *own* reference selected color; no theme is hard-coded.
    return tuple(tuple(Counter(rgb_at(x + dx, 30 + 39 * row + dy)
                        for dx in (-4,0,4) for dy in (-2,0,2)).most_common(1)[0][0]
                 for row in range(3)) for x in (190,420))


async def run_choices(state, click, command, move_off, capture):
    """capture() returns (pair-of-three-colors, save_png), all other adapters are GUI operations."""
    result = {"steps": [], "images": []}
    async def until(label, predicate):
        end = time.monotonic()+8
        while True:
            s = await state()
            assert not s.get("errors",0), s
            if predicate(s):
                result["steps"].append(label)
                return s
            if time.monotonic()>=end:
                raise AssertionError((label,s))
            await asyncio.sleep(.08)

    async def colors(tag, predicate):
        await move_off()
        end=time.monotonic()+7
        while True:
            current,save=await capture()
            if predicate(current):
                save(tag)
                result["images"].append({"tag":tag,"row_colors":[list(p) for p in current]})
                return current
            if time.monotonic()>=end:
                raise AssertionError((tag,"rendered row backgrounds",current))
            await asyncio.sleep(.08)

    def visible_row(i):
        return lambda p: all(all((p[n][k] == marker[n]) == (k==i) for k in range(3)) for n in (0,1))

    start=await until("canonical initial selection",lambda s:s.get("selected")=="c1" and s["summary"]=="Selected key: c1")
    first=await colors("list-initial-c1",lambda p: all(len(set(rows))>=2 and rows[0]!=rows[1] for rows in p))
    marker=(first[0][0], first[1][0])
    changes=start["changes"]; requests=start["requests"]
    fallback=start.get("fallback",start.get("unbound",0))
    async def barrier(number):
        await click(365,183)
        await until("unbound event barrier "+str(number),
            lambda s:s.get("fallback",s.get("unbound"))==fallback+number)

    await click(70,69)
    await until("second duplicate caption selects key c2 exactly once",lambda s:
        s["selected"]=="c2" and s["summary"]=="Selected key: c2" and s["changes"]==changes+1 and s["requests"]==requests+1)
    await colors("list-duplicate-c2",visible_row(1))
    await click(302,30)
    await barrier(1)
    await until("one-way list cannot mutate selection",lambda s:
        s["selected"]=="c2" and s["changes"]==changes+1 and s["requests"]==requests+1)
    await colors("list-oneway-restored",visible_row(1))

    await command("VetoNext")
    await click(70,30); await barrier(2)
    await until("model veto restores the canonical key",lambda s:
        s["selected"]=="c2" and s["changes"]==changes+1 and s["requests"]==requests+2)
    await colors("list-veto-restored",visible_row(1))
    await command("ReorderChoices")
    await until("selected key survives rename and reorder without another request",lambda s:
        s["selected"]=="c2" and s["changes"]==changes+2 and s["requests"]==requests+2)
    await colors("list-reordered-c2",visible_row(0))
    await click(70,69); await barrier(3)
    await until("disabled row does not call model",lambda s:
        s["selected"]=="c2" and s["changes"]==changes+2 and s["requests"]==requests+2)
    await command("RemoveSelected")
    await until("removing selected row clears instead of selecting by caption",lambda s:
        s["selected"]=="" and s["summary"]=="None selected" and s["changes"]==changes+3 and s["requests"]==requests+2)
    await colors("list-removed", lambda p:all(marker[n] not in p[n][:2] for n in (0,1)))
    await command("RetireChoices")
    await click(70,30); await barrier(4)
    final=await until("retired model consumes only its claimed list events",lambda s:
        "selected" not in s and s.get("bound_fallback",0)==0)
    result["final"]=final
    return result
