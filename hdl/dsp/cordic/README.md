# cordic: COordinate Rotation DIgital Computer

Rotates a vector by an angle, or finds a vector's magnitude and angle, using only shifts and adds: one micro-rotation per pipeline stage, one sample per clock. `VECTORING` selects the mode. Outputs are gain-compensated and one bit wider than the inputs, so no input can overflow them.

| | |
| --- | --- |
| RTL | [`cordic.sv`](cordic.sv) |
| Bit-exact model | [`dsplib/cordic.py`](../../../python/src/dsplib/cordic.py), including the error bounds below |
| Tests | [`test_cordic.py`](test_cordic.py) (cocotb vs the model), [`test_cordic_model.py`](../../../python/tests/test_cordic_model.py) (model vs ideal math, within the bounds) |
| Synthesis | [`synth.toml`](synth.toml): results in [Synthesis](#synthesis) |

## Algorithm

Symbols: $`W`$ = `W` (input width), $`N`$ = `ITERATIONS`, $`P`$ = `PHASE_W`. An angle $`z`$ is an unsigned $`P`$-bit fraction of a turn, $`\theta = 2\pi z / 2^P`$, the same format as the [NCO](../nco/README.md)'s phase. $`v = (x, y)`$ is the input vector.

**Modes.** Rotation (`VECTORING=0`) rotates $`v`$ by $`\theta`$:

```math
\begin{bmatrix} x_{out} \\ y_{out} \end{bmatrix}
= \begin{bmatrix} \cos\theta & -\sin\theta \\ \sin\theta & \cos\theta \end{bmatrix}
\begin{bmatrix} x_{in} \\ y_{in} \end{bmatrix},
\qquad z_{out} \approx 0
```

With $`(x_{in}, y_{in}) = (r, 0)`$ this converts polar to rectangular, $`(r\cos\theta, r\sin\theta)`$. With $`(A, 0)`$ and a ramping $`z_{in}`$ it is an NCO, and with I/Q in and an NCO's phase on $`z_{in}`$ it is a frequency shifter.

Vectoring (`VECTORING=1`) rotates $`v`$ onto the $`+x`$ axis, adding the angle it turned through to $`z`$:

```math
x_{out} = \sqrt{x_{in}^2 + y_{in}^2},
\qquad y_{out} \approx 0,
\qquad z_{out} = z_{in} + \frac{2^P}{2\pi}\,\operatorname{atan2}(y_{in}, x_{in}) \bmod 2^P
```

This converts rectangular to polar: the magnitude and phase of an I/Q sample, or (with $`z_{in}`$ held at 0) a phase detector.

**Micro-rotations.** A rotation by $`\alpha_i = \operatorname{atan}(2^{-i})`$ has $`\tan\alpha_i = 2^{-i}`$, so after factoring out $`\cos\alpha_i`$ it needs only shifts and adds. Stage $`i`$ rotates by $`d_i\,\alpha_i`$, where $`d_i = \pm 1`$:

```math
\begin{aligned}
x_{i+1} &= x_i - d_i\, 2^{-i}\, y_i \\
y_{i+1} &= y_i + d_i\, 2^{-i}\, x_i \\
z_{i+1} &= z_i - d_i\, \alpha_i
\end{aligned}
\qquad
d_i = \begin{cases}
\operatorname{sign}(z_i) & \text{rotation: drive } z \to 0 \\
-\operatorname{sign}(y_i) & \text{vectoring: drive } y \to 0
\end{cases}
```

with $`\operatorname{sign}(0) = +1`$. Each stage also stretches the vector by $`1/\cos\alpha_i = \sqrt{1 + 2^{-2i}}`$, whatever the direction, so after $`N`$ stages the gain is a constant:

```math
K_N = \prod_{i=0}^{N-1} \sqrt{1 + 2^{-2i}} \;\longrightarrow\; 1.6467602581\ldots
```

**Convergence and the fold.** The steps add up to $`\sum_i \alpha_i = 99.88°`$, and each $`\alpha_i`$ is at most the sum of the ones after it plus the last one. So any angle within $`\pm 99.88°`$ is reached to within the last step, $`|z_N| \le \alpha_{N-1} \approx 2^{-(N-1)}`$ rad. Stage 0 folds every input into $`\pm 90°`$ first, exactly, with no gain: it negates $`x`$ and $`y`$ and adds $`180°`$ to $`z`$ when

| Mode | Fold when | Test |
| --- | --- | --- |
| Rotation | $`\theta \in [90°, 270°)`$ | top two bits of $`z_{in}`$ differ |
| Vectoring | $`v`$ is in the left half-plane | $`x_{in} < 0`$ |

**Gain compensation.** The last stages multiply by a constant rounded to $`W + 1`$ fraction bits:

```math
C = \operatorname{round}\!\left(\frac{2^{W+1}}{K_N}\right)
```

That is 79594 for the defaults, an 18-bit signed operand, so each multiply is one DSP48.

**Fixed point.** Inputs get $`G = \lceil \log_2 N \rceil + 2`$ fractional guard bits, so each stage's shift truncates below the output LSB. They also get two integer guard bits, because the largest vector is $`|v| = \sqrt2\, 2^{W-1}`$ and the pipeline grows it by $`K_N`$, to $`K_N\sqrt2 \approx 2.33`$ times full scale. The datapath is $`W + 2 + G`$ bits: 25 for the defaults. Shifts are arithmetic (floor). The outputs are rounded half up:

```math
x_{out} = \left\lfloor \frac{x_N\, C + 2^{G+W}}{2^{G+W+1}} \right\rfloor,
\qquad |x_{out}|, |y_{out}| \lesssim \sqrt2\, 2^{W-1} < 2^W
```

so they fit in $`W + 1`$ bits for every input, including $`(-2^{W-1}, -2^{W-1})`$.

**Error bounds.** Each output's error, in output LSBs, is bounded by output rounding, the floor in every stage, the rounding of $`C`$, and the angle left over (the last step plus the atan table's rounding):

