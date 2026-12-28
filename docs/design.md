# Earth-fault relay chip: design

Status: **built**. Changes made along the way are in [findings.md](findings.md).

## Why

To turn the relay logic from our Atomic Hack 2026 simulation into a digital hardware design, small enough to understand completely and tested well enough to trust its results.

## What it does

One relay for one end of the line. Two copies, set A and set B, are tested together.

```
 Ia Ib Ic ──► add ──► 3I0 ─┐
                           ├─► 50 Hz filter ─► size check ──► 4 stage ─► trip ─► breaker
 3U0 ──────────────────────┘        └───────► direction ───► timers     latch    trip
                                                  │                       ▲
                                                  └─► signal to other end │
                       signal from other end ─► teleprotection (optional) ┘
```

### Rules, taken from `normal_case.rpt`

| Stage | Set A (secondary A) | Set B (secondary A) | Delay | Direction condition |
|---|---|---|---|---|
| I | 7.0085 | 1.5545 | 0.10 s | forward |
| II | 4.0790 | 0.2568 | 0.45 s | forward |
| III | 3.1377 (2.75 in the adjusted group) | 0.1975 | 0.80 s | forward, or not reverse |
| IV | 0.5088 | 0.1875 | 1.15 s | forward, or not reverse |

- **Forward:** 3I0 ≥ 0.1 A, 3U0 ≥ 1 V, and angle(3U0) − angle(3I0) within ±90° of 263°.
- **Reverse:** the same, around 83°.
- A stage's timer restarts from zero if its condition drops out.
- Any stage trips the breaker. The trip latch resets after 2 s (auto-reclose).
- **Teleprotection:** send a signal when stage IV picks up and the fault has read definitely forward for 5 ms. Trip when this end is sending, the other end's signal has arrived, and the channel is healthy. The 5 ms forward rule was added during the build. In the original model teleprotection wasn't connected to the breakers, so here it is a setting that is **off by default**.

## How it works inside

- **Sampling:** 1600 samples a second, 32 per 50 Hz cycle, 16 bits. Every delay is then a whole number of samples: 160, 720, 1280, 1840, 3200 for the 2 s reset.
- **Filter:** a one-cycle sliding Fourier filter at 50 Hz. It uses whole-number arithmetic, so errors don't build up over time.
- **Size check:** compares squared values, which avoids a square root.
- **Direction:** a ±90° window is the same as asking whether one number is positive, so no angle is ever calculated.
- **One shared multiplier:** at a 16 MHz clock there are 10,000 clock cycles per sample, so one multiplier can do all the work. This keeps the design small.
- **Safety:** if samples stop arriving, the relay blocks tripping and raises an alarm.
- **Connections:** one SPI port carries samples and settings. Trip, alarm and teleprotection have their own pins.

## Checked already

A throwaway Python model of this filter, using the real settings:

| Check | Result |
|---|---|
| Size error at the lowest threshold (0.1 A) | 1.03% worst |
| Size error at stage I, set A (7.0085 A) | 0.02% worst |
| Size error with the grid at 49 to 51 Hz | 1.1% worst |
| Sign test against a true angle test | no disagreement, in 0.5° steps |
| Time to notice a fault, from 1.05 to 4 times the setting | 2.5 to 20.6 ms |
| Brief over-reading from DC offset in fault current | 15.5% worst |

So stage I should trip about 103 to 121 ms after a fault. The REPEAT VISION model gave 112 and 110 ms.

## Approaches considered

| Approach | Good | Bad |
|---|---|---|
| **A. Purpose-built logic, one shared multiplier (chosen)** | Small, exact timing, every part explainable | Needs a careful control sequence |
| B. Everything in parallel, with an angle calculator (CORDIC) | Simpler control, answers in fewer clocks | Much larger, and the speed is wasted at 1600 samples a second |
| C. Small processor running relay software | Easy to change | Mostly a software project, and harder to prove safe |

## How it will be tested

1. **Python reference model.** The hardware must match it bit for bit.
2. **Block tests**, written before each block.
3. **Whole-relay tests** following the model's fault sequence: internal fault, faults on both neighbouring lines, distant fault, permanent fault with reclose, the settings-group change, and teleprotection with a healthy and a failed channel.
4. **Formal proofs** on the trip logic: for example, it never trips without a stage timing out or a valid teleprotection trip, and never while the sample alarm is on.
5. **Synthesis:** real size and speed figures for an FPGA, copied from tool reports.

Done means all of these pass from one command, and stage I trips between 100 and 125 ms in the internal-fault test.

## What the repo will contain

SystemVerilog source, tests, the Python model, automatic checks for GitHub, a README with waveforms and real figures, and an interview guide that explains each block. The README will say that the relay logic came from the organisers' ШЭ2607 016 model, credit Team VALs for the settings, and say that AI helped build this version.

## Not included

- **Chip layout** (SkyWater 130 nm). A later step, once this works.
- The RISC-V processor and async FIFO.
- Use on a real grid. Measuring transformers are treated as ideal, and there is no protection against a noisy current sitting exactly on a threshold.

## Calls made without asking

- Sample rate, 16-bit samples, full scale of 100 A and 400 V peak, 16 MHz clock, SPI.
- **Test signals are generated in Python.** The `.rpt` files hold the model but not its recorded graphs. If the graph data is exported from REPEAT VISION, the tests can replay it too.
