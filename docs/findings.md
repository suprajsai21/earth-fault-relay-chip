# What building this turned up

## Teleprotection could trip the wrong breaker

**What happened.** With teleprotection switched on, relay B sometimes tripped about 16 ms after a fault on the *next* line had already been cleared. It did this before any hardware existed, in the Python model.

**Why.** In our REPEAT VISION model, the teleprotection signal follows stage IV. Stages III and IV start when the fault is "forward, *or not reverse*". That is a sensible backup rule for slow stages: if the voltage is too small to judge direction, they still work.

When a fault clears, both readings fade over one 20 ms cycle, but the voltage reading reached its 1 V limit before the current reading reached the stage IV setting. For a moment the direction was unknown, so "not reverse" became true. The other end's signal, delayed by 20 ms, was still arriving. Both conditions were met, so B tripped.

The timed stages never notice, because they wait at least 100 ms. Our original model never showed it, because its teleprotection output was plotted but not connected to the breakers.

**Fix.** Teleprotection now needs a *definite* forward reading for 8 samples in a row (5 ms). The timed stages are unchanged.

| Rule for teleprotection | False trips | Correct trip time |
|---|---|---|
| Original: forward, or not reverse | 20 of 64 | 21.9 to 26.9 ms |
| Definite forward, 1 sample | 8 of 64 | 21.9 to 26.9 ms |
| Definite forward, 3 samples | 4 of 64 | 23.1 to 28.1 ms |
| Definite forward, 5 samples | 0 of 64 | 24.4 to 29.4 ms |
| **Definite forward, 8 samples (used)** | **0 of 64** | **26.2 to 31.2 ms** |

Each row is 32 fault angles, seen by two relays. Run `python model/teleprotection_study.py` to repeat it. These are generated test signals, so the counts show the weakness exists. They don't predict how often it would happen on a real line.

## Smaller differences from the original model

- **Reclose time** counts from when the last reason to trip disappears, not from the trip itself. If a breaker is stuck, the relay therefore keeps asking it to open.
- **Lost samples** block tripping and raise an alarm. The original had no need for this.
