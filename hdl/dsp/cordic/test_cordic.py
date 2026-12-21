"""cocotb testbench for cordic.sv against the bit-exact dsplib.cordic model.

just test-hdl cordic            # every config below
PLOT=1 just test-hdl cordic     # also open time/frequency plots of the tone captures
"""

import cocotb
import numpy as np
import pytest
from cocotb.clock import Clock
from cocotb.triggers import ReadOnly, RisingEdge
from dsplib import sim
from dsplib.cordic import cordic, error_bound
from dsplib.plot import save_capture
from dsplib.spectral import sfdr_db

N_FFT = 4096
TONE_INC = 0x0123_4567  # tone phase step for PHASE_W = 32 (scaled for others); off-bin


def cfg() -> tuple[int, int, int, bool]:
    p = sim.dut_params()
    return p["W"], p["PHASE_W"], p["ITERATIONS"], bool(p["VECTORING"])


def model(x, y, z):
    w, phase_w, n, vectoring = cfg()
    return cordic(x, y, z, w, phase_w, n, vectoring)


async def run_stimulus(dut, stim):
    """Drive (en, x, y, z) one per cycle after reset. Returns the enabled cycles, and the
    cycles and (x, y, z) outputs of every valid output."""
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    dut.rst.value = 1
    dut.en.value = 0
    dut.x_in.value = dut.y_in.value = dut.z_in.value = 0
    for _ in range(3):
        await RisingEdge(dut.clk)
    dut.rst.value = 0

    out_cycles, out = [], []

    async def monitor():
        cycle = 0
        while True:
            await RisingEdge(dut.clk)
            await ReadOnly()
            cycle += 1  # outputs registered at edge k are seen in cycle k+1
            if dut.valid.value:
                out_cycles.append(cycle)
                out.append(
                    (
                        dut.x_out.value.to_signed(),
                        dut.y_out.value.to_signed(),
                        dut.z_out.value.to_unsigned(),
                    )
                )

    cocotb.start_soon(monitor())
    for en, x, y, z in stim:
        dut.en.value = en
        dut.x_in.value = int(x)
        dut.y_in.value = int(y)
        dut.z_in.value = int(z)
        await RisingEdge(dut.clk)
    dut.en.value = 0
    latency = cfg()[2] + 4  # ITERATIONS + 4: must match cordic.sv
    for _ in range(latency + 1):
        await RisingEdge(dut.clk)

    in_cycles = [i for i, s in enumerate(stim) if s[0]]
    return np.array(in_cycles), np.array(out_cycles), np.array(out).reshape(-1, 3)


@cocotb.test()
async def cordic_bit_exact_and_latency(dut):
    """Every pairing of corner vectors (full-scale corners, axes, tiny, zero) with angles on and
    either side of each quadrant boundary, then random samples, with gapped enables: every
    output must match the model bit for bit and arrive exactly ITERATIONS + 4 cycles after
    its enable."""
    w, phase_w, n, _ = cfg()
    fs, q = 1 << (w - 1), 1 << (phase_w - 2)
    rng = np.random.default_rng(0)
    vectors = [
        (-fs, -fs),
        (-fs, fs - 1),
        (fs - 1, -fs),
        (fs - 1, fs - 1),
        (-fs, 0),
        (0, -fs),
    ]
    vectors += [
        (fs - 1, 0),
        (0, fs - 1),
        (0, 0),
        (1, 0),
        (-1, 0),
        (0, 1),
        (0, -1),
        (3, -2),
    ]
    angles = [k * q + d for k in range(4) for d in (-1, 0, 1)]
    xyz = [(x, y, z % 2**phase_w) for x, y in vectors for z in angles]
    xyz += zip(
        rng.integers(-fs, fs, 1500).tolist(),
        rng.integers(-fs, fs, 1500).tolist(),
        rng.integers(0, 2**phase_w, 1500, dtype=np.uint64).tolist(),
    )
    # every sample twice: back to back, then with 75% of cycles enabled
    stim = [(1, *s) for s in xyz] + [(int(rng.random() < 0.75), *s) for s in xyz]

    in_cycles, out_cycles, out = await run_stimulus(dut, stim)

    en_xyz = np.array([s[1:] for s in stim if s[0]], dtype=np.int64)
    expect = np.stack(model(*en_xyz.T), axis=1)
    assert len(out) == len(expect), f"got {len(out)} outputs, expected {len(expect)}"
    np.testing.assert_array_equal(out_cycles - in_cycles, n + 4, "output timing")
    np.testing.assert_array_equal(out, expect, "x_out, y_out, z_out")


@cocotb.test()
async def cordic_tone(dut):
    """A continuous tone, bit-exact against the model, with SFDR at least what the model's
    error bound guarantees (the largest spur can't exceed the largest error).
    Rotation: rotate (A, 0) by a ramping angle, as an NCO would.
    Vectoring: take magnitude and phase of a rounded tone, then rebuild it from them."""
    w, phase_w, n, vectoring = cfg()
    amp = (1 << (w - 1)) - 1
    inc = TONE_INC >> (32 - phase_w)
    ramp = (np.arange(N_FFT, dtype=np.uint64) * inc) % 2**phase_w
    xy_bound, phase_bound = error_bound(amp, w, phase_w, n)
    if vectoring:
        tone = amp * np.exp(2j * np.pi * ramp.astype(float) / 2**phase_w)
        x, y, z = np.round(tone.real), np.round(tone.imag), np.zeros(N_FFT)
        # rounding the input tone, then measuring its magnitude and angle
        err = np.sqrt(0.5) + xy_bound + (amp + 1) * phase_bound
    else:
        x, y, z = np.full(N_FFT, amp), np.zeros(N_FFT), ramp
        err = np.sqrt(2) * xy_bound
    min_sfdr = 20 * np.log10(amp / err) - 1  # 1 dB for the window's scalloping

    _, _, out = await run_stimulus(dut, list(zip([1] * N_FFT, x, y, z)))

    if vectoring:
        sig = out[:, 0] * np.exp(2j * np.pi * out[:, 2] / 2**phase_w)
    else:
        sig = out[:, 0] + 1j * out[:, 1]
    sfdr = sfdr_db(sig)
    save_capture(
        "tone",
        sig,
        mode="vectoring" if vectoring else "rotation",
        sfdr=round(sfdr, 1),
        min_sfdr=round(min_sfdr, 1),
    )
    dut._log.info(f"SFDR {sfdr:.1f} dBc (min {min_sfdr:.1f})")
    expect = np.stack(
        model(x.astype(np.int64), y.astype(np.int64), z.astype(np.int64)), 1
    )
    np.testing.assert_array_equal(out, expect)
    assert sfdr >= min_sfdr


CONFIGS = {  # W=16 at the default ITERATIONS = W + 2; then a narrower, shorter pipeline
    "rot16": {"W": 16, "PHASE_W": 32, "ITERATIONS": 18, "VECTORING": 0},
    "vec16": {"W": 16, "PHASE_W": 32, "ITERATIONS": 18, "VECTORING": 1},
    "rot12": {"W": 12, "PHASE_W": 24, "ITERATIONS": 12, "VECTORING": 0},
    "vec12": {"W": 12, "PHASE_W": 24, "ITERATIONS": 12, "VECTORING": 1},
}


@pytest.mark.parametrize("tag", CONFIGS)
def test_cordic(tag):
    sim.run("cordic", parameters=CONFIGS[tag], tag=tag)
