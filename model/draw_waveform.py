"""Draws docs/images/trip.svg from the hardware simulation. Run `python run.py faults` first."""
import math
from pathlib import Path
from relay import *

ROOT = Path(__file__).resolve().parent.parent
T0, T1 = 0.48, 0.68
W, LEFT, RIGHT = 860, 70, 30
INK, SOFT, GRID, LINE, MARK = '#191919', '#666666', '#e4e4e4', '#257de0', '#191919'
rows = [tuple(map(int, l.split())) for l in (ROOT / 'build/sequence_in.txt').read_text().splitlines()]
trip = [int(l.split()[0]) for l in (ROOT / 'build/sequence_out.txt').read_text().splitlines()]
m, cfg, size = Measure(), settings(SET_A), []
for r in rows[:ticks(T1) + 1]:
    m.step(sum(r[:3]), r[3], cfg)
    size.append(math.hypot(m.ir, m.ii) / (1 << SHIFT) / 64 / 32768 * I_FULL / math.sqrt(2))
span = range(ticks(T0), ticks(T1) + 1)
x = lambda t: LEFT + (t - T0) / (T1 - T0) * (W - LEFT - RIGHT)
out = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="500" viewBox="0 0 {W} 500" font-family="Segoe UI, Helvetica, Arial, sans-serif" role="img" '
       'aria-label="Relay A during a fault: phase current rises, measured 3I0 passes the stage I setting, and the relay trips 108 ms after the fault">',
       f'<rect width="{W}" height="500" fill="#ffffff"/>']
text = lambda px, py, s, c=SOFT, size=13, a='start', w=400: out.append(f'<text x="{px:.1f}" y="{py:.1f}" fill="{c}" font-size="{size}" text-anchor="{a}" font-weight="{w}">{s}</text>')


def panel(top, h, title, lo, hi, marks, data, step=False):
    y = lambda v: top + h - (v - lo) / (hi - lo) * h
    text(LEFT, top - 12, title, INK, 14, w=600)
    for v, name in marks:
        out.append(f'<line x1="{LEFT}" x2="{W - RIGHT}" y1="{y(v):.1f}" y2="{y(v):.1f}" stroke="{GRID}"/>')
        text(LEFT - 10, y(v) + 4, name, a='end')
    pts = []
    for k in span:
        if step and pts: pts.append((x(k / FS), pts[-1][1]))
        pts.append((x(k / FS), y(data[k])))
    out.append(f'<polyline fill="none" stroke="{LINE}" stroke-width="2" stroke-linejoin="round" points="{" ".join(f"{a:.1f},{b:.1f}" for a, b in pts)}"/>')
    return y


panel(50, 120, 'Phase A current at the relay (amps, secondary)', -30, 30, [(-30, '-30'), (0, '0'), (30, '30')], [r[0] / 32768 * I_FULL for r in rows])
y = panel(225, 100, 'Earth-fault current 3I0 after the filter (amps RMS)', 0, 12, [(0, '0'), (5, '5'), (10, '10')], size)
out.append(f'<line x1="{LEFT}" x2="{W - RIGHT}" y1="{y(7.0085):.1f}" y2="{y(7.0085):.1f}" stroke="{SOFT}" stroke-dasharray="5 4"/>')
text(x(0.55), y(7.0085) + 14, 'Stage I setting, 7.0 A')
panel(380, 45, 'Trip signal', 0, 1, [(0, 'off'), (1, 'on')], trip, True)
t_trip = next(k for k in span if trip[k]) / FS
for t, name in ((0.5, 'Fault starts'), (t_trip, f'Trip, {(t_trip - 0.5) * 1000:.0f} ms later')):
    for a, b in ((50, 170), (225, 325), (380, 425)):
        out.append(f'<line x1="{x(t):.1f}" x2="{x(t):.1f}" y1="{a}" y2="{b}" stroke="{MARK}" stroke-width="1"/>')
    text(x(t) + 6, 442, name, INK, 13, w=600)
for k in range(5):
    t = 0.5 + k * 0.04
    text(x(t), 464, f'{k * 40} ms', a='middle')
text(LEFT, 490, 'Relay A in hardware simulation. Generated test signals. The breaker opens 40 ms after the trip.', size=12)
(ROOT / 'docs/images/trip.svg').write_text('\n'.join(out) + '\n</svg>\n', encoding='utf-8')
