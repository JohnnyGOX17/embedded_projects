# cmult: Complex Multiplier

Multiplies two complex samples per clock, $`p = ab`$ or $`p = ab^*`$, and rounds the result without DC bias. It uses 4 or 3 DSP48s (2 if only the real part is needed), and the rounding is done inside them.

| | |
| --- | --- |
| RTL | [`cmult.sv`](cmult.sv) |
| Bit-exact model | [`dsplib/cmult.py`](../../../python/src/dsplib/cmult.py) |
| Tests | [`test_cmult.py`](test_cmult.py) (cocotb vs the model), [`test_cmult_model.py`](../../../python/tests/test_cmult_model.py) (model vs exact fractions) |
| Synthesis | [`synth.toml`](synth.toml): results in [Synthesis](#synthesis) |

## Algorithm

With $`a = a_i + j a_q`$, $`b = b_i + j b_q`$ and $`S`$ = `SHIFT`, the output is the exact product, scaled and rounded once:

```math
p = \mathrm{round}\!\left(\frac{a\,b}{2^S}\right)
\quad\text{or, with } \mathtt{CONJ\_B}=1,\quad
p = \mathrm{round}\!\left(\frac{a\,b^*}{2^S}\right)
```

**Four multipliers** (`NUM_MULT=4`) compute the product directly. Each output is two DSP48s joined by the dedicated cascade:

```math
p_i = a_i b_i - a_q b_q, \qquad p_q = a_q b_i + a_i b_q
```

**Three multipliers** (`NUM_MULT=3`) share one term $`k`$ between the outputs. The DSP48 pre-adders form the sums and differences:

```math
k = (a_i - a_q)\, b_q, \qquad p_i = a_i (b_i - b_q) + k, \qquad p_q = a_q (b_i + b_q) + k
```

Both compute the same exact integers before rounding, so their results are bit-identical.

**Conjugation is free.** $`b^*`$ negates $`b_q`$, which only swaps adds and subtracts already inside the DSP48s. Nothing is negated in fabric, so $`b_q = -2^{B_W-1}`$ needs no special case.

**Convergent rounding.** Dropping $`S`$ bits truncates toward $`-\infty`$, a DC bias of half an output LSB. Adding $`2^{S-1}`$ first rounds to nearest but always sends ties up, leaving a smaller bias of $`2^{-(S+1)}`$ LSB on uniform data. That is worse when $`S`$ is small or an operand is a power of two, since ties are then common. Sending ties to the nearest *even* value removes it:

1. Add $`2^{S-1}`$ to the full-precision sum. This is a constant on the C port of the DSP48 that starts the sum.
2. A tie now has all $`S`$ low bits equal to 0. The DSP48's pattern detector compares them, in the same cycle as the sum.
3. On a tie, clear the output's LSB. This is the only fabric logic: one LUT per output.

## Dataflow

`NUM_MULT=4`, one of the two outputs ($`p_i`$; $`p_q`$ swaps $`a_i`$ and $`a_q`$ and adds):

```mermaid
flowchart LR
    subgraph d1["DSP48 #1"]
        m0["a_i × b_i<br/>regs 1, 2"] --> s0(("+<br/>reg 3"))
        half["C = 2^(S−1)"] --> s0
    end
    subgraph d2["DSP48 #2"]
        m1["a_q × b_q<br/>regs 1, 2, 3"] --> s1(("−<br/>reg 4"))
        s1 -.-> pat["pattern detect:<br/>low S bits = 0?"]
    end
    s0 -->|"PCOUT → PCIN"| s1
    s1 -->|"drop S bits"| lsb["clear LSB on a tie<br/>1 LUT"]
    pat -.->|"tie"| lsb
    lsb --> p[/"p_i"/]
```

`NUM_MULT=3`:

```mermaid
flowchart LR
    subgraph d1["DSP48 #1"]
        k["k = (a_i − a_q) × b_q + 2^(S−1)<br/>regs 1–4"]
    end
    subgraph d2["DSP48 #2"]
        re["a_i × (b_i − b_q) + k<br/>pattern detect<br/>regs 3–6"]
    end
    subgraph d3["DSP48 #3"]
        im["a_q × (b_i + b_q) + k<br/>pattern detect<br/>regs 3–6"]
    end
    k -->|"C port"| re
    k -->|"C port"| im
    re --> p_i[/"p_i"/]
    im --> p_q[/"p_q"/]
```

## Interface

| Parameter | Default | Meaning |
| --- | ---: | --- |
| `A_W` | 16 | Width of `a_i`, `a_q`. One DSP48E1 per multiply up to 25 bits (`NUM_MULT=4`) or 18 bits (`NUM_MULT=3`) |
| `B_W` | 16 | Width of `b_i`, `b_q`. One DSP48E1 per multiply up to 18 bits |
| `SHIFT` | 15 | Product LSBs to round off, $`0 \le S \lt A_W + B_W`$; 0 keeps full precision |
| `OUT_W` | `A_W+B_W+1-SHIFT` | Output width. The default holds any product; a smaller value wraps if the result does not fit |
| `NUM_MULT` | 4 | 4, or 3 to save a DSP48 for more FFs and 2 more cycles |
| `CONJ_B` | 0 | Multiply by $`b^*`$ |
| `REAL_ONLY` | 0 | Compute `p_i` only, with 2 DSP48s whatever `NUM_MULT` is; `p_q` is 0 |

| Port | Dir | Width | Meaning |
| --- | :---: | ---: | --- |
| `clk` | in | 1 | Clock |
| `rst` | in | 1 | Synchronous, active-high. Clears the `valid` pipeline only |
| `en` | in | 1 | A sample is on the inputs; may be gapped arbitrarily |
| `a_i`, `a_q` | in | `A_W` | Signed operand $`a`$ |
| `b_i`, `b_q` | in | `B_W` | Signed operand $`b`$ |
| `valid` | out | 1 | High 4 cycles after each `en`, or 6 with `NUM_MULT=3` |
| `p_i`, `p_q` | out | `OUT_W` | Signed product. Bits come straight from the DSP48 output register, except the LSB, which passes one LUT |

## Verification

- [`test_cmult.py`](test_cmult.py) runs on Verilator for both architectures, conjugated and not, real-only, the widest operands, and `SHIFT` of 0, 3, 15 and 17. Stimulus is every pairing of full-scale corners, 0 and ±1, random samples, and operands chosen to land on exact ties, with 75% of cycles enabled. Every output must match the model bit for bit at the exact latency, and the test fails if the stimulus produced too few ties.
- [`test_cmult_model.py`](../../../python/tests/test_cmult_model.py) checks the model against exact fractions, and that the rounding error sums to exactly 0 over whole periods of the rounding pattern.

```
just test-hdl cmult     # every config
just synth cmult        # Vivado: refresh the section below
```

## Synthesis

Intended mapping:
- One DSP48E1 per multiply, with input, M and P registers all used. `NUM_MULT=4` uses the P cascade; `NUM_MULT=3` uses the pre-adders (`USE_DPORT=1`) and C registers.
- The DSP48E1 that ends each sum shows `USE_PATTERN_DETECT=PATDET`, meaning the tie check is in the DSP48.
- Fabric holds only the tie LUT per output and the `valid` pipeline. `NUM_MULT=3` adds two registers on each input, to wait for $`k`$.

<!-- synth:begin hash=fee37da61898 -->
<!-- Generated by `just synth cmult`; edits between these markers are overwritten. -->

Vivado 2025.1 · `xc7z010clg225-1` · out-of-context synth + place & route · target 250 MHz (`clk` 4.0 ns) · source hash `fee37da61898`

| Config | Parameters | Slice LUTs | LUTRAM/SRL | FFs | CARRY4 | BRAM tiles | DSPs | WNS (ns) | Fmax (MHz) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `m4` | `A_W=16 B_W=16 SHIFT=15 NUM_MULT=4 CONJ_B=0 REAL_ONLY=0` | 2 (0.01%) | 0 | 4 (0.01%) | 0 | 0 (0.00%) | 4 (5.00%) | +1.669 | 429 |
| `m3` | `A_W=16 B_W=16 SHIFT=15 NUM_MULT=3 CONJ_B=0 REAL_ONLY=0` | 2 (0.01%) | 0 | 134 (0.38%) | 0 | 0 (0.00%) | 3 (3.75%) | +1.067 | 341 |
| `real` | `A_W=16 B_W=16 SHIFT=15 NUM_MULT=4 CONJ_B=0 REAL_ONLY=1` | 1 (0.01%) | 0 | 4 (0.01%) | 0 | 0 (0.00%) | 2 (2.50%) | +1.669 | 429 |
| `m4_wide` | `A_W=25 B_W=18 SHIFT=17 NUM_MULT=4 CONJ_B=0 REAL_ONLY=0` | 2 (0.01%) | 0 | 4 (0.01%) | 0 | 0 (0.00%) | 4 (5.00%) | +1.667 | 429 |
| `m3_wide` | `A_W=18 B_W=18 SHIFT=17 NUM_MULT=3 CONJ_B=0 REAL_ONLY=0` | 2 (0.01%) | 0 | 150 (0.43%) | 0 | 0 (0.00%) | 3 (3.75%) | +0.970 | 330 |

Hard blocks and worst setup path:

- `m4`: 2× DSP48E1 `AREG=1 BREG=1 CREG=0 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=0 USE_PATTERN_DETECT=NO_PATDET`; 2× DSP48E1 `AREG=2 BREG=2 CREG=1 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=0 USE_PATTERN_DETECT=PATDET`; path `g_mult4.g_out[0].p0_reg/CLK` → `sum[0]/PCIN[0]`, 0 logic levels
- `m3`: 1× DSP48E1 `AREG=1 BREG=2 CREG=0 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=1 USE_PATTERN_DETECT=NO_PATDET`; 2× DSP48E1 `AREG=2 BREG=2 CREG=1 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=1 USE_PATTERN_DETECT=PATDET`; path `g_mult3.bi_reg[1][7]/C` → `sum[0]/D[7]`, 0 logic levels
- `real`: 1× DSP48E1 `AREG=1 BREG=1 CREG=0 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=0 USE_PATTERN_DETECT=NO_PATDET`; 1× DSP48E1 `AREG=2 BREG=2 CREG=1 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=0 USE_PATTERN_DETECT=PATDET`; path `g_mult4.g_out[0].p0_reg/CLK` → `sum[0]/PCIN[0]`, 0 logic levels
- `m4_wide`: 2× DSP48E1 `AREG=1 BREG=1 CREG=0 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=0 USE_PATTERN_DETECT=NO_PATDET`; 2× DSP48E1 `AREG=2 BREG=2 CREG=1 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=0 USE_PATTERN_DETECT=PATDET`; path `g_mult4.g_out[1].p0_reg/CLK` → `sum[1]/PCIN[0]`, 0 logic levels
- `m3_wide`: 1× DSP48E1 `AREG=1 BREG=2 CREG=0 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=1 USE_PATTERN_DETECT=NO_PATDET`; 2× DSP48E1 `AREG=2 BREG=2 CREG=1 MREG=1 PREG=1 USE_MULT=MULTIPLY USE_DPORT=1 USE_PATTERN_DETECT=PATDET`; path `g_mult3.bq_reg[1][13]/C` → `sum[1]/D[13]`, 0 logic levels

Fmax ≈ 1/(T − WNS) is a lower bound: place & route stops improving once the target is met. Only reg-to-reg paths are timed; ports have no I/O constraints.
<!-- synth:end -->
