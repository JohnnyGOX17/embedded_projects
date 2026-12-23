"""cocotb testbench for mixer.sv against the bit-exact dsplib.mixer model.

just test-hdl mixer            # batch (CI)
PLOT=1 just test-hdl mixer     # also open time/frequency plots of the captured output
"""

import cocotb
import numpy as np
import pytest
from cocotb.clock import Clock
from cocotb.triggers import ReadOnly, RisingEdge
from dsplib import sim
from dsplib.mixer import mixer
from dsplib.plot import save_capture
from dsplib.spectral import sfdr_db, spectrum_db

N_FFT = 16384
SPUR_INC = 0x0123_4567  # nonzero low bits -> worst-case phase-truncation spurs
F_IN = 0.1234  # input tone, cycles per sample


def latency() -> int:
    p = sim.dut_params()  # must match mixer.sv
    return 11 if p["NUM_MULT"] == 3 and not p["REAL_ONLY"] else 9


def model(i, q, inc) -> np.ndarray:
    p = sim.dut_params()
    return np.stack(
        mixer(
            i,
            q,
            inc,
            down=bool(p["DOWN"]),
            in_w=p["IN_W"],
            out_w=p["OUT_W"],
            real_only=bool(p["REAL_ONLY"]),
            dither=bool(p["DITHER"]),
        ),
        axis=1,
    )


async def run_stimulus(dut, stim):
    """Drive (en, i, q, phase_inc) one per cycle after reset. Returns the enabled cycles, and
    the cycles and (i, q) values of every valid output."""
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    dut.rst.value = 1
    dut.en.value = 0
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
                out.append((dut.i_out.value.to_signed(), dut.q_out.value.to_signed()))

    cocotb.start_soon(monitor())
    for en, i, q, inc in stim:
        dut.en.value = en
        dut.i_in.value = i
        dut.q_in.value = q
        dut.phase_inc.value = inc
        await RisingEdge(dut.clk)
    dut.en.value = 0
    for _ in range(latency() + 1):
        await RisingEdge(dut.clk)

    in_cycles = [n for n, s in enumerate(stim) if s[0]]
    return np.array(in_cycles), np.array(out_cycles), np.array(out).reshape(-1, 2)


@cocotb.test()
async def mixer_bit_exact_and_latency(dut):
    """Gapped enables, frequency changes including extremes and negative words, and full-scale
    corner and random samples: every output must match the model bit for bit and arrive
    exactly LATENCY cycles after its enable."""
    fs = 1 << (sim.dut_params()["IN_W"] - 1)
    rng = np.random.default_rng(0)
    incs = [0, 1, 2**31, 2**32 - 1, SPUR_INC, 2**32 - SPUR_INC]
    incs += rng.integers(0, 2**32, 4, dtype=np.uint64).tolist()
    stim = []
    for inc in incs:
        iq = rng.integers(-fs, fs, (400, 2))
        iq[:200] = rng.choice([-fs, fs - 1], (200, 2))
        stim += [(int(rng.random() < 0.75), i, q, inc) for i, q in iq.tolist()]

    in_cycles, out_cycles, out = await run_stimulus(dut, stim)

    _, i, q, inc = np.array([s for s in stim if s[0]], dtype=np.int64).T
    expect = model(i, q, inc)
    assert len(out) == len(expect), f"got {len(out)} outputs, expected {len(expect)}"
    np.testing.assert_array_equal(out_cycles - in_cycles, latency(), "output timing")
    np.testing.assert_array_equal(out, expect, "i_out, q_out")


@cocotb.test()
async def mixer_tone(dut):
    """A full-scale tone must land at F_IN -+ f (down/up) with the NCO's SFDR: phase-truncation
    limited to ~6.02 dB/bit undithered, at least 12 dB better dithered."""
    p = sim.dut_params()
    f = SPUR_INC / 2**32
    f_out = F_IN - f if p["DOWN"] else F_IN + f
    min_sfdr = 6.02 * 12 + (12 if p["DITHER"] else -1)  # 12 = the NCO's phase bits
    amp = (1 << (p["IN_W"] - 1)) - 1
    tone = amp * np.exp(2j * np.pi * F_IN * np.arange(N_FFT))
    i, q = np.rint(tone.real).astype(int), np.rint(tone.imag).astype(int)

    stim = [(1, *iq, SPUR_INC) for iq in zip(i.tolist(), q.tolist())]
    _, _, out = await run_stimulus(dut, stim)

    x = out[:, 0] if p["REAL_ONLY"] else out[:, 0] + 1j * out[:, 1]
    sfdr = sfdr_db(x)
    save_capture("tone", x, f_in=F_IN, f_out=f_out, sfdr=round(sfdr, 1))
    freqs, power = spectrum_db(x)
    peak = freqs[np.argmax(power)]
    dut._log.info(
        f"peak {peak:.5f} (expect {f_out:.5f}), SFDR {sfdr:.1f} dBc (min {min_sfdr:.1f})"
    )
    np.testing.assert_array_equal(out, model(i, q, SPUR_INC))
    assert abs(peak - f_out) <= 1 / N_FFT
    assert sfdr >= min_sfdr


def config(down, num_mult=4, real_only=0, in_w=16, out_w=17, dither=0) -> dict:
    return {
        "DOWN": down,
        "REAL_ONLY": real_only,
        "NUM_MULT": num_mult,
        "IN_W": in_w,
        "OUT_W": out_w,
        "DITHER": dither,
    }


CONFIGS = {  # same tags as synth.toml
    "down_m4": config(1),
    "down_m3": config(1, num_mult=3, dither=1),
    "up_m4": config(0, dither=1),
    "up_m3": config(0, num_mult=3),
    "up_real": config(0, real_only=1),
    "down_12in": config(1, in_w=12, out_w=16),  # 12-bit ADC, keeping 3 fraction bits
}


@pytest.mark.parametrize("tag", CONFIGS)
def test_mixer(tag):
    sim.run("mixer", parameters=CONFIGS[tag], tag=tag)
