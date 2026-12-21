# uart: Universal Asynchronous Receiver-Transmitter

A full-duplex serial port: characters in on one AXI4-Stream go out on `uart_tx`, and frames arriving on `uart_rx` come out on another, with parity, framing and overrun flags. The baud rate and frame format (5 to 8 data bits, none/odd/even parity, 1 or 2 stop bits) are set by parameters.

| | |
| --- | --- |
| RTL | [`uart.sv`](uart.sv) (top: baud and format checks), [`uart_tx.sv`](uart_tx.sv), [`uart_rx.sv`](uart_rx.sv) |
| Line model | [`dsplib/uart.py`](../../../python/src/dsplib/uart.py) |
| Tests | [`test_uart.py`](test_uart.py) (cocotb vs the model), [`test_uart_model.py`](../../../python/tests/test_uart_model.py) (model frame layout and parity) |
| Synthesis | [`synth.toml`](synth.toml): results in [Synthesis](#synthesis) |

## Frame

The line idles high. A frame is a start bit (low), `DATA_W` data bits LSB first, an optional parity bit, then 1 or 2 stop bits (high):

![UART frame: idle high, start bit, d[0] to d[7], optional parity, stop](uart.png)

Even parity makes the data and parity bits hold an even number of ones; odd parity makes it odd.

**Bit timing.** Every bit lasts $`N`$ clock cycles, the clock-to-baud ratio rounded to the nearest integer:

```math
N = \mathrm{round}\!\left(\frac{f_{clk}}{\mathrm{BAUD}}\right),
\qquad
e_{round} = \frac{|N \cdot \mathrm{BAUD} - f_{clk}|}{f_{clk}} \le 2\%
```

`uart.sv` refuses to elaborate if $`N < 8`$ or $`e_{round} > 2\%`$. 115200 baud from 100 MHz is $`N = 868`$ (0.01%); 921600 baud from the CMOD A7's 12 MHz is $`N = 13`$ (0.16%).

**Receiver tolerance.** The receiver finds the start bit's falling edge, then samples bit $`k`$ (start bit $`k = 0`$) about $`(k + \tfrac12) N`$ cycles later, to within a clock. The last bit it samples is the first stop bit, $`K = \mathtt{DATA\_W} + P + 1`$, where $`P`$ is 1 with parity, else 0. Each frame resynchronizes on its own start edge, so the sender's and receiver's bit periods may differ by a relative error $`e`$ up to about

```math
|e| < \frac{\tfrac12 - \tfrac1N}{K + 1}
```

That is about ±4.2% for 8N1 at $`N = 13`$, and ±5% for 8N1 at large $`N`$. Both ends' rounding errors and clock tolerances count against it.

## Dataflow

```mermaid
flowchart LR
    s[/"s_axis"/] --> load["Load frame<br/>start, data, parity, stop"]
    load --> shtx["Shift register<br/>one bit per N cycles"]
    shtx --> tx[/"uart_tx"/]
    rx[/"uart_rx"/] --> sync["2-FF synchronizer"]
    sync --> edge["Falling edge, then<br/>start bit still low<br/>at mid-bit?"]
    edge --> shrx["Sample each bit<br/>at mid-bit"]
    shrx --> chk["Parity and<br/>stop bit checks"]
    chk --> hold["Output register<br/>held until tready"]
    hold --> m[/"m_axis"/]
```

## Interface

| Parameter | Default | Meaning |
| --- | ---: | --- |
| `CLK_FREQ_HZ` | 100000000 | `clk` frequency $`f_{clk}`$ |
| `BAUD` | 115200 | Bits per second |
| `DATA_W` | 8 | Data bits per character, 5 to 8 |
| `PARITY` | 0 | 0 none, 1 odd, 2 even |
| `STOP_BITS` | 1 | 1 or 2. The receiver checks only the first stop bit; a second one is idle time to it |

`uart_tx` and `uart_rx` take `CLKS_PER_BIT` ($`N`$) in place of `CLK_FREQ_HZ` and `BAUD`, and can be used alone.

| Port | Dir | Width | Meaning |
| --- | :---: | ---: | --- |
| `clk` | in | 1 | Clock |
| `rst` | in | 1 | Synchronous, active-high. Idles both directions: `uart_tx` high, nothing pending |
| `s_axis_tdata` | in | `DATA_W` | Character to send |
| `s_axis_tvalid`, `s_axis_tready` | in, out | 1 | AXI4-Stream handshake. `tready` is high when idle and in the last cycle of the last stop bit, so a held `tvalid` sends frames back to back with no idle time |
| `m_axis_tdata` | out | `DATA_W` | Character received |
| `m_axis_tuser` | out | 3 | Flags for this character: bit 0 parity error, bit 1 framing error (first stop bit low), bit 2 overrun (characters were dropped just before this one) |
| `m_axis_tvalid`, `m_axis_tready` | out, in | 1 | AXI4-Stream handshake. `tvalid` rises a few cycles after the middle of the first stop bit |
| `uart_rx` | in | 1 | Line in; asynchronous to `clk` |
| `uart_tx` | out | 1 | Line out, straight from a register |

Behaviour at the edges:
- **Backpressure.** A received character waits in the output register until taken, and its `tdata`/`tuser` never change before then. A frame that completes while one is still waiting is dropped, and the next character delivered has the overrun flag set. Characters complete at most once per frame (7 to 12 bits), so a consumer that takes each within that time never loses one.
- **Glitches.** A low pulse on `uart_rx` shorter than half a bit is not a start bit: the receiver checks the line is still low at mid-start-bit and otherwise goes back to idle.
- **Break.** Holding the line low gives one character (0, framing error), not a stream of them: a new frame needs a falling edge.


## Verification

[`test_uart.py`](test_uart.py) runs on Verilator for three formats: `8n1` at 921600 baud from 12 MHz ($`N = 13`$, rounded from 13.02), `7e2` at $`N = 12`$, and `5o1` at $`N = 16`$. The monitor checks every cycle that held `m_axis` data never changes before its handshake.
- `uart_tx_frames` sends 16 characters back to back, then 32 with random idle gaps. `uart_tx` must match the model frames cycle for cycle, and back-to-back frames must be exactly one frame length apart.
- `uart_rx_baud_tolerance` sends 72 characters from a sender 3% fast, exact and 3% slow, with 0 to 2 idle bits between them. All must arrive, with no flags.
- `uart_rx_errors` sends a good character, a bad stop bit, a glitch of $`N/2 - 2`$ cycles, a 3-frame break, a bad parity bit (when parity is on) and another good character. Each must give exactly the expected character and flags.
- `uart_rx_overrun` holds `m_axis_tready` low through 3 characters. The first must wait unchanged, and the next delivered character must carry the overrun flag.
- `uart_loopback` wires `uart_tx` to `uart_rx` and streams 64 characters back to back while `m_axis_tready` toggles at random. All must come back intact.

[`test_uart_model.py`](../../../python/tests/test_uart_model.py) checks the model's frame layout, the parity bit for every 7-bit character, and the rounding of $`N`$.

```
just test-hdl uart            # all three formats
just synth uart               # Vivado: refresh the section below
```

## Synthesis

Intended mapping:
- Logic only: the bit-period counters, the bit counters and the two shift registers, with no block RAM or DSP48.
- The 2-FF input synchronizer carries `ASYNC_REG`, so Vivado places both flops in one slice and leaves them out of SRL inference.
- The worst path is a bit-period counter: the compare with $`N - 1`$ into the counter's synchronous reset. At $`N = 2170`$ (115200 baud from 250 MHz) it is 12 bits wide.

[`synth.toml`](synth.toml) asserts there is no BRAM or DSP48 and puts ceilings on LUTs and FFs.

<!-- synth:begin hash=344efa3cd7d8 -->
<!-- Generated by `just synth uart`; edits between these markers are overwritten. -->

Vivado 2025.1 · `xc7z010clg225-1` · out-of-context synth + place & route · target 250 MHz (`clk` 4.0 ns) · source hash `344efa3cd7d8`

| Config | Parameters | Slice LUTs | LUTRAM/SRL | FFs | CARRY4 | BRAM tiles | DSPs | WNS (ns) | Fmax (MHz) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `8n1` | `CLK_FREQ_HZ=250000000 BAUD=115200 DATA_W=8 PARITY=0 STOP_BITS=1` | 46 (0.26%) | 0 | 68 (0.19%) | 6 | 0 (0.00%) | 0 (0.00%) | +0.209 | 264 |
| `7e2` | `CLK_FREQ_HZ=250000000 BAUD=115200 DATA_W=7 PARITY=2 STOP_BITS=2` | 49 (0.28%) | 0 | 68 (0.19%) | 6 | 0 (0.00%) | 0 (0.00%) | +0.249 | 267 |

Hard blocks and worst setup path:

- `8n1`: no BRAM/DSP; path `u_rx/cnt_reg[2]/C` → `u_rx/cnt_reg[10]/R`, 3 logic levels
- `7e2`: no BRAM/DSP; path `u_tx/cnt_reg[10]/C` → `u_tx/cnt_reg[4]/R`, 3 logic levels

Fmax ≈ 1/(T − WNS) is a lower bound: place & route stops improving once the target is met. Only reg-to-reg paths are timed; ports have no I/O constraints.
<!-- synth:end -->
