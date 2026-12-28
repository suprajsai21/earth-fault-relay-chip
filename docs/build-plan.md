# Build plan

**Goal:** the relay in [design.md](design.md), working in simulation, with its trip logic formally proved and FPGA size and speed measured.
**Method:** Python model first. Each hardware block is compared with it, bit for bit. Everything runs from `python run.py`.

| # | Block | File | Proved by |
|---|---|---|---|
| 1 | Reference model and fault scenarios | `model/relay.py`, `model/scenarios.py` | `python run.py model` |
| 2 | Multiplier, filter, size and direction checks | `rtl/mul_seq.sv`, `rtl/measure.sv` | `run.py measure`: random and full-scale samples |
| 3 | Stage timers, trip latch, teleprotection | `rtl/trip_logic.sv` | `run.py trip`: random inputs. `run.py formal`: proofs |
| 4 | One complete relay | `rtl/relay_core.sv` | `run.py faults`: two relays, full fault sequence |
| 5 | SPI port, registers, top level | `rtl/spi_port.sv`, `rtl/relay_top.sv` | `run.py top` |
| 6 | FPGA size and speed | `rtl/relay_top.sv` | `run.py fpga` |

**Fixed numbers:** 1600 samples/s, 32-sample window, cosine table scaled by 2^14, filter output shifted right 12. One setting unit is 1/64 of a sample step, peak.

**Awkward inputs that must be tested:** full-scale samples, samples that stop, a sample frame with a missing channel, a sample arriving while busy, an SPI frame of the wrong length, and a relay that was never configured (it must not trip).