```math
|e_{x}|,\ |e_{y}|,\ |e_{|v|}| \;\le\; \tfrac12 + N\sqrt2\, 2^{-G} + |v| \left( K_N\, 2^{-(W+2)} + \epsilon_\theta \right),
\qquad
\epsilon_\theta = \operatorname{atan}\!\left(2^{-(N-1)}\right) + \frac{N\pi}{2^P}
```

```math
|e_\theta| \;\le\; \epsilon_\theta + \arcsin\!\left(\frac{N\sqrt2\, 2^{-G}}{|v|}\right) \ \text{rad} \quad \text{(vectoring angle)}
```

For the defaults ($`W = 16`$, $`N = 18`$, $`P = 32`$, so $`G = 7`$), at $`|v| = 2^{15}`$ the bounds are 1.16 LSB and $`1.4 \times 10^{-5}`$ rad (0.0008°). Over 200,000 random full-range samples, the model's largest errors are 0.84 LSB (rotation) and 0.61 LSB (magnitude). Across the tested configs, the worst error is 55% to 99% of its bound. `ITERATIONS` trades area and latency for the $`\epsilon_\theta`$ term: below about $`W + 2`$ it dominates at full scale.

## Dataflow

`en` flows down an $`N + 4`$-register path to `valid` (`LATENCY = ITERATIONS + 4`).

```mermaid
flowchart LR
    in[/"x_in, y_in, z_in"/] --> fold["Fold into +-90 deg<br/>negate x, y; z += 180 deg<br/>reg 0"]
    fold --> s0["Micro-rotation 0<br/>+-atan(1)"]
    s0 --> s1["Micro-rotation 1<br/>+-atan(1/2)"]
    s1 --> sd["..."]
    sd --> sn["Micro-rotation N-1<br/>regs 1 to N"]
    sn -->|"x, y"| areg["DSP48 input reg<br/>reg N+1"]
    areg --> mul["x C (= 1/K)<br/>MREG, reg N+2"]
    mul --> rnd["round to W+1 bits<br/>PREG, reg N+3"]
    rnd --> out[/"x_out, y_out"/]
    sn -->|"z"| zd["3-cycle delay"]
    zd --> zout[/"z_out"/]
```

## Interface

| Parameter | Default | Meaning |
| --- | ---: | --- |
| `W` | 16 | `x_in`/`y_in` width; `x_out`/`y_out` are $`W + 1`$ bits |
| `PHASE_W` | 32 | Angle width $`P`$ |
| `ITERATIONS` | `W + 2` | Micro-rotations $`N`$, $`1 \le N < P`$ |
| `VECTORING` | 0 | 0 rotation, 1 vectoring |

| Port | Dir | Width | Rotation | Vectoring |
| --- | :---: | ---: | --- | --- |
| `clk` | in | 1 | Clock | Clock |
| `rst` | in | 1 | Synchronous, active-high; clears the `valid` pipeline only | same |
| `en` | in | 1 | A sample is on the inputs; may be gapped arbitrarily | same |
| `x_in`, `y_in` | in | $`W`$ | Signed vector to rotate | Signed vector to measure |
| `z_in` | in | $`P`$ | Angle to rotate by | Angle offset, added to the result (0 for plain atan2) |
| `valid` | out | 1 | High exactly $`N + 4`$ cycles after each `en` | same |
| `x_out` | out | $`W + 1`$ | Signed rotated $`x`$ | Magnitude $`\lvert v \rvert`$ (never negative) |
| `y_out` | out | $`W + 1`$ | Signed rotated $`y`$ | Residual, $`\approx 0`$ |
| `z_out` | out | $`P`$ | Residual angle, $`\approx 0`$ | $`z_{in} + \operatorname{atan2}(y_{in}, x_{in})`$ |

