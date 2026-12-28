"""Runs every check. Usage: python run.py [lint] [model] [measure] [trip] [faults] [top] [formal] [fpga]"""
import os, random, re, shutil, subprocess, sys, time
from pathlib import Path

ROOT = Path(__file__).resolve().parent
BUILD = ROOT / 'build'
sys.path.insert(0, str(ROOT / 'model'))
from relay import *
import scenarios as sc

suite = Path(os.environ.get('OSS_CAD_SUITE', Path.home() / 'eda' / 'oss-cad-suite'))
if (suite / 'bin').exists():
    os.environ['PATH'] = os.pathsep.join([str(suite / 'bin'), str(suite / 'lib'), os.environ['PATH']])

RTL = ['rtl/mul_seq.sv', 'rtl/measure.sv', 'rtl/trip_logic.sv', 'rtl/relay_core.sv', 'rtl/spi_port.sv', 'rtl/relay_top.sv']


def sh(*cmd):
    exe = shutil.which(cmd[0])
    if not exe: raise SystemExit(f'{cmd[0]} not found. Install OSS CAD Suite and set OSS_CAD_SUITE to its folder.')
    p = subprocess.run([exe, *map(str, cmd[1:])], cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                       text=True, encoding='utf-8', errors='replace')
    if p.returncode: raise AssertionError(f'{" ".join(map(str, cmd))}\n{p.stdout[-3000:]}')
    return p.stdout


def simulate(tb, *plus):
    out = BUILD / f'{tb}.vvp'
    sh('iverilog', '-g2012', '-Wall', '-Wno-timescale', '-s', tb, '-o', out, f'tb/{tb}.sv', *RTL)
    log = sh('vvp', '-N', out, *plus)
    if 'FAIL' in log or 'DONE' not in log: raise AssertionError(f'{tb}\n{log[-3000:]}')
    return log


def write(name, rows):
    (BUILD / name).write_text('\n'.join(' '.join(map(str, r)) for r in rows) + '\n')


def read(name):
    return [tuple(map(int, l.split())) for l in (BUILD / name).read_text().splitlines()]


def same(what, got, want):
    if len(got) != len(want): raise AssertionError(f'{what}: {len(got)} rows, expected {len(want)}')
    for k, (g, w) in enumerate(zip(got, want)):
        if tuple(g) != tuple(w): raise AssertionError(f'{what}: row {k}\n  hardware {g}\n  model    {w}')


def cfg_row(c):
    return (c['enable'], c['pott'], *c['pickup'], c['min_i'], c['min_u'], c['dir_cos'], c['dir_sin'], *c['delay'], c['reclose'])


def test_lint():
    # Allowed: an output left open on purpose, and the standard reset synchroniser
    tool = 'verilator' if shutil.which('verilator') else 'verilator_bin'     # Windows builds only have the second
    if tool == 'verilator_bin': os.environ.setdefault('VERILATOR_ROOT', str(suite / 'share' / 'verilator'))
    sh(tool, '--lint-only', '-Wall', '-Wno-PINCONNECTEMPTY', '-Wno-SYNCASYNCNET', '--top-module', 'relay_top', *RTL)
    return 'no warnings'


def test_model():
    for name, (faults, length, a, b, ok) in sc.CASES.items():
        rows = sc.run(faults, length, a, b, ok)
        bad = sc.check(name, [r[9] for r in rows], [r[11] for r in rows])
        if bad: raise AssertionError('\n'.join(bad))
    n = 0
    for step in range(16):                      # the fault can start anywhere in the cycle
        for a, b, lo, hi in ((sc.A, sc.B, 0.1, 0.125), (sc.AP, sc.BP, 0.02, 0.045)):
            rows = sc.run(sc.SEQUENCE, 5.5, a, b, angle=step * math.pi / 8)
            for col in (9, 11):
                e = sc.edges([r[col] for r in rows])
                if [k for _, k in e] != ['trip', 'reclose'] or not lo <= round(e[0][0] - 0.5, 6) <= hi:
                    raise AssertionError(f'angle step {step}: {e}')
                n += 1
    return f'{len(sc.CASES)} scenarios, plus {n} relay runs across 16 fault angles, teleprotection on and off'


