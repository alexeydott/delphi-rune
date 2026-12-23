"""Adversarial *data-shape* oracle, not alternate ABI support.

Start with a genuine, same-build Ribbon snapshot. For each primary structure
remove one required serialized key, including nullable keys. Check values that
used to default silently. Do not apply snapshot rules to sparse event payloads.
"""
import copy
import json


def cases(snapshot, out):
    cases = [("-", snapshot)]
    def focus(tree, path):
        for part in path:
            tree = tree[part]
        return tree
    def add(path, key, value=...):
        altered = copy.deepcopy(snapshot)
        row = focus(altered, path)
        if value is ...:
            del row[key]
        else:
            row[key] = value
        cases.append((key, altered))
    ink = ("controls", "ink", "collection")
    for path in [(), ("controls", "home"), ink, ink+("entries", 0), ink+("groups", 0),
                 ("qat",), ("qat", "items", 0), ("backstage",)]:
        row=focus(snapshot, path)
        assert isinstance(row,dict) and row
        for key in row:
            add(path, key)
    for key in ("font_families","font_sources","commands","context_groups"):
        add((),key,None)
    for key in ("indeterminate","zoom_buttons","recent","recent_width","tag","size","keytip"):
        add(("controls","home"),key,None)
    for key in ("default_command","no_color","inline","automatic_top","automatic_border","simple_look","columns","item_width","item_height","menu_resize"):
        add(ink,key,None)
    add(ink,"columns",65536)
    # A true absent surface is encoded as JSON null, not an omitted key.
    nulls=copy.deepcopy(snapshot)
    for key in ("utilities","qat","backstage"):
        nulls[key]=None
    cases.append(("-",nulls))
    out.write_text("".join(expected+"\t"+json.dumps(example,ensure_ascii=True,separators=(",",":"))+"\n"
                           for expected,example in cases),encoding="ascii")
    return len(cases)-2