Throughput is one sample per clock. Unused outputs cost nothing: leave `y_out` unconnected in vectoring mode and Vivado removes its DSP48, and likewise for `z_out` in rotation mode. The angle of $`(0, 0)`$ is undefined: vectoring gives magnitude 0 and a meaningless angle ($`z_{in}`$ + 99.88°, every stage turning the same way).

## Verification

- [`test_cordic.py`](test_cordic.py) runs on Verilator for both modes at $`W = 16`$, $`N = 18`$, $`P = 32`$ (`rot16`, `vec16`), and at $`W = 12`$, $`N = 12`$, $`P = 24`$ (`rot12`, `vec12`):
  - `cordic_bit_exact_and_latency` pairs 14 corner vectors (the full-scale corners, the axes, $`\pm1`$, $`(0, 0)`$) with angles on and either side of every quadrant boundary, then adds 1500 random samples. It sends them back to back, then again with 75% of cycles enabled. Every output must match `dsplib.cordic.cordic` bit for bit and arrive exactly $`N + 4`$ cycles after its `en`.
  - `cordic_tone` runs a 4096-sample tone at an off-bin frequency. Rotation turns $`(2^{W-1} - 1, 0)`$ by a phase ramp. Vectoring takes the magnitude and angle of a rounded tone, then rebuilds it as $`x_{out}\, e^{j\theta_{out}}`$. The output must be bit-exact, and its SFDR must be at least $`20\log_{10}(A / e_{max}) - 1`$ dB. Here $`e_{max}`$ is the error bound above (the largest spur cannot exceed the largest error), and 1 dB allows for the window. Measured: 112 dBc (`rot16`) and 114 dBc (`vec16`), against minimums of 85 and 82; 79 and 83 dBc at $`W = 12`$.
- [`test_cordic_model.py`](../../../python/tests/test_cordic_model.py) checks the model against floating-point rotation, `hypot` and `atan2`. It uses 50,000 random full-range samples plus tiny vectors and corners, for four $`(W, P, N)`$ configs, and every error must be within the bounds above. It also checks the atan table and $`K`$.

```
just test-hdl cordic          # all four configs
PLOT=1 just test-hdl cordic   # ...and plot the tone captures
just synth cordic             # Vivado: refresh the section below
```

## Synthesis

Intended mapping:
- Each of the $`N`$ micro-rotations is three add/subtracts in CARRY4 chains ($`x`$ and $`y`$ at 25 bits, $`z`$ at 32), selected by one direction bit.
- The gain compensation is two DSP48E1s ($`25 \times 18`$), each with its input (AREG), multiplier (MREG) and output (PREG) registers. An explicit input register keeps Vivado from pulling the last micro-rotation into the DSP's pre-adder, which leaves the A input unregistered and misses 250 MHz.
- The 3-cycle `z_out` delay and the `valid` pipeline become SRL16Es.
- The worst path is a micro-rotation: the direction bit fans out to about 80 LUTs, then goes through a 25-bit carry chain. That is the inherent limit of one micro-rotation per clock.

[`synth.toml`](synth.toml) asserts the DSP48E1 count exactly, forbids block RAM, and puts ceilings on LUTs and FFs.

<!-- synth:begin hash=9796c49008de -->
<!-- Generated by `just synth cordic`; edits between these markers are overwritten. -->

Vivado 2025.1 · `xc7z010clg225-1` · out-of-context synth + place & route · target 250 MHz (`clk` 4.0 ns) · source hash `9796c49008de`

| Config | Parameters | Slice LUTs | LUTRAM/SRL | FFs | CARRY4 | BRAM tiles | DSPs | WNS (ns) | Fmax (MHz) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `rot16` | `W=16 PHASE_W=32 ITERATIONS=18 VECTORING=0` | 1520 (8.64%) | 18 | 1558 (4.43%) | 390 | 0 (0.00%) | 2 (2.50%) | +0.216 | 264 |
| `vec16` | `W=16 PHASE_W=32 ITERATIONS=18 VECTORING=1` | 1351 (7.68%) | 18 | 1558 (4.43%) | 390 | 0 (0.00%) | 2 (2.50%) | +0.084 | 255 |

Hard blocks and worst setup path:

- `rot16`: 2× DSP48E1 `AREG=1 BREG=0 CREG=0 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=0`; path `g_stage[2].z_reg[3][31]/C` → `g_stage[3].x_reg[4][22]/D`, 7 logic levels
- `vec16`: 2× DSP48E1 `AREG=1 BREG=0 CREG=0 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=0`; path `g_stage[15].x_reg[16][16]/C` → `g_stage[16].y_reg[17][24]/D`, 8 logic levels

Fmax ≈ 1/(T − WNS) is a lower bound: place & route stops improving once the target is met. Only reg-to-reg paths are timed; ports have no I/O constraints.
<!-- synth:end -->
