"""Fault scenarios for two relays, one at each end of the line.

The fault times follow the team's REPEAT VISION run. The current sizes are chosen here to sit
in the right place against each setting. They are not recordings from that simulation.
"""
import math
from collections import namedtuple
from relay import *

BREAKER = 0.04          # seconds for a breaker to open or close
CHANNEL = ticks(0.02)   # teleprotection delay
TAU = 0.05              # decay of the DC offset in fault current
Fault = namedtuple('Fault', 't0 t1 a b internal')   # a, b: (3I0 in primary amps, 'F'orward or 'R'everse)

SEQUENCE = [
    Fault(0.50, 0.80, (4000, 'F'), (900, 'F'), True),     # on the protected line, clears by itself
    Fault(3.00, 3.15, (1700, 'F'), (800, 'R'), False),    # next line past S2
    Fault(4.00, 4.15, (3500, 'R'), (400, 'F'), False),    # next line past S1
    Fault(5.00, 5.30, (60, 'F'), (40, 'F'), False),       # distant line
    Fault(5.60, 8.00, (4000, 'F'), (900, 'F'), True),     # permanent
]
WEAK = [Fault(0.5, 2.0, (1180, 'F'), (300, 'F'), True)]   # high-resistance fault


class End:
    """What one relay sees: load current, fault current and a breaker that takes time to move."""
    def __init__(self, cfg, load, angle):
        self.r, self.load, self.angle = Relay(cfg), load, angle
        self.closed, self.moved, self.since = True, 0.0, None
        self.tx, self.trip = [], []

    def breaker(self, t):
        want = not (self.trip and self.trip[-1])
        if want == self.closed: self.moved = t
        elif t - self.moved >= BREAKER - 1e-9: self.closed, self.moved = want, t

    def samples(self, t, seen, volts_rms):
        w = 2 * math.pi * 50 * t + self.angle
        if not self.closed: seen = None
        if seen is None: self.since = None
        elif self.since is None: self.since = t
        ph = [self.load / CT * math.sqrt(2) * math.cos(w - k * 2 * math.pi / 3) * self.closed for k in range(3)]
        u = 0.0
        if seen:
            size, way = seen
            w0 = 2 * math.pi * 50 * self.since + self.angle
            ph[0] += size / CT * math.sqrt(2) * (math.cos(w) - math.cos(w0) * math.exp(-(t - self.since) / TAU))
            u = volts_rms * math.sqrt(2) * math.cos(w + math.radians(263 if way == 'F' else 83))
        return [clip16(x / I_FULL * 32768) for x in ph] + [clip16(u / U_FULL * 32768)]


def run(faults, length, cfg_a, cfg_b, ch_ok=lambda t: 1, angle=0.7, load=500):
    """Closed loop: a trip opens the breaker, which removes the current. Returns one row per sample."""
    a, b, rows = End(cfg_a, load, angle), End(cfg_b, load, angle + math.pi), []
    for k in range(ticks(length)):
        t = k / FS
        f = next((f for f in faults if f.t0 <= t < f.t1), None)
        a.breaker(t); b.breaker(t)
        sa = a.samples(t, f and f.a, 20.0)
        sb = b.samples(t, f and f.b, 20.0)
        ok = ch_ok(t)
        rxa, rxb = (x.tx[k - CHANNEL] if k >= CHANNEL else 0 for x in (b, a))
        for end, s, rx in ((a, sa, rxa), (b, sb, rxb)):
            trip, tx = end.r.step(*s, rx, ok)
            end.trip.append(trip); end.tx.append(tx)
        rows.append((*sa, *sb, ok, a.trip[-1], a.tx[-1], b.trip[-1], b.tx[-1]))
    return rows


def edges(trip):
    """[(time, 'trip' or 'reclose'), ...]"""
    return [(k / FS, 'trip' if v else 'reclose')
            for k, (p, v) in enumerate(zip([0] + list(trip), trip)) if p != v]


A, A2, B = settings(SET_A), settings(SET_A_ADJUSTED), settings(SET_B)
AP, BP = settings(SET_A, pott=1), settings(SET_B, pott=1)
CASES = {   # name: (faults, seconds, set A, set B, channel health)
    'sequence':      (SEQUENCE, 8.6, A, B, lambda t: 1),
    'tele_healthy':  (SEQUENCE, 5.5, AP, BP, lambda t: 1),
    'tele_failed':   (SEQUENCE[:1], 1.0, AP, BP, lambda t: 0),
    'weak_original': (WEAK, 2.0, A, B, lambda t: 1),
    'weak_adjusted': (WEAK, 2.0, A2, B, lambda t: 1),
}


def check(name, a, b):
    """Behaviour each case must show, judged from the trip signals alone. Returns a list of problems."""
    bad, ea, eb = [], edges(a), edges(b)
    def need(ok, msg):
        if not ok: bad.append(f'{name}: {msg}')
    def kinds(e): return [k for _, k in e]
    def within(end, e, i, start, lo, hi):
        need(len(e) > i and lo <= round(e[i][0] - start, 6) <= hi,
             f'{end} event {i} not {lo}..{hi} s after {start}: {e}')
    if name == 'sequence':
        for end, e in (('A', ea), ('B', eb)):
            need(kinds(e) == ['trip', 'reclose', 'trip', 'reclose', 'trip'], f'{end} wrong events {e}')
            within(end, e, 0, 0.5, 0.100, 0.125)
            within(end, e, 2, 5.6, 0.100, 0.125)
            if len(e) == 5:
                for i in (1, 3): within(end, e, i, e[i - 1][0], 2.0, 2.1)
                within(end, e, 4, e[3][0] + BREAKER, 0.100, 0.125)
    elif name == 'tele_healthy':
        for end, e in (('A', ea), ('B', eb)):
            need(kinds(e) == ['trip', 'reclose'], f'{end} wrong events {e}')
            within(end, e, 0, 0.5, 0.020, 0.045)
    elif name == 'tele_failed':
        for end, e in (('A', ea), ('B', eb)): within(end, e, 0, 0.5, 0.100, 0.125)
    elif name == 'weak_original': within('A', ea, 0, 0.5, 1.15, 1.18)
    elif name == 'weak_adjusted': within('A', ea, 0, 0.5, 0.80, 0.83)
    return bad
