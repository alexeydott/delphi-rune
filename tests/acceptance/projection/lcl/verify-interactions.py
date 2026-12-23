"""Exercise authored LCL projection input constraints and real standalone X11 close votes."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[4]
sys.path.insert(0, str(ROOT / "tests" / "acceptance"))
from LinuxRibbonX11 import Window


def read_state(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return {}


def hover_case(exe, lib, out, mode, dpi):
    case = out / ('hover-' + mode)
    case.mkdir()
    with Window(exe, ['--hover-' + mode, str(case)], 'LCL leaf boundaries', lib, case) as w:
        geometry = subprocess.check_output(['xwininfo','-id',hex(w.xid)], text=True)
        width = int(re.search(r'^\s*Width:\s*(\d+)', geometry, re.MULTILINE)[1])
        height = int(re.search(r'^\s*Height:\s*(\d+)', geometry, re.MULTILINE)[1])
        assert f'SOURCE_PPI {dpi}' in w.log.read_text().splitlines(), w.log.read_text()

        def move(x, y):
            w.move(round(x * width / 480), round(y * height / 240))

        def events():
            return [line for line in w.log.read_text(encoding='utf-8').splitlines()
                    if line.startswith(('ENTER ', 'LEAVE ', 'ACTION ', 'FALLBACK '))]

        move(450, 218)  # blank form outside the panel and all interest regions
        time.sleep(.15)
        before = len(events())
        expected = []
        steps = [('Guide', 66, 48), ('Field', 245, 48), ('Commit', 65, 124),
                 ('Flag', 239, 123), (None, 450, 218)]
        previous = None
        for target, x, y in steps:
            if previous:
                expected.append('LEAVE ' + previous)
            if target:
                expected.append('ENTER ' + target)
            move(x, y)
            time.sleep(.06)
            move(x + 1, y)  # actual motion within the same leaf is not another enter
            w.wait(lambda: events()[before:] == expected, f'{mode} exact leaf crossings {expected}')
            previous = target
        # Wait for the focused native control and its observable command before moving on.
        # Otherwise a fast XTest burst may deliver a pending GTK edit after the next control's click.
        commands = []
        for target, x, y in [('Commit',65,124), ('Field',245,48), ('Flag',239,123)]:
            move(x, y)
            time.sleep(.06)
            move(x + 1, y)
            w.wait(lambda: events()[-1:] == ['ENTER ' + target], 'hover before command ' + target)
            w.button(True)
            w.button(False)
            if target == 'Field':
                w.key('x')
            commands.append('ACTION ' + target)
            w.wait(lambda: [e for e in events()[before:] if e.startswith('ACTION ')] == commands,
                   'exactly one original callback for ' + target)
        move(450, 218)
        move(451, 218)
        w.wait(lambda: events()[-1:] == ['LEAVE Flag'], 'final leaf leave')
        w.request_close()
        assert w.proc.wait(timeout=8) == 0, w.log.read_text()
        observed = events()[before:]
        assert not any(e.startswith('FALLBACK ') for e in observed), observed
        return {'source_ppi': dpi, 'actual_client_px': [width, height], 'crossings': expected,
                'commands': commands, 'events': observed}


def shortcut_case(exe, lib, out, env):
    case = out / 'action-native'
    case.mkdir()
    with Window(exe, ['--action-native', str(case)], 'LCL leaf boundaries', lib, case) as w:
        def events():
            return [x for x in w.log.read_text().splitlines() if x.startswith('SHORTCUT ')]
        w.click(246,48)
        w.key('F8')
        w.wait(lambda: events() == ['SHORTCUT ExportAction'], 'primary action shortcut')
        w.key('F9')
        w.wait(lambda: events() == ['SHORTCUT ExportAction'] * 2, 'secondary action shortcut')
        w.request_close()
        assert w.proc.wait(timeout=8) == 0
        assert events() == ['SHORTCUT ExportAction'] * 2
    rejected = {}
    for mode in ('fixed','responsive'):
        case = out / ('action-' + mode)
        case.mkdir()
        result = subprocess.run([str(exe), '--action-' + mode, str(case), '--trace', str(case/'trace')],
                                env=env, capture_output=True, text=True, timeout=15)
        assert result.returncode == 1 and 'DocumentActions/ExportAction' in result.stderr, result
        assert 'root/@actionlists/' in result.stderr and 'property ShortCut' in result.stderr, result
        assert 'SHORTCUT ' not in result.stdout, result
        diagnostic = [line for line in result.stderr.splitlines() if 'DocumentActions/ExportAction' in line]
        assert len(diagnostic) == 1, result
        rejected[mode] = diagnostic[0]
    return {'native': ['F8', 'F9'], 'projection_rejections': rejected}


def action_update_case(exe, lib, out, env):
    properties = {'action': 'Action.OnUpdate', 'list': 'Action.ActionList.OnUpdate',
                  'application': 'Application.OnActionUpdate'}
    native, rejected, normal = {}, {}, {}

    def live(mode, dynamic):
        case = out / mode
        case.mkdir()
        with Window(exe, ['--' + mode, str(case)], 'LCL leaf boundaries', lib, case) as w:
            def rows():
                return w.log.read_text().splitlines()
            assert ('ACTION_INITIAL ' + ('0' if dynamic else '1')) in rows()
            w.move(245,48)
            w.button(True)
            w.button(False)
            for letter in 'ready':
                w.key(letter)
                time.sleep(.12)
            if dynamic:
                w.wait(lambda: 'ACTION_ENABLED 1' in rows(), 'native action enabled by idle update')
            w.move(65,124)
            w.button(True)
            w.button(False)
            w.wait(lambda: rows().count('ACTION_EXECUTE ready') == 1, 'one original linked action execution')
            w.request_close()
            assert w.proc.wait(timeout=8) == 0
            observed = [line for line in rows() if line.startswith(('ACTION_INITIAL ','ACTION_ENABLED ','ACTION_EXECUTE ','ACTION_UPDATES '))]
            assert observed.count('ACTION_EXECUTE ready') == 1, observed
            assert bool(int(next(line.split()[-1] for line in observed if line.startswith('ACTION_UPDATES ')))) == dynamic, observed
            return observed

    for kind, prop in properties.items():
        native[kind] = live('update-native-' + kind, True)
        rejected[kind] = {}
        for mode in ('fixed','responsive'):
            case = out / ('update-' + mode + '-' + kind)
            case.mkdir()
            result = subprocess.run([str(exe), '--' + case.name, str(case), '--trace',str(case/'trace')],
                                    env=env,capture_output=True,text=True,timeout=15)
            matches = [line for line in result.stderr.splitlines() if 'TButton Commit' in line and
                       '[property ' + prop + ']' in line and 'ApplyAction' in line]
            assert result.returncode == 1 and len(matches) == 1, result
            assert 'ACTION_EXECUTE ' not in result.stdout, result
            rejected[kind][mode] = matches[0]
    for mode in ('fixed','responsive'):
        normal[mode] = live('update-' + mode + '-normal', False)
    return {'native':native,'projection_rejections':rejected,'ordinary_action':normal}


def run(args):
    exe, lib, out = args.exe.resolve(strict=True), args.lib.resolve(strict=True), args.out.resolve()
    if not args.private_xvfb:
        out.mkdir(parents=True, exist_ok=False)
        env = {k: v for k, v in os.environ.items() if k not in (
            "DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET", "DBUS_SESSION_BUS_ADDRESS", "DBUS_SESSION_BUS_PID")}
        return subprocess.call(["xvfb-run", "-a", "-s", f"-screen 0 1280x825x24 -dpi {args.dpi}",
                                "dbus-run-session", "--", sys.executable, "-B", str(Path(__file__).resolve()),
                                "--private-xvfb", "--dpi", str(args.dpi), "--exe", str(exe), "--lib", str(lib), "--out", str(out)], env=env)
    if os.environ.get("WAYLAND_DISPLAY") or not re.fullmatch(r":\d+(?:\.0)?", os.environ.get("DISPLAY", "")):
        raise ValueError("The projection close probe requires its own Xvfb display")
    subprocess.run(['xrdb','-merge','-'], input=f'Xft.dpi: {args.dpi}\n', text=True, check=True)
    env = dict(os.environ, RUNE_BRIDGE_LIB_PATH=str(lib))
    result = subprocess.run([str(exe), "--self-test"], env=env, capture_output=True, text=True, timeout=30)
    if result.returncode or not re.search(r"PASS [1-9]\d* LCL projection interaction assertions", result.stdout):
        raise RuntimeError(result.stdout + result.stderr)
    digest = hashlib.sha256()
    with lib.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    report = {"self_test": result.stdout.strip(), "library_sha256": digest.hexdigest()}
    for mode in ("close", "retired-close", "dispose-during-close"):
        case = out / mode
        case.mkdir()
        state = case / "state.json"
        with Window(exe, ["--" + mode, str(case)], "LCL projection close policy", lib, case) as window:
            def snapshot():
                return read_state(state)
            def received(n):
                observed = snapshot()
                return observed if observed.get("owner") == n else None
            initial = window.wait(lambda: received(0), "initial close policy state")
            assert initial["owner"] == initial["source"] == 0 and not initial["form_visible"]
            replies = []
            attempts = 3 if mode == "close" else 2
            for n in range(1, attempts):
                window.request_close()
                s = window.wait(lambda: received(n), "veto from captured policy after close request")
                assert not s["form_visible"] and s["close_body_calls"] == 0, s
                assert s["source"] == (n if mode == "close" else 0 if mode == "retired-close" else 1), s
                assert s["form_alive"] == (mode == "close") and window.window() == window.xid, s
                replies.append(s)
            window.request_close()
            assert window.proc.wait(10) == 0, window.log.read_text()
            accepted = snapshot()
            assert accepted["source"] == (3 if mode == "close" else 0 if mode == "retired-close" else 1), accepted
            assert accepted["owner"] == attempts and accepted["form_alive"] == (mode == "close") and not accepted["form_visible"], accepted
            replies.append(accepted)
            report[mode] = replies
    report['shortcuts'] = shortcut_case(exe, lib, out, env)
    report['action_updates'] = action_update_case(exe, lib, out, env)
    report['leaf_hover'] = {mode: hover_case(exe, lib, out, mode, args.dpi) for mode in ('native','fixed','responsive')}
    for mode in ('fixed', 'responsive'):
        assert report['leaf_hover'][mode]['events'] == report['leaf_hover']['native']['events'], report['leaf_hover']
    report["status"] = "PASS"
    (out / "receipt.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(report["self_test"] + "; three real close-policy scenarios, native/fixed/responsive leaf crossings and native F8/F9 with fixed/responsive shortcut rejection passed")
    return 0


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--exe", type=Path, required=True)
    ap.add_argument("--lib", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True, help="new directory for this run")
    ap.add_argument('--dpi', type=int, choices=(96, 144), default=96)
    ap.add_argument("--private-xvfb", action="store_true", help=argparse.SUPPRESS)
    raise SystemExit(run(ap.parse_args()))