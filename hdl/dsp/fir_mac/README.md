# fir_mac: Folded Polyphase FIR

Filters I/Q samples with a few DSP48s, each used on several clocks per output. One block serves as a plain FIR, an interpolator, a decimator, a resampler, or a timing-recovery matched filter, with coefficients loaded at runtime.

| | |
| --- | --- |
| RTL | [`fir_mac.sv`](fir_mac.sv) |
| Bit-exact model | [`dsplib/fir.py`](../../../python/src/dsplib/fir.py); coefficients from [`dsplib/fir_design.py`](../../../python/src/dsplib/fir_design.py) |
| Tests | [`test_fir_mac.py`](test_fir_mac.py) (cocotb vs the model), [`test_fir_model.py`](../../../python/tests/test_fir_model.py) (model vs SciPy and exact fractions) |
| Synthesis | [`synth.toml`](synth.toml): results in [Synthesis](#synthesis) |

## Algorithm

The coefficients form a bank of `ARMS` filters of `TAPS` taps each. Every output uses one arm $`a`$, chosen when it starts:

```math
y = \mathrm{round}\!\left(\frac{1}{2^S}\sum_{t=0}^{T-1} h_a[t]\; x[n-t]\right)
```

where $`x[n]`$ is the newest sample and $`S`$ = `SHIFT`. The sum is exact and rounded once, with ties to even, so the error is at most half an output LSB and has no DC bias.

Pushing a sample and starting an output are separate, which is what makes it several blocks in one:

| Use | Push a sample | Start an output on |
| --- | --- | --- |
| Plain FIR | with every start | arm 0 |
| Interpolate by $`L`$ | with every $`L`$th start | arms 0 … $`L-1`$ in turn |
| Decimate by $`M`$ | $`M`$ times per start | arm 0 |
| Matched filter with timing recovery | as they arrive | the arm the timing loop picks |

To change coefficients while running, use twice the arms and load the half that isn't in use (`TAPS`, `SYM` and `ODD_SHORT` then have to suit both).

## Folding

`N_MAC` multipliers per rail share the multiplies, so an output takes `CLKS` = ⌈`TAPS` / `N_MAC`⌉ clocks, or half that with [symmetric taps](#symmetric-taps). The next output can start right after that.

A folded FIR usually spends one more DSP48 per rail on adding the multipliers' sums up. This one doesn't. Each multiplier accumulates its own `CLKS` products, and multiplier $`n+1`$ runs `CLKS` clocks behind multiplier $`n`$. So it starts exactly when the sum before it is finished, and takes that sum over the DSP48 cascade as its starting value:

```mermaid
flowchart LR
    half["half an LSB"] -->|"first tap"| p0
    subgraph m0["DSP48 #1: taps 0 … CLKS−1"]
        x0["x × h"] --> p0(("+ P"))
        p0 -->|"other taps"| p0
    end
    subgraph m1["DSP48 #2: taps CLKS … 2·CLKS−1"]
        x1["x × h"] --> p1(("+ P"))
        p1 -->|"other taps"| p1
    end
    p0 -->|"PCOUT → PCIN, first tap"| p1
    p1 -->|"drop S bits"| tie["clear LSB on a tie"] --> y[/"y"/]
```

Each multiplier has its own copy of the last `DEPTH` samples in LUT RAM, and its share of the coefficients in LUT RAM or a RAMB18. I and Q share both.

## Symmetric taps

When $`h[t] = h[T-1-t]`$, two samples share each coefficient. Adding them first halves the multiplies:

```math
y = \sum_{t \lt T/2} h[t]\,\bigl(x[n-t] + x[n-(T-1-t)]\bigr)
```

This is the symmetric MAC filter of Xilinx's [*DSP: Designing for Optimal Results*](https://www.xilinx.com/publications/archives/books/dsp.pdf) (Figure 4-7): read the samples from both ends at once and add them before the multiplier. The book's DSP48 needed that adder in fabric; the DSP48E1's own pre-adder does it here. The price is a second read port on the samples. In an odd-length arm the two reads meet at the middle tap, and one of them is cleared.

- `SYM = 1` for symmetric arms, `-1` for antisymmetric ones (differentiators, Hilbert filters).
- **Every arm must be symmetric by itself.** That holds for a filter without arms, and for an odd-length symmetric filter split into 2 arms, like the RRC ×2 interpolator: 21 taps become 11 and 10, both symmetric. `ODD_SHORT` says that odd arms are one tap shorter.
- **It doesn't hold for the matched filter's 32 arms.** The RRC behind them is symmetric, but each arm samples it off-centre, so an arm mirrors *another* arm. One output only uses one arm, so there is nothing to add first.

## Interface

| Parameter | Default | Meaning |
| --- | ---: | --- |
| `TAPS` | 18 | Taps per arm |
| `ARMS` | 32 | Coefficient sets |
| `N_MAC` | 2 | Multipliers (DSP48s) per rail |
| `SYM` | 0 | 1 if every arm is symmetric, -1 if antisymmetric |
| `ODD_SHORT` | 0 | With `SYM`: odd arms have `TAPS - 1` taps |
| `DATA_W` | 16 | Sample width. One DSP48E1 per multiply up to 25 bits, 24 with `SYM` |
| `COEF_W` | 16 | Coefficient width, up to 18 bits |
| `SHIFT` | 15 | LSBs to round off, 0 for full precision. `quantize` in `fir_design.py` returns the value that keeps the design's gain |
| `OUT_W` | `DATA_W+COEF_W+⌈log2 TAPS⌉-SHIFT` | Output width. The default holds any sum; a smaller value wraps if the result doesn't fit |
| `DEPTH` | power of 2 above `2*TAPS` | Samples kept. The default allows a push every clock. `TAPS` plus the most samples pushed in any `LATENCY` clocks is enough |
| `COEFS` | 0 | Coefficients at power-up, from `coef_init` in `fir.py` |
| `RELOAD` | 1 | 0 fixes the coefficients to `COEFS`, which saves LUTs |

| Port | Dir | Width | Meaning |
| --- | :---: | ---: | --- |
| `clk` | in | 1 | Clock |
| `rst` | in | 1 | Synchronous, active-high. Drops outputs in progress; samples and coefficients stay |
| `push`, `x_i`, `x_q` | in | 1, `DATA_W` | A sample |
| `start`, `arm` | in | 1, ⌈log2 `ARMS`⌉ | Start an output, at least `CLKS` clocks after the last one. A sample pushed on the same clock counts |
| `valid`, `y_i`, `y_q` | out | 1, `OUT_W` | The output, `LATENCY` = `N_MAC*CLKS + 6` cycles after its `start`, for one clock |
| `h_we`, `h_addr`, `h_data` | in | 1, –, `COEF_W` | Write a coefficient. `h_addr` = {arm, multiplier, k} is tap `multiplier*CLKS + k`; tap 0 meets the newest sample |

**Picking the structure.** `folded` in `fir.py` takes the coefficients and the clocks available per output, detects symmetry, and returns the parameters with the fewest DSP48s. `coef_writes` turns the coefficients into writes for that structure, and `coef_init` into a `COEFS` literal:

```python
bank = polyphase(quantize(rrc(beta=0.25, sps=2, span=10), 16)[0], 2)
folded(bank, clocks=4)  # {'TAPS': 11, 'ARMS': 2, 'N_MAC': 2, 'SYM': 1, 'ODD_SHORT': 1}
writes = coef_writes(bank, n_mac=2, sym=1, odd_short=1)
```

**Not supported:** skipping the zero taps of a half-band filter; that is the planned `halfband` block.

## Verification

- [`test_fir_mac.py`](test_fir_mac.py) runs 13 shapes on Verilator: the modem's transmit and receive filters, fixed coefficients, one multiplier at full precision, taps that don't divide evenly, an output every clock, the widest operands (48-bit sums), and odd, even and antisymmetric arms. Samples and coefficients are random, full-scale and tie-making. Starts come at the full rate and gapped, on random arms, with resets in mid-stream and coefficients reloaded in between. Each of the 23,276 outputs must match the model bit for bit at the exact latency, 6,943 of them on rounding ties (I and Q counted separately).
- [`test_fir_model.py`](../../../python/tests/test_fir_model.py) checks the model against SciPy's `upfirdn` and exact fractions, the RRC design for zero intersymbol interference, and the structure picker.
- **Pulse-shaping error:** the modem's quantized pair, 21 transmit taps and 18 receive taps at roll-off 0.25, gives 0.70% EVM. Truncating the pulses causes nearly all of it: 12-bit coefficients give the same.
- **Frequency response:** rounding the coefficients to 16 bits moves it by at most -86 dB (transmit) and -97 dB (receive), relative to the passband.

```
just test-hdl fir_mac   # every config
just synth fir_mac      # Vivado: refresh the section below
```

## Comparison with Xilinx's FIR Compiler

**Same numbers.** FIR Compiler's own simulation model and `dsplib.fir` filtered the same samples (random, full-scale, and impulses that land on rounding ties) with the modem's coefficients. All 28,798 output values are identical, 1,414 exact ties among them. The RTL matches `dsplib.fir` bit for bit, so it matches the IP.

**Size.** FIR Compiler 7.2 on the same part and Vivado version, after place & route, with 16-bit data and coefficients, I and Q, and convergent rounding:

| | DSP48 | LUT | FF | BRAM36 | Slack |
| --- | ---: | ---: | ---: | ---: | ---: |
| **Transmit: ×2, 21 taps, 9 clocks per input, 4 ns** | | | | | |
| `fir_mac` | **4** | **170** | **169** | 0 | 0.53 ns |
| FIR Compiler | 6 | 221 | 492 | 0 | 0.82 ns |
| `fir_mac`, fixed coefficients | **4** | 157 | **153** | 0 | 0.30 ns |
| FIR Compiler, fixed coefficients | 6 | **139** | 364 | 0 | 0.78 ns |
| `fir_mac` without `SYM`, 3 multipliers | 6 | 151 | 160 | 0 | 0.43 ns |
| **Receive: ÷2, 32 arms × 18 taps, 4 ns** | | | | | |
| `fir_mac`, 9 clocks per output | **4** | **84** | **60** | 1 | 0.48 ns |
| FIR Compiler, 10 clocks per output | 6 | 156 | 408 | 1 | 0.86 ns |
| FIR Compiler, fixed, 10 clocks per output | 6 | 126 | 296 | 1 | 0.61 ns |
| **Low rate: 41 symmetric taps, fixed, 25 clocks per sample, 5 ns** | | | | | |
| `fir_mac` | 2 | **132** | **89** | 0 | 1.13 ns |
| FIR Compiler | 2 | 137 | 254 | 0 | 2.23 ns |

- FIR Compiler uses the transmit taps' symmetry too, but spends a third DSP48 per rail on accumulating.
- With fixed transmit coefficients it uses 18 fewer LUTs than ours, for 2 more DSP48s and 211 more FFs.
- FIR Compiler includes AXI4-Stream ports, and needs whole clocks per input sample, so its receive filter gets one clock more per output than ours.

## Synthesis

Intended mapping:
- One DSP48E1 per multiplier and rail, with two registers on each input, M and P used. Vivado's log shows `(PCIN or P)+((D+A)*B)`: the pre-adder and the muxes that choose between P, the cascade and the rounding constant are the DSP48's own.
- Each rail's DSP48s sit next to each other in a column, joined by `PCOUT` → `PCIN`. The running sum only reaches fabric at the end, and there are no fabric carry chains (checked in the routed netlist).
- Block RAM coefficients use the RAM's output register. Banks as small as the transmit filter's go in LUT RAM.
- Ties are found in LUTs. Using the DSP48's pattern detector made Vivado route P out through fabric and back.

<!-- synth:begin hash=d262b7a7e197 -->
<!-- Generated by `just synth fir_mac`; edits between these markers are overwritten. -->

Vivado 2025.1 · `xc7z010clg225-1` · out-of-context synth + place & route · target 250 MHz (`clk` 4.0 ns) · source hash `d262b7a7e197`

| Config | Parameters | Slice LUTs | LUTRAM/SRL | FFs | CARRY4 | BRAM tiles | DSPs | WNS (ns) | Fmax (MHz) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `tx` | `TAPS=11 ARMS=2 N_MAC=2 SYM=1 ODD_SHORT=1 DEPTH=32` | 170 (0.97%) | 114 | 169 (0.48%) | 0 | 0 (0.00%) | 4 (5.00%) | +0.528 | 288 |
| `tx_fixed` | `TAPS=11 ARMS=2 N_MAC=2 SYM=1 ODD_SHORT=1 DEPTH=32 RELOAD=0 COEFS=256'h3849f096000005e9fe58ffbc000060b4fa2f04cd0000fc9b01ecff52` | 157 (0.89%) | 90 | 153 (0.43%) | 0 | 0 (0.00%) | 4 (5.00%) | +0.298 | 270 |
| `rx` | `TAPS=18 ARMS=32 N_MAC=2 SYM=0 ODD_SHORT=0 DEPTH=32` | 84 (0.48%) | 46 | 60 (0.17%) | 0 | 1 (1.67%) | 4 (5.00%) | +0.479 | 284 |

Hard blocks and worst setup path:

- `tx`: 2× DSP48E1 `AREG=1 BREG=2 CREG=0 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=1 USE_PATTERN_DETECT=NO_PATDET`; 2× DSP48E1 `AREG=1 BREG=2 CREG=1 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=1 USE_PATTERN_DETECT=NO_PATDET`; path `g_mac[1].g_sym.o_addr_reg_rep[0]/C` → `g_mac[1].p_q_reg[2]/A[20]`, 1 logic levels
- `tx_fixed`: 2× DSP48E1 `AREG=1 BREG=2 CREG=0 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=1 USE_PATTERN_DETECT=NO_PATDET`; 2× DSP48E1 `AREG=1 BREG=2 CREG=1 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=1 USE_PATTERN_DETECT=NO_PATDET`; path `g_mac[1].g_sym.o_addr_reg_rep[0]/C` → `g_mac[1].p_q_reg[2]/A[0]`, 1 logic levels
- `rx`: 2× RAMB18E1 `RAM_MODE=TDP READ_WIDTH_A=18 READ_WIDTH_B=18 DOA_REG=0 DOB_REG=1 INIT=zero`; 2× DSP48E1 `AREG=2 BREG=2 CREG=0 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=0 USE_PATTERN_DETECT=NO_PATDET`; 2× DSP48E1 `AREG=2 BREG=2 CREG=1 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=0 USE_PATTERN_DETECT=NO_PATDET`; path `g_mac[1].x_addr_reg_rep[1]/C` → `g_mac[1].p_i_reg[2]/A[0]`, 1 logic levels

Fmax ≈ 1/(T − WNS) is a lower bound: place & route stops improving once the target is met. Only reg-to-reg paths are timed; ports have no I/O constraints.
<!-- synth:end -->
