"""Why teleprotection needs its own direction rule. Repeats the numbers in docs/findings.md."""
import math
import relay, scenarios as sc


class OriginalRule(relay.TripLogic):
    """Teleprotection follows stage IV directly, which accepts 'not reverse'."""
    def step(self, m, cfg, rx, ch_ok):
        super().step(m, dict(cfg, pott=0), rx, ch_ok)
        self.send = self.start[3]
        if self.send and cfg['pott'] and rx and ch_ok: self.trip, self.recl = 1, 0
        return self.trip


def study(name, logic, hold):
    keep, relay.TripLogic, relay.TELE_HOLD = (relay.TripLogic, relay.TELE_HOLD), logic, hold
    wrong, times = 0, []
    for step in range(32):
        rows = sc.run(sc.SEQUENCE[:4], 5.5, sc.AP, sc.BP, angle=step * math.pi / 16)
        for col in (9, 11):
            trips = [t for t, kind in sc.edges([r[col] for r in rows]) if kind == 'trip']
            wrong += len(trips) != 1
            times.append((trips[0] - 0.5) * 1000)
    relay.TripLogic, relay.TELE_HOLD = keep
    print(f'{name:<34} false trips in {wrong:>2} of 64 runs   correct trip in {min(times):.1f} to {max(times):.1f} ms')


if __name__ == '__main__':
    study('original rule (not reverse)', OriginalRule, 8)
    for hold in (1, 3, 5, 8): study(f'definite forward for {hold} sample(s)', relay.TripLogic, hold)
