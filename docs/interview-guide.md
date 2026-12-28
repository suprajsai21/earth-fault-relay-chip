# Explaining this project

Work through this with the code open. If you can't answer a question without looking, that is the part to study next.

## The 30-second version

"I took the earth-fault relay settings from my Atomic Hack project and designed the relay as digital hardware in SystemVerilog. It filters four signals, checks size and direction, and runs four trip timers. I checked it bit for bit against a Python model, proved the trip logic formally, and measured it on an FPGA flow. While testing teleprotection I found it could trip wrongly after a fault clears, and fixed it. I used AI help to build it."

## Follow one sample through the chip

1. `spi_port.sv` receives 32 bits. Four transfers make one sample.
2. `relay_core.sv` adds Ia + Ib + Ic. In a healthy line they cancel, so what's left is the earth-fault current 3I0.
3. `measure.sv` updates the 50 Hz filter, then works out size and direction.
4. `trip_logic.sv` updates four timers and decides whether to trip.

## Questions you should expect

**Why a Fourier filter?** It picks out the 50 Hz part and rejects DC and exact multiples of 50 Hz. The cost is a delay of up to one cycle, 20 ms.

**How is it updated without redoing 32 multiplications?** Only one sample changes. Multiply (new − old) by the right cosine and add. New and old use the same cosine because they're exactly one cycle apart.

**Doesn't the running sum drift?** No. It's all integers, so what goes in is later removed exactly. With floating point it would drift.

**Why no square root?** To test √(a² + b²) ≥ setting, compare a² + b² with setting². Both sides are positive, so the answer is the same.

**How do you get direction without an angle?** A dot product is |U||I|cos(angle). Cosine is positive exactly within ±90°. Rotate the voltage by 263° first, and the sign gives forward or reverse.

**Why one slow multiplier?** At 16 MHz there are 10,000 clocks per sample and the work takes about 600. A faster multiplier would sit idle and use more area.

**How does the multiplier work?** It looks at one bit of `b` per clock, adds `a` if the bit is 1, then shifts. The last step subtracts, because the top bit of a signed number has negative weight.

**How many bits do you need?** 16-bit samples, 18 for the sum of three, 19 for a difference. The running sum is 38 bits: at most 32 × 2¹⁷ × 2¹⁴ = 2³⁶, plus a sign bit, with one spare.

**What crosses between clocks?** The SPI pins, the other relay's signal, the channel-healthy signal and reset. Each goes through two or three flip-flops to deal with metastability.

**What did formal checking add?** Simulation tries some inputs. The proof covers all of them, for any length of run. For example: stage I can't cause a trip unless its condition held for its full delay.

**What is induction?** Show the rules hold at the start, then show that if they hold now they hold next clock. The hard part was finding extra facts linking the design's counters to the checker's counters.

**What was hardest?** The teleprotection false trip. See [findings.md](findings.md).

**What would you do next?** Replay recorded fault data, limit the number of reclose attempts, then take it to a SkyWater 130 nm layout.

## Try these yourself

1. Change the stage I delay test in `trip_logic.sv` from `>=` to `>`. Which checks fail, and why?
2. Make `allowed` ignore direction for stage I. Which proof rule catches it?
3. Add a reclose limit: after two attempts, stay open. Write the test first.
