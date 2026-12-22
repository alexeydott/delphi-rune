"""True FPC Gallery slider drag, cancellation and inert keytip action on a private X11 server.
Usage: LinuxRibbonWaveGui.py <gallery> <bridge.so> <samples-dir>
"""
import json
import sys

from LinuxRibbonX11 import Window, private_x11


def exercise(gallery, lib, samples, scratch):
    fixture = scratch / "typed-wave.xml"
    target = "rune-inert-target"
    fixture.write_text('<customUI><ribbon><tabs><tab id="home" label="Home" keytip="H"><group id="g" label="Fixture">'
                       '<slider id="gain" label="Gain" keytip="S" min="0" max="100" step="1" value="0" '
                       'onPreview="Live" onAction="Commit"/>'
                       f'<hyperlink id="link" label="Details" keytip="L" href="{target}" onAction="Inspect"/>'
                       '</group></tab></tabs></ribbon></customUI>', encoding="utf-8")
    # The target is a local token, never a URL. An unsupported automatic external
    # launch must be observable without actually opening any program or browser.
    stub_dir, marker = scratch / "inert-probes", scratch / "unexpected-launch"
    stub_dir.mkdir()
    for name in (target, "xdg-open", "gio", "sensible-browser"):
        stub = stub_dir / name
        stub.write_text('#!/bin/sh\nprintf "%s\\n" "$0" > "$RUNE_LAUNCH_MARKER"\n', encoding="ascii")
        stub.chmod(0o700)
    env = {"PATH": str(stub_dir), "BROWSER": str(stub_dir / "sensible-browser"), "RUNE_LAUNCH_MARKER": str(marker)}
    with Window(gallery, ["--samples-dir", str(samples), "--xml", str(fixture)],
                "Ribbon Gallery - Delphi / Rune", lib, scratch, env) as w:
        def events():
            # A concurrent write may end without a newline. Consume complete records only.
            return [json.loads(row[13:]) for row in w.trace.read_bytes().split(b"\n")[:-1]
                    if row.startswith(b"RibbonEvent: ")]

        def await_event(start, kind, ident):
            return w.wait(lambda: next((e for e in events()[start:] if e["event"] == kind and e["id"] == ident), None),
                          f"{kind} for {ident}")

        start = len(events())
        w.move(25, 135)
        w.button(True)
        prev = [await_event(start, "ribbon_preview", "gain")]
        for x in (85, 108):
            start = len(events())
            w.move(x, 135)
            prev.append(await_event(start, "ribbon_preview", "gain"))
        base_rev, generation = prev[0]["revision"], prev[0]["generation"]
        assert [p["value"] for p in prev] == sorted({p["value"] for p in prev})
        assert all(p["phase"] == "preview" and p["callback"] == "Live" and p["snapshot_value"] == 0
                   and p["snapshot_revision"] == p["revision"] == base_rev and p["generation"] == generation for p in prev)
        assert not any(e["event"] == "ribbon_change" for e in events())
        start = len(events())
        w.button(False)
        commit = await_event(start, "ribbon_change", "gain")
        value = prev[-1]["value"]
        assert commit["phase"] == "commit" and commit["callback"] == "Commit" and commit["generation"] == generation
        assert commit["value"] == commit["snapshot_value"] == value
        assert commit["revision"] == commit["snapshot_revision"] == base_rev + 1

        # A canceled draft also has no owner echo. A following keytip event is
        # the causal fence for delayed callbacks; no quiet-time-only assertion.
        start = len(events())
        w.move(53, 135)
        w.button(True)
        canceled = await_event(start, "ribbon_preview", "gain")
        assert canceled["value"] != value and canceled["snapshot_value"] == value
        assert canceled["snapshot_revision"] == canceled["revision"] == commit["revision"]
        w.key("Escape")
        w.button(False)
        start = len(events())
        tab_before = w.pixels(0, 90, 160, 30, 2)
        w.key("F10")
        w.wait(lambda: w.pixels(0, 90, 160, 30, 2) != tab_before, "KeyTips overlay on actual tab pixels")
        w.key("h")
        await_event(start, "ribbon_select_tab", "home")
        w.key("l")
        action = await_event(start, "ribbon_action", "link")
        assert action["href"] == target and action["callback"] == "Inspect" and action["generation"] == generation
        assert action["revision"] == action["snapshot_revision"] == commit["revision"]
        w.close()
        assert [e for e in events() if e["event"] == "ribbon_change"] == [commit]
        assert [e for e in events() if e["event"] == "ribbon_action" and e["id"] == "link"] == [action]
        assert not marker.exists(), "Application attempted to execute a hyperlink target"
        print(json.dumps({"pass": True, "xid": hex(w.xid), "drag_previews": [p["value"] for p in prev],
                          "initial_owner": 0, "commit": value, "revisions": [base_rev, commit["revision"]],
                          "canceled_preview": canceled["value"], "verified_inert_target": target,
                          "clean_close": True}, separators=(",", ":")))


if __name__ == "__main__":
    sys.exit(private_x11(__file__, 3, exercise, __doc__))
