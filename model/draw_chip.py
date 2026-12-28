"""Draws docs/images/chip.svg: where the FPGA tools placed each part of the relay. Run `python run.py fpga` first."""
import json, re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
T, X0, Y0, W, H = 16, 24, 24, 900, 592            # tile size, die position, picture size
GROUPS = [   # block name at the start of the cell name, colour, title, what it does
    ('u_relay.u_trip.', '#e76624', 'Decide', ['Stage timers, trip latch,', 'teleprotection']),
    ('u_relay.',        '#338ced', 'Measure', ['50 Hz filter, multiplier,', 'size and direction checks']),
    ('',                '#00a888', 'Connect', ['SPI port and', 'setting registers']),
]
HELPER, RAM, INK, SOFT = '#8a8a8a', '#efefef', '#efefef', '#9c9c9c'

cells = json.loads((ROOT / 'build/placed.json').read_text())['modules']
cells = next(iter(cells.values()))['cells']
used = {c: [] for _, c, *_ in GROUPS} | {HELPER: []}
rams, pins = [], []
left = lambda x: X0 + x * T
top = lambda y: Y0 + (33 - y) * T                 # row 0 is at the bottom of the chip
for name, cell in cells.items():
    x, y, kind = re.match(r'X(\d+)/Y(\d+)/(\w+)', cell['attributes']['NEXTPNR_BEL']).groups()
    x, y = int(x), int(y)
    if cell['type'] == 'ICESTORM_LC':
        colour = HELPER if name.startswith('$nextpnr') else next(c for p, c, *_ in GROUPS if name.startswith(p))
        k = int(kind[2:])
        used[colour].append((left(x) + 1 + (k % 2) * 7, top(y) + 1 + (3 - k // 2) * 3.6))
    elif cell['type'] == 'ICESTORM_RAM': rams.append((left(x), top(y + 1) if y % 2 else top(y)))
    elif cell['type'] == 'SB_IO': 
        side = -4 if kind == 'io0' else 4         # two pins share each edge tile
        pins.append((left(x) + side * (y in (0, 33)), top(y) - side * (x in (0, 33))))
total = sum(map(len, used.values()))

out = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}" font-family="Segoe UI, Helvetica, Arial, sans-serif" role="img" '
       f'aria-label="Map of the relay placed on an iCE40 HX8K FPGA: {total} logic cells in three blocks, Measure, Decide and Connect">',
       f'<rect width="{W}" height="{H}" fill="#191919"/>',
       f'<rect x="{X0}" y="{Y0}" width="{34 * T}" height="{34 * T}" rx="6" fill="#101010" stroke="#4a4a4a"/>']
tiles = lambda xs: ''.join(f'M{left(x) + .5} {top(y) + .5}h{T - 1}v{T - 1}h-{T - 1}z' for x in xs for y in range(1, 33))
out.append(f'<path fill="#1e1e1e" d="{tiles([x for x in range(1, 33) if x not in (8, 25)])}"/>')
out.append(f'<path fill="#2b2b2b" d="{tiles([8, 25])}"/>')
for colour, spots in used.items():
    out.append(f'<path fill="{colour}" d="{"".join(f"M{x:g} {y:g}h6v2.8h-6z" for x, y in spots)}"/>')
for x, y in rams: out.append(f'<rect x="{x + 1}" y="{y + 1}" width="{T - 2}" height="{2 * T - 2}" fill="{RAM}"/>')
for x, y in pins: out.append(f'<rect x="{x + 5}" y="{y + 5}" width="6" height="6" fill="none" stroke="{RAM}" stroke-width="1.5"/>')

px, y = X0 + 34 * T + 32, 48
def text(s, size=14, colour=SOFT, weight=400, dx=0, gap=20):
    global y
    out.append(f'<text x="{px + dx}" y="{y}" fill="{colour}" font-size="{size}" font-weight="{weight}">{s}</text>'); y += gap
text('Earth-fault relay chip', 21, INK, 600, gap=26)
text('Real placement on an iCE40 HX8K FPGA', gap=44)
for _, colour, title, lines in (GROUPS[1], GROUPS[0], GROUPS[2]):
    out.append(f'<rect x="{px}" y="{y - 13}" width="16" height="16" rx="3" fill="{colour}"/>')
    text(f'{title}: {len(used[colour]):,} cells', 16, INK, 600, 28, 22)
    for l in lines: text(l, dx=28)
    y += 18
out.append(f'<rect x="{px + 3}" y="{y - 14}" width="10" height="18" fill="{RAM}"/>')
text(f'{len(rams)} RAM blocks: the last 32 samples', dx=28, gap=26)
out.append(f'<rect x="{px + 4}" y="{y - 9}" width="6" height="6" fill="none" stroke="{RAM}" stroke-width="1.5"/>')
text(f'{len(pins)} pins', dx=28, gap=26)
out.append(f'<rect x="{px + 4}" y="{y - 8}" width="8" height="6" fill="{HELPER}"/>')
text(f'{len(used[HELPER])} helper cells added by the tools', dx=28, gap=44)
text(f'{total:,} of 7,680 logic cells used', 16, INK, 600, gap=24)
text('Each small bar is one logic cell.')
text('Dark squares are unused.')
(ROOT / 'docs/images/chip.svg').write_text('\n'.join(out) + '\n</svg>\n', encoding='utf-8')
print(total, {k: len(v) for k, v in used.items()}, rams)
