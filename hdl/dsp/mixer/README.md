# mixer: Complex Mixer

Shifts I/Q samples in frequency by a run-time tuning word, one sample per clock. It is an [`nco`](../nco/README.md) and a [`cmult`](../cmult/README.md): the frequency-shifting stage of a digital down or up converter (DDC/DUC), without their filters and rate change.

| | |
| --- | --- |
| RTL | [`mixer.sv`](mixer.sv), using [`nco.sv`](../nco/nco.sv) and [`cmult.sv`](../cmult/cmult.sv) |
| Bit-exact model | [`dsplib/mixer.py`](../../../python/src/dsplib/mixer.py) |
| Tests | [`test_mixer.py`](test_mixer.py) (cocotb vs the model), [`test_mixer_model.py`](../../../python/tests/test_mixer_model.py) (model vs ideal math) |
| Synthesis | [`synth.toml`](synth.toml): results in [Synthesis](#synthesis) |

## Algorithm

The NCO makes $`w[n] = e^{j\theta[n]}`$, whose phase advances by $`2\pi f`$ per sample, where $`f = \Delta\phi / 2^{N}`$ cycles per sample, $`\Delta\phi`$ = `phase_inc` and $`N`$ = `PHASE_W`. Up-conversion multiplies by it, and down-conversion by its [complex conjugate](https://john-gentile.com/kb/dsp/DDC_DUC.html):

```math
\text{up: } y[n] = x[n]\, w[n] \;\;(\text{shift by } +f),
\qquad
\text{down: } y[n] = x[n]\, w^*[n] \;\;(\text{shift by } -f)
```

A down-mixer is therefore tuned with the positive frequency of the channel it brings to 0 Hz. The conjugate costs nothing, because it only swaps adds and subtracts inside the DSP48s. `phase_inc` is modulo $`2^N`$, so a negative (two's complement) word shifts the other way in either mode.

An up- and a down-mixer given the same `phase_inc` sequence from reset use exactly conjugate tones. Up then down returns the original samples with no phase rotation, to within rounding.

**Real output.** A real DAC needs only $`\mathrm{Re}(y)`$. `REAL_ONLY=1` drops the other half of the multiply, leaving 2 DSP48s:

```math
\mathtt{i\_out} = x_i \cos\theta - x_q \sin\theta
```

**Scaling.** The mixer has unity gain and one bit of headroom, because rotating a full-scale corner ($`x_i`$ and $`x_q`$ both at full scale) can raise one output by $`\sqrt 2`$. With $`W`$ = `IN_W`, input full scale $`2^{W-1}`$ becomes $`2^{\mathtt{OUT\_W}-2}`$, and no input can overflow:

| `OUT_W` | Output |
| --- | --- |
| `IN_W+1` (default) | Same LSB weight as the input |
| larger, up to `IN_W+NCO_W` | Adds fraction bits, e.g. 12-bit ADC samples to 16 bits ahead of a decimating filter |
| smaller | Drops LSBs, e.g. 16-bit samples to a 12-bit DAC. A full-scale tone then peaks at half the DAC's range |

If `OUT_W > IN_W` and the input always stays inside the full-scale circle, $`|x| \le 2^{W-1} - 1`$, the top output bit only repeats the sign and can be dropped.

The product is rounded once, to nearest with ties to even, so the mixer adds no DC bias (see [`cmult`](../cmult/README.md#algorithm)). The NCO's peak of $`2^{\mathtt{NCO\_W}-1} - 1`$ makes the exact gain $`1 - 2^{-15}`$ at the default width, or −0.0003 dB.

**Spurs** come from the NCO's phase truncation, about 72 dBc for `ADDR_W=10`. `DITHER=1` turns them into noise ([details](../nco/README.md#algorithm)).

## Dataflow

Each input sample waits for its own NCO sample, so a new `phase_inc` takes effect on the sample after the one it arrives with, and gaps in `en` do not disturb the phase.

```mermaid
flowchart LR
    inc[/"phase_inc"/] --> nco["nco<br/>5 cycles"]
    en[/"en"/] --> nco
    x[/"i_in, q_in"/] --> dly["Delay<br/>5 cycles"]
    dly -->|"a"| mul["cmult<br/>CONJ_B = DOWN<br/>4 or 6 cycles"]
    nco -->|"b = cos + j sin"| mul
    nco -.->|"valid"| mul
    mul --> y[/"i_out, q_out, valid"/]
```

## Interface

| Parameter | Default | Meaning |
| --- | ---: | --- |
| `DOWN` | 1 | 1: down-convert, shift by $`-f`$. 0: up-convert, shift by $`+f`$ |
| `REAL_ONLY` | 0 | Compute `i_out` only, with 2 DSP48s whatever `NUM_MULT` is; `q_out` is 0 |
| `NUM_MULT` | 4 | 4, or 3 to save a DSP48 for more FFs and 2 more cycles; same results |
| `IN_W` | 16 | Input width. One DSP48E1 per multiply up to 25 bits (`NUM_MULT=4`) or 18 bits (`NUM_MULT=3`) |
| `OUT_W` | `IN_W+1` | Output width, see [Scaling](#algorithm) |
| `NCO_W` | 16 | NCO sample width; one DSP48E1 per multiply up to 18 bits |
| `PHASE_W`, `ADDR_W`, `DITHER` | 32, 10, 0 | As for [`nco`](../nco/README.md#interface) |

| Port | Dir | Width | Meaning |
| --- | :---: | ---: | --- |
| `clk` | in | 1 | Clock |
| `rst` | in | 1 | Synchronous, active-high. Returns the NCO to phase 0 and clears `valid` |
| `en` | in | 1 | A sample is on the inputs; may be gapped arbitrarily |
| `i_in`, `q_in` | in | `IN_W` | Signed input sample |
| `phase_inc` | in | `PHASE_W` | Tuning word $`\Delta\phi`$, sampled when `en` is high |
| `valid` | out | 1 | High 9 cycles after each `en`, or 11 with `NUM_MULT=3` |
| `i_out`, `q_out` | out | `OUT_W` | Signed output sample |

A down-mixer for a 12-bit ADC and a real-output up-mixer for a 12-bit DAC, both tuned to `f_c` (`phase_inc` = $`2^{32} f_c / f_s`$):

```systemverilog
mixer #(.DOWN(1), .IN_W(12), .OUT_W(16)) u_down (
    .clk, .rst, .en(adc_valid), .i_in(adc_i), .q_in(adc_q), .phase_inc,
    .valid(bb_valid), .i_out(bb_i), .q_out(bb_q)
);
mixer #(.DOWN(0), .REAL_ONLY(1), .IN_W(16), .OUT_W(12)) u_up (
    .clk, .rst, .en(tx_valid), .i_in(tx_i), .q_in(tx_q), .phase_inc,
    .valid(dac_valid), .i_out(dac), .q_out()
);
```

## Verification

- [`test_mixer.py`](test_mixer.py) runs on Verilator for down- and up-conversion with 4 and 3 multipliers, real-output up-conversion, and 12-bit-in, 16-bit-out down-conversion:
  - `mixer_bit_exact_and_latency` uses gapped `en`, tuning words including 0, Nyquist, negative and spur-prone values, and full-scale corner and random samples. Every output must match the model bit for bit at the exact latency.
  - `mixer_tone` mixes a full-scale tone. It must land at $`f_{in} \mp f`$ with an SFDR of at least 71 dBc, or 84 dBc dithered: the same limits as the NCO alone.
- [`test_mixer_model.py`](../../../python/tests/test_mixer_model.py) checks the model against ideal mixing at three output widths, to within its rounding error, and that up- then down-conversion returns the input.

```
just test-hdl mixer             # every config
PLOT=1 just test-hdl mixer      # ...and plot the tone captures
just synth mixer                # Vivado: refresh the section below
```

## Synthesis

Intended mapping:
- The NCO's sine table is one RAMB18E1, and each multiply is one DSP48E1. Rounding is inside the DSP48E1s that end each sum (`USE_PATTERN_DETECT=PATDET`).
- The input delay is SRL16Es. The rest of the fabric is the NCO, plus two more input registers with `NUM_MULT=3`.
- `NUM_MULT=3` is worth it only when DSP48s are the scarce resource.

<!-- synth:begin hash=5d931e68b695 -->
<!-- Generated by `just synth mixer`; edits between these markers are overwritten. -->

Vivado 2025.1 · `xc7z010clg225-1` · out-of-context synth + place & route · target 250 MHz (`clk` 4.0 ns) · source hash `5d931e68b695`

| Config | Parameters | Slice LUTs | LUTRAM/SRL | FFs | CARRY4 | BRAM tiles | DSPs | WNS (ns) | Fmax (MHz) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `down_m4` | `DOWN=1 REAL_ONLY=0 NUM_MULT=4 IN_W=16 OUT_W=17 DITHER=0` | 93 (0.53%) | 18 | 213 (0.61%) | 16 | 0.5 (0.83%) | 4 (5.00%) | +0.495 | 285 |
| `down_m3` | `DOWN=1 REAL_ONLY=0 NUM_MULT=3 IN_W=16 OUT_W=17 DITHER=1` | 123 (0.70%) | 26 | 311 (0.88%) | 24 | 0.5 (0.83%) | 3 (3.75%) | +0.587 | 293 |
| `up_m4` | `DOWN=0 REAL_ONLY=0 NUM_MULT=4 IN_W=16 OUT_W=17 DITHER=1` | 115 (0.65%) | 18 | 245 (0.70%) | 24 | 0.5 (0.83%) | 4 (5.00%) | +0.492 | 285 |
| `up_m3` | `DOWN=0 REAL_ONLY=0 NUM_MULT=3 IN_W=16 OUT_W=17 DITHER=0` | 101 (0.57%) | 26 | 295 (0.84%) | 16 | 0.5 (0.83%) | 3 (3.75%) | +0.660 | 299 |
| `up_real` | `DOWN=0 REAL_ONLY=1 NUM_MULT=4 IN_W=16 OUT_W=17 DITHER=0` | 92 (0.52%) | 18 | 181 (0.51%) | 16 | 0.5 (0.83%) | 2 (2.50%) | +0.717 | 305 |
| `down_12in` | `DOWN=1 REAL_ONLY=0 NUM_MULT=4 IN_W=12 OUT_W=16 DITHER=0` | 93 (0.53%) | 18 | 189 (0.54%) | 16 | 0.5 (0.83%) | 4 (5.00%) | +0.521 | 287 |

Hard blocks and worst setup path:

- `down_m4`: 2× DSP48E1 `AREG=2 BREG=1 CREG=0 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=0 USE_PATTERN_DETECT=NO_PATDET`; 2× DSP48E1 `AREG=2 BREG=2 CREG=1 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=0 USE_PATTERN_DETECT=PATDET`; 1× RAMB18E1 `RAM_MODE=TDP READ_WIDTH_A=18 READ_WIDTH_B=18 DOA_REG=1 DOB_REG=1 INIT=nonzero`; path `u_nco/cos_mag_reg[1]/C` → `u_nco/cos_out_reg[15]/D`, 5 logic levels
- `down_m3`: 1× DSP48E1 `AREG=2 BREG=2 CREG=0 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=1 USE_PATTERN_DETECT=NO_PATDET`; 1× DSP48E1 `AREG=2 BREG=2 CREG=1 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=1 USE_PATTERN_DETECT=PATDET`; 1× DSP48E1 `AREG=1 BREG=2 CREG=1 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=1 USE_PATTERN_DETECT=PATDET`; 1× RAMB18E1 `RAM_MODE=TDP READ_WIDTH_A=18 READ_WIDTH_B=18 DOA_REG=1 DOB_REG=1 INIT=nonzero`; path `i_d_reg[4][15]/C` → `u_mix/g_mult3.k_p_reg/D[17]`, 0 logic levels
- `up_m4`: 2× DSP48E1 `AREG=2 BREG=1 CREG=0 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=0 USE_PATTERN_DETECT=NO_PATDET`; 2× DSP48E1 `AREG=2 BREG=2 CREG=1 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=0 USE_PATTERN_DETECT=PATDET`; 1× RAMB18E1 `RAM_MODE=TDP READ_WIDTH_A=18 READ_WIDTH_B=18 DOA_REG=1 DOB_REG=1 INIT=nonzero`; path `u_nco/neg_reg[2][0]/C` → `u_nco/cos_out_reg[15]/D`, 5 logic levels
- `up_m3`: 1× DSP48E1 `AREG=2 BREG=2 CREG=0 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=1 USE_PATTERN_DETECT=NO_PATDET`; 2× DSP48E1 `AREG=2 BREG=2 CREG=1 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=1 USE_PATTERN_DETECT=PATDET`; 1× RAMB18E1 `RAM_MODE=TDP READ_WIDTH_A=18 READ_WIDTH_B=18 DOA_REG=1 DOB_REG=1 INIT=nonzero`; path `u_nco/neg_reg[2][0]/C` → `u_nco/cos_out_reg[15]/D`, 5 logic levels
- `up_real`: 1× DSP48E1 `AREG=2 BREG=1 CREG=0 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=0 USE_PATTERN_DETECT=NO_PATDET`; 1× DSP48E1 `AREG=2 BREG=2 CREG=1 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=0 USE_PATTERN_DETECT=PATDET`; 1× RAMB18E1 `RAM_MODE=TDP READ_WIDTH_A=18 READ_WIDTH_B=18 DOA_REG=1 DOB_REG=1 INIT=nonzero`; path `u_nco/neg_reg[2][1]/C` → `u_nco/sin_out_reg[15]/D`, 5 logic levels
- `down_12in`: 2× DSP48E1 `AREG=1 BREG=2 CREG=0 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=0 USE_PATTERN_DETECT=NO_PATDET`; 2× DSP48E1 `AREG=2 BREG=2 CREG=1 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=0 USE_PATTERN_DETECT=PATDET`; 1× RAMB18E1 `RAM_MODE=TDP READ_WIDTH_A=18 READ_WIDTH_B=18 DOA_REG=1 DOB_REG=1 INIT=nonzero`; path `u_nco/neg_reg[2][0]/C` → `u_nco/cos_out_reg[15]/D`, 5 logic levels

Fmax ≈ 1/(T − WNS) is a lower bound: place & route stops improving once the target is met. Only reg-to-reg paths are timed; ports have no I/O constraints.
<!-- synth:end -->
