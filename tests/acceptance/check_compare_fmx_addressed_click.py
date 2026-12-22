"""Real FMX window: inside releases click; outside release does not. No physical input."""
import argparse
import csv
import sys
import time
from pathlib import Path

root = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(root / 'tests/acceptance'), str(root / 'benchmarks/rune-compare')]
from win_driver import Target, qpc, F, TestDesktop, pack_pt, px


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--bin', type=Path, required=True)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    exe = (args.bin / 'RuneCompareFmx.exe').resolve(strict=True)
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    for renderer in ('cpu', 'gpu'):
        trace = out / f'{renderer}-click-contract.csv'
        with TestDesktop() as desk:
            child = desk.spawn(exe, ['--fmx', '--'+renderer, '--profile', 'tiles', '--trace', str(trace), '--posted-wheel'], out)
            try:
                t = Target(desk, child, 'Rune Compare - FMX')
                time.sleep(.5)
                t.click(1, 'inside', qpc()+F//10, 45)
                time.sleep(.4)
                t.post(0x201, 1, pack_pt(px(76,t.dpi), px(36,t.dpi)))
                time.sleep(.05)
                t.post(0x202, 0, pack_pt(px(220,t.dpi), px(70,t.dpi)))
                time.sleep(.4)
                t.click(2, 'inside', qpc()+F//10, 45)
                time.sleep(.4)
                t.post(0x10,0,0)
                if child.wait(10) != 0:
                    raise RuntimeError('FMX fixture failed')
            finally:
                if child.poll() is None:
                    child.kill()
                child.close()
        with trace.open(encoding='utf-8-sig', newline='') as stream:
            rows = list(csv.reader(stream))
        ops = [r for r in rows if r[0] == 'op']
        if [r[1:4] for r in ops] != [['1','single','1'], ['2','dirty1','4']]:
            raise AssertionError((renderer, ops))
        print('PASS', renderer, 'two real operations; outside release ignored', flush=True)


if __name__ == '__main__':
    main()