def test_measure():
    rnd, rows, want = random.Random(7), [], []
    cfg = settings(SET_A)
    m = Measure()
    for block in range(60):
        kind = block % 6
        amp, uamp = 10 ** rnd.uniform(1, 4.9), 10 ** rnd.uniform(1, 4.4)
        ph, f = rnd.uniform(0, 6.28), rnd.uniform(45, 55)
        th = rnd.uniform(0, 6.28)
        for k in range(80):
            w = 2 * math.pi * f * k / FS + th
            if kind == 0:   i, u = rnd.randint(-98304, 98301), rnd.randint(-32768, 32767)
            elif kind == 1: i, u = (98301, 32767) if (k // 16) % 2 else (-98304, -32768)   # worst case square wave
            elif kind == 2: i, u = rnd.randint(-60, 60), rnd.randint(-150, 150)            # near the smallest setting
            else:           i, u = round(amp * math.cos(w)), clip16(uamp * math.cos(w + ph))
            rows.append((i, u))
            r = m.step(i, u, cfg)
            want.append((m.ir, m.ii, m.ur, m.ui, r['ready'], *r['over'], r['polar'], r['pos'], r['neg']))
    write('measure_cfg.txt', [cfg_row(cfg)]); write('measure_in.txt', rows)
    simulate('tb_measure')
    same('measure', read('measure_out.txt'), want)
    seen = [sum(w[c] for w in want) for c in range(5, 12)]
    if min(seen) < 50: raise AssertionError(f'test signals too weak: {seen}')
    return f'{len(rows)} samples match the model exactly'


def test_trip():
    rnd, total, trips = random.Random(3), 0, 0
    for case in range(12):
        cfg = settings(SET_A, pott=case % 2)
        cfg['delay'] = [rnd.randint(0, 12) for _ in range(4)]; cfg['reclose'] = rnd.randint(1, 20)
        t, rows, want = TripLogic(), [], []
        cur = [1, 1, 1, 1, 1, 1, 1, 0, 0, 1]     # ready, over x4, polar, pos, neg, rx, ch_ok
        for k in range(3000):
            for c in range(10):
                if rnd.random() < 0.06: cur[c] ^= 1
            if cur[6] and cur[7]: cur[7] = 0
            cfg['enable'] = int(k % 500 < 450)
            m = dict(ready=cur[0], over=cur[1:5], polar=cur[5], pos=cur[6], neg=cur[7])
            old = t.trip
            t.step(m, cfg, cur[8], cur[9])
            trips += t.trip and not old
            rows.append((cfg['enable'], *cur)); want.append((t.trip, t.cause, *t.start, t.send))
        write('trip_cfg.txt', [cfg_row(cfg)]); write('trip_in.txt', rows)
        simulate('tb_trip_logic')
        same(f'trip case {case}', read('trip_out.txt'), want); total += len(rows)
    return f'{total} random steps and {trips} trips match the model exactly'


def test_faults():
    notes = []
    for name, (faults, length, a, b, ok) in sc.CASES.items():
        rows = sc.run(faults, length, a, b, ok)
        write('pair_cfg.txt', [cfg_row(a), cfg_row(b)]); write('pair_in.txt', [r[:9] for r in rows])
        simulate('tb_relay_pair')
        got = read('pair_out.txt')
        shutil.copy(BUILD / 'pair_out.txt', BUILD / f'{name}_out.txt'); write(f'{name}_in.txt', [r[:9] for r in rows])
        same(name, got, [r[9:] for r in rows])
        bad = sc.check(name, [g[0] for g in got], [g[2] for g in got])
        if bad: raise AssertionError('\n'.join(bad))
        first = lambda c: (sc.edges([g[c] for g in got])[0][0] - 0.5) * 1000
        notes.append(f'{name}: A trips in {first(0):.1f} ms, B in {first(2):.1f} ms')
    return '\n         '.join(notes)


def test_top():
    rows = sc.run(sc.SEQUENCE[:1], 0.7, sc.A, sc.B)
    write('top_cfg.txt', [cfg_row(sc.A)]); write('top_in.txt', [(*r[:4], r[9]) for r in rows])
    log = simulate('tb_relay_top')
    return re.search(r'DONE (.*)', log)[1]


def test_formal():
    out = []
    for task in ('prove', 'cover'):
        log = sh('sby', '-f', '-d', f'build/formal_{task}', 'formal/trip_logic.sby', task)
        if 'DONE (PASS' not in log: raise AssertionError(log[-3000:])
        out.append(f'{task} PASS')
    return ', '.join(out)


def test_fpga():
    # Blocks are optimised separately and joined at the end, so every placed cell can be traced to its block
    src = ' '.join(RTL)
    sh('yosys', '-q', '-l', BUILD / 'yosys.log', '-p', f'read_verilog -sv {src}; synth_ice40 -top relay_top -noflatten; flatten; opt_clean; write_json build/top.json; tee -o build/size.txt stat')
    log = sh('nextpnr-ice40', '--hx8k', '--package', 'ct256', '--json', 'build/top.json', '--write', 'build/placed.json', '--freq', '16', '--seed', '1', '--pcf-allow-unconstrained')
    (BUILD / 'nextpnr.log').write_text(log, encoding='utf-8')
    cells = re.findall(r'ICESTORM_LC:\s*(\d+)/\s*(\d+)', log)[-1]
    ram = re.findall(r'ICESTORM_RAM:\s*(\d+)/', log)[-1]
    mhz = float(re.findall(r"Max frequency for clock[^:]*: ([\d.]+) MHz", log)[-1])
    if mhz < 16: raise AssertionError(f'too slow: {mhz} MHz')
    return f'iCE40 HX8K: {cells[0]} of {cells[1]} logic cells, {ram} RAM blocks, up to {mhz} MHz (needs 16)'


if __name__ == '__main__':
    BUILD.mkdir(exist_ok=True)
    tests = {k[5:]: v for k, v in list(globals().items()) if k.startswith('test_')}
    failed = 0
    for name in sys.argv[1:] or tests:
        t = time.time()
        try: print(f'PASS {name:<8}{tests[name]()}  [{time.time() - t:.0f}s]', flush=True)
        except AssertionError as e: failed += 1; print(f'FAIL {name}\n{e}', flush=True)
    sys.exit(bool(failed))
