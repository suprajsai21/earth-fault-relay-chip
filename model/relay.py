"""Bit-exact reference model of the relay. The hardware must match this exactly."""
import math

N = 32                 # samples per 50 Hz cycle
FS = 1600              # samples per second
COEF_BITS = 14
TELE_HOLD = 8          # teleprotection needs a definite forward reading for this many samples (5 ms)
SHIFT = 12             # filter output is shifted right by this
I_FULL, U_FULL = 100.0, 400.0   # peak amps / volts (secondary) at sample value 32768
CT = 2000 / 5
COS = [round(math.cos(2 * math.pi * k / N) * (1 << COEF_BITS)) for k in range(N)]


def amps(rms):  return round(rms * math.sqrt(2) / I_FULL * 32768 * 64)
def volts(rms): return round(rms * math.sqrt(2) / U_FULL * 32768 * 64)
def coef(x):    return round(x * (1 << COEF_BITS))
def ticks(sec): return round(sec * FS)
def clip16(x):  return max(-32768, min(32767, round(x)))


def settings(pickups, delays=(0.10, 0.45, 0.80, 1.15), pott=0, enable=1):
    a = math.radians(263)
    return dict(enable=enable, pott=pott, pickup=[amps(p) for p in pickups],
                min_i=amps(0.1), min_u=volts(1.0), dir_cos=coef(math.cos(a)), dir_sin=coef(math.sin(a)),
                delay=[ticks(d) for d in delays], reclose=ticks(2.0))


SET_A = (7.0085, 4.0790, 3.1377, 0.5088)
SET_A_ADJUSTED = (7.0085, 4.0790, 2.75, 0.5088)     # stage III lowered to 1100 A primary
SET_B = (1.5545, 0.2568, 0.1975, 0.1875)


class Measure:
    """One-cycle Fourier filter, then size and direction checks."""
    def __init__(self):
        self.buf_i, self.buf_u = [0] * N, [0] * N
        self.n = self.count = 0
        self.ir = self.ii = self.ur = self.ui = 0

    def step(self, i0, u0, cfg):
        n, c, s = self.n, COS[self.n], COS[(self.n + 8) % N]     # cos, -sin
        di, du = i0 - self.buf_i[n], u0 - self.buf_u[n]
        self.buf_i[n], self.buf_u[n] = i0, u0
        self.ir += di * c; self.ii += di * s
        self.ur += du * c; self.ui += du * s
        self.n = (n + 1) % N
        self.count = min(N, self.count + 1)
        ir, ii, ur, ui = (v >> SHIFT for v in (self.ir, self.ii, self.ur, self.ui))
        mag_i, mag_u = ir * ir + ii * ii, ur * ur + ui * ui
        kc, ks = cfg['dir_cos'], cfg['dir_sin']
        rr, ri = (ur * kc + ui * ks) >> COEF_BITS, (ui * kc - ur * ks) >> COEF_BITS
        dot = rr * ir + ri * ii
        return dict(ready=int(self.count == N),
                    over=[int(p != 0 and mag_i >= p * p) for p in cfg['pickup']],
                    polar=int(mag_i >= cfg['min_i'] ** 2 and mag_u >= cfg['min_u'] ** 2),
                    pos=int(dot > 0), neg=int(dot < 0))


class TripLogic:
    def __init__(self):
        self.cnt, self.timeout = [0] * 4, [0] * 4
        self.trip = self.recl = self.cause = 0
        self.start = [0] * 4
        self.hold = self.send = 0

    def step(self, m, cfg, rx, ch_ok):
        live = m['ready'] and cfg['enable']
        fwd, rev = m['polar'] and m['pos'], m['polar'] and m['neg']
        ok = [fwd, fwd, fwd or not rev, fwd or not rev]
        self.start = [int(bool(live and m['over'][k] and ok[k])) for k in range(4)]
        for k in range(4):
            if not self.start[k]: self.cnt[k] = self.timeout[k] = 0
            elif self.cnt[k] >= cfg['delay'][k]: self.timeout[k] = 1
            else: self.cnt[k] += 1
        self.hold = min(TELE_HOLD, self.hold + 1) if self.start[3] and fwd else 0
        self.send = int(self.hold == TELE_HOLD)
        pott = int(bool(self.send and cfg['pott'] and rx and ch_ok))
        demand = [*self.timeout, pott]
        if any(demand):
            if not self.trip: self.cause = sum(b << k for k, b in enumerate(demand))
            self.trip, self.recl = 1, 0
        elif self.trip and live:
            self.recl += 1
            if self.recl >= cfg['reclose']: self.trip = self.recl = 0
        return self.trip


class Relay:
    def __init__(self, cfg):
        self.cfg, self.m, self.t = cfg, Measure(), TripLogic()

    def step(self, ia, ib, ic, u0, rx=0, ch_ok=1):
        self.t.step(self.m.step(ia + ib + ic, u0, self.cfg), self.cfg, rx, ch_ok)
        return self.t.trip, self.t.send
