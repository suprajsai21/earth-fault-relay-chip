# Earth-fault relay chip

A power-line protection relay designed as digital hardware in SystemVerilog. It uses the settings my team chose for a 220 kV line beside a nuclear plant, in the project that won [2nd place at Atomic Hack India 2026](https://github.com/suprajsai21/atomic-hack-winner).

When a line touches the ground, the relay must open the right breaker within a fraction of a second, and stay quiet for faults anywhere else.

![Map of the relay placed on an FPGA, with its three blocks in different colours](docs/images/chip.svg)

*The relay on an iCE40 FPGA, drawn from the tools' real placement. Each small bar is one logic cell.*

## Results

| | |
|---|---|
| **Fault on the protected line** | Both ends trip in 108 ms, inside the 100 to 125 ms target |
| **With teleprotection** | Both ends trip in 26 to 27 ms |
| **Fault on either neighbouring line** | No false trip |
| **Fault on a distant line** | No false trip |
| **Permanent fault** | Trips, recloses after 2 s, trips again |
| **Size on an iCE40 HX8K FPGA** | 2,460 of 7,680 logic cells and 2 RAM blocks |
| **Speed on that FPGA** | Up to 61 MHz. It needs 16 MHz |

Trip times come from simulating the hardware with generated fault signals. Size and speed come from the FPGA tools' reports. It hasn't been run on a physical board.

This is the first fault, seen by relay A:

![Relay A during a fault: it trips 108 ms after the fault starts](docs/images/trip.svg)

## How it works

```mermaid
flowchart LR
  S[SPI port<br/>1600 samples a second] --> A[Add Ia + Ib + Ic<br/>= 3I0]
  S --> V[3U0]
  A --> F[50 Hz filter]
  V --> F
  F --> M{Bigger than<br/>the setting?}
  F --> D{Fault in front?}
  M --> T[Four stage timers]
  D --> T
  T --> L[Trip latch] --> B[Breaker]
  D --> P[Teleprotection] <--> O[Relay at the other end]
  P --> L
```

| Stage | Set A | Set B | Delay |
|---|---|---|---|
| I | 2803 A | 622 A | 0.10 s |
| II | 1632 A | 103 A | 0.45 s |
| III | 1255 A, or 1100 A for high renewables | 79 A | 0.80 s |
| IV | 204 A | 75 A | 1.15 s |

Three choices keep it small:

- **One multiplier does everything.** There are 10,000 clocks between samples and the work takes about 600.
- **No square root.** It compares squared values instead.
- **No angle calculation.** The direction test is whether one number is positive.

## A problem I found

With teleprotection on, a relay could trip *after* a fault on the next line had cleared. For a moment the voltage reading was too small to judge direction while the current reading was still high. Our original model had the same weakness, hidden because teleprotection wasn't connected to the breakers there. The fix took false trips from 20 of 64 test runs to 0. [Full explanation](docs/findings.md)

## How it was checked

| Check | What it covers |
|---|---|
| Python reference model | Whole fault sequence at 16 fault angles, teleprotection on and off |
| Filter against the model | 4,800 samples, exact match, including full-scale signals |
| Trip logic against the model | 36,000 random steps, exact match |
| Two relays together | 5 scenarios, including a failed teleprotection channel |
| Through the chip's pins | 31 checks: lost samples, a missing phase, wrong-length messages, an unconfigured relay |
| Formal proof | Six safety rules on the trip logic, for every possible input |

One proved rule: a stage can't cause a trip unless its condition held for its full delay.

## Run it yourself

Install Python 3 and [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build/releases) (free). Unpack it to `eda/oss-cad-suite` in your home folder, or set `OSS_CAD_SUITE` to where it is. Then:

```
python run.py
```

It takes about two minutes. To run one part, add its name: `lint`, `model`, `measure`, `trip`, `faults`, `top`, `formal` or `fpga`.

To redraw the pictures, run `python model/draw_chip.py` and `python model/draw_waveform.py` afterwards.

## Files

- [`rtl/`](rtl): the hardware. Start with [`measure.sv`](rtl/measure.sv) and [`trip_logic.sv`](rtl/trip_logic.sv)
- [`model/`](model): the Python reference and fault scenarios
- [`tb/`](tb) and [`formal/`](formal): tests and proofs
- [`docs/design.md`](docs/design.md): the design and the alternatives considered
- [`docs/interview-guide.md`](docs/interview-guide.md): each idea explained

## Limits

- This is a study, not a relay for a real grid.
- Fault signals are generated. The fault times follow our REPEAT VISION run, but I chose the current sizes to test each setting.
- Measuring transformers are treated as ideal.
- It recloses every time, with no limit on attempts. A real relay would stop after one or two.
- A current sitting exactly on a setting can keep restarting that stage's timer.
- There is no chip layout yet.

## Credits

The relay logic comes from the hackathon organisers' ШЭ2607 016 model. The settings are the work of Team VALs, three students from RMK Engineering College. This hardware version was built with AI help (Claude).
