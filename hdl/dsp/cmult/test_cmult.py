"""cocotb testbench for cmult.sv against the bit-exact dsplib.cmult model.

just test-hdl cmult
"""

import itertools

import cocotb
import numpy as np
import pytest
from cocotb.clock import Clock
from cocotb.triggers import ReadOnly, RisingEdge
from dsplib import sim
from dsplib.cmult import cmult


@cocotb.test()
async def cmult_bit_exact_and_latency(dut):
    """Full-scale corners, axes and small values, operands that make exact rounding ties, and
    random samples, with gapped enables: every output must match the model bit for bit and
    arrive exactly LATENCY cycles after its enable."""
    p = sim.dut_params()
    shift, real_only = p["SHIFT"], p["REAL_ONLY"]
    latency = 6 if p["NUM_MULT"] == 3 and not real_only else 4  # must match cmult.sv
    a_fs, b_fs = 1 << (p["A_W"] - 1), 1 << (p["B_W"] - 1)
    rng = np.random.default_rng(0)

    a_vals = [-a_fs, a_fs - 1, 0, 1, -1]
    b_vals = [-b_fs, b_fs - 1, 0, 1, -1]
    vectors = list(itertools.product(a_vals, a_vals, b_vals, b_vals))
    n = 2000
    a = rng.integers(-a_fs, a_fs, (2, 2 * n))
    b = rng.integers(-b_fs, b_fs, (2, 2 * n))
    half = (1 << shift) >> 1  # an odd multiple of half an output LSB is a tie
    b[:, n:] = rng.choice([-half, 0, half], (2, n))
    vectors = np.concatenate([np.array(vectors), np.vstack([a, b]).T])
    en = rng.random(2 * len(vectors)) < 0.75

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
                out.append((dut.p_i.value.to_signed(), dut.p_q.value.to_signed()))

    cocotb.start_soon(monitor())
    # every vector is on the inputs for two cycles, each with 75% odds of being enabled
    stim = np.repeat(vectors, 2, axis=0)
    for e, (a_i, a_q, b_i, b_q) in zip(en.tolist(), stim.tolist()):
        dut.en.value = int(e)
        dut.a_i.value = a_i
        dut.a_q.value = a_q
        dut.b_i.value = b_i
        dut.b_q.value = b_q
        await RisingEdge(dut.clk)
    dut.en.value = 0
    for _ in range(latency + 1):
        await RisingEdge(dut.clk)

    sent = stim[en].T
    conj_b = bool(p["CONJ_B"])
    exact = np.stack(cmult(*sent, shift=0, conj_b=conj_b), 1)
    expect = np.stack(cmult(*sent, shift=shift, conj_b=conj_b), 1)
    if real_only:
        exact, expect[:, 1] = exact[:, :1], 0
    ties = np.sum(exact % (1 << shift) == half, axis=0) if shift else None
    dut._log.info(f"{len(expect)} products, rounding ties per output: {ties}")
    assert ties is None or ties.min() > 100, "stimulus must exercise ties"
    assert len(out) == len(expect), f"got {len(out)} outputs, expected {len(expect)}"
    np.testing.assert_array_equal(
        np.array(out_cycles) - np.flatnonzero(en), latency, "output timing"
    )
    np.testing.assert_array_equal(np.array(out), expect, "p_i, p_q")


def config(a_w, b_w, shift, num_mult=4, conj_b=0, real_only=0) -> dict:
    return {
        "A_W": a_w,
        "B_W": b_w,
        "SHIFT": shift,
        "NUM_MULT": num_mult,
        "CONJ_B": conj_b,
        "REAL_ONLY": real_only,
    }


CONFIGS = {
    "m4": config(16, 16, 15),  # the first five are synth.toml's
    "m3": config(16, 16, 15, num_mult=3),
    "real": config(16, 16, 15, real_only=1),
    "m4_wide": config(25, 18, 17),
    "m3_wide": config(18, 18, 17, num_mult=3),
    "m4_conj": config(12, 10, 3, conj_b=1),
    "m3_conj": config(12, 10, 3, num_mult=3, conj_b=1),
    "real_conj": config(12, 10, 3, conj_b=1, real_only=1),
    "m4_full": config(12, 10, 0),  # SHIFT=0: full precision, nothing to round
    "m3_full": config(12, 10, 0, num_mult=3),
}


@pytest.mark.parametrize("tag", CONFIGS)
def test_cmult(tag):
    sim.run("cmult", parameters=CONFIGS[tag], tag=tag)
