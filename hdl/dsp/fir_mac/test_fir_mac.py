"""cocotb testbench for fir_mac.sv against the bit-exact dsplib.fir model.

just test-hdl fir_mac
"""

import cocotb
import numpy as np
import pytest
from cocotb.clock import Clock
from cocotb.triggers import ReadOnly, RisingEdge
from cocotb.utils import get_sim_time
from dsplib import sim
from dsplib.fir import coef_init, coef_writes, folded, polyphase_fir
from dsplib.fir_design import polyphase, quantize, rrc

# the modem's transmit filter: 21 taps as 2 arms, both symmetric
TX_BANK = polyphase(quantize(rrc(0.25, sps=2, span=10), 16)[0], 2)


@cocotb.test()
async def fir_mac_bit_exact_and_latency(dut):
    """Random, full-scale and tie-making samples and coefficients on random arms, with starts at the
    full rate and gapped, resets in mid-stream and coefficients reloaded in between: every output
    must match the model bit for bit and arrive exactly LATENCY cycles after its start."""
    p = sim.dut_params()
    p = {"DATA_W": 16, "COEF_W": 16, "SHIFT": 15} | p  # fir_mac.sv's defaults
    taps, arms, n_mac, shift = p["TAPS"], p["ARMS"], p["N_MAC"], p["SHIFT"]
    sym, odd_short = p.get("SYM", 0), p.get("ODD_SHORT", 0)
    clks = -(-((taps + 1) // 2 if sym else taps) // n_mac)
    latency = n_mac * clks + 6  # must match fir_mac.sv
    x_fs, h_fs = 1 << (p["DATA_W"] - 1), 1 << (p["COEF_W"] - 1)
    half = (1 << shift) >> 1  # an odd multiple of half an output LSB is a tie
    rng = np.random.default_rng(0)
    # the default DEPTH takes a sample every clock; a smaller one sets how many may arrive
    push_odds = (
        [(p["DEPTH"] - taps - 2) / latency / 2] if "DEPTH" in p else [0.1, 0.5, 1]
    )

    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    for name in ("push", "start", "h_we"):
        getattr(dut, name).value = 0
    dut.rst.value = 1
    for _ in range(3):
        await RisingEdge(dut.clk)
    dut.rst.value = 0

    def now() -> int:  # the clock edge we are at
        return round(get_sim_time("ns")) // 10

    out = []  # (edge that registered it, y_i, y_q)

    async def monitor():
        while True:
            await RisingEdge(dut.clk)
            await ReadOnly()
            if dut.valid.value:
                y = dut.y_i.value.to_signed(), dut.y_q.value.to_signed()
                out.append((now(), *y))

    cocotb.start_soon(monitor())
    x, expect, ties = [], [], 0
    for seg in range(6):
        bank = rng.integers(-h_fs, h_fs, (arms, taps))
        bank[0] = rng.choice([-half, 0, half], taps) if half < h_fs else bank[0]
        if seg % 2:
            bank[-1] = -h_fs  # with full-scale samples below: the largest sum there is
        if sym:  # mirror the first half of each arm onto its second
            bank = (
                np.maximum(bank, 1 - h_fs) if sym < 0 else bank
            )  # -h_fs has no negative
            for a, row in enumerate(bank):
                t = taps - a % 2 * odd_short
                row[t - t // 2 : t] = sym * row[: t // 2][::-1]
                row[t:] = 0
                if sym < 0 and t % 2:
                    row[t // 2] = 0
        fixed = not p.get("RELOAD", 1)
        if fixed:
            bank = TX_BANK
        for addr, h in coef_writes(bank, n_mac, sym, odd_short):
            dut.h_we.value, dut.h_addr.value, dut.h_data.value = 1, addr, h
            await RisingEdge(dut.clk)
        dut.h_we.value = 0  # RELOAD=0 ignores them: they are already there

        starts, wait = [], 0
        for n in range(1500):
            push = rng.random() < push_odds[seg % len(push_odds)]
            if push:
                if n > 1200:  # all at the negative corner
                    x.append([-x_fs, -x_fs])
                elif fixed and seg % 2:  # here ties have to come from the samples
                    x.append(rng.choice([-half, 0, half], 2).tolist())
                else:
                    x.append(rng.integers(-x_fs, x_fs, 2).tolist())
                dut.x_i.value, dut.x_q.value = x[-1]
            start = wait <= 0
            arm = int(rng.choice([0, arms - 1, rng.integers(arms)]))
            wait = clks - 1 if start else wait - 1
            if n < 1300 and start and rng.random() < 0.2:  # then at the full rate
                wait += int(rng.integers(1, 2 * latency))
            dut.push.value, dut.start.value, dut.arm.value = int(push), int(start), arm
            await RisingEdge(dut.clk)
            if start:
                starts.append((now(), len(x) - 1, arm))
        dut.push.value = dut.start.value = 0
        if seg == 5:  # let the last outputs out
            for _ in range(latency):
                await RisingEdge(dut.clk)
        dut.rst.value = 1  # otherwise reset with outputs in progress, which drops them
        await RisingEdge(dut.clk)
        reset_at = now()
        dut.rst.value = 0

        at, newest, arm = np.array(
            [s for s in starts if s[0] + latency - 1 < reset_at]
        ).T
        xs = np.array(x).T
        y = polyphase_fir(xs, bank, newest, arm, shift)
        exact = polyphase_fir(xs, bank, newest, arm)
        ties += np.sum(exact % (1 << shift) == half) if shift else 0
        expect += np.stack([at + latency - 1, *y], 1).tolist()
        assert seg == 5 or len(at) < len(starts), (
            "the reset must catch outputs in progress"
        )

    dut._log.info(f"{len(expect)} outputs, {ties} rounding ties")
    assert ties > 100 or not shift, "stimulus must exercise ties"
    assert len(out) == len(expect), f"got {len(out)} outputs, expected {len(expect)}"
    np.testing.assert_array_equal(np.array(out), np.array(expect), "edge, y_i, y_q")


def config(taps, arms, n_mac, data_w=16, coef_w=16, shift=15, **more) -> dict:
    return {
        "TAPS": taps,
        "ARMS": arms,
        "N_MAC": n_mac,
        "DATA_W": data_w,
        "COEF_W": coef_w,
        "SHIFT": shift,
        **more,
    }


TX = folded(TX_BANK, clocks=4) | {"DEPTH": 32}
TX_WRITES = coef_writes(TX_BANK, TX["N_MAC"], TX["SYM"], TX["ODD_SHORT"])

CONFIGS = {
    "tx": TX,  # the first three are synth.toml's
    "tx_fixed": TX | {"COEFS": coef_init(TX_WRITES, 16), "RELOAD": 0},
    "rx": config(18, 32, 2, SYM=0, ODD_SHORT=0, DEPTH=32),
    "interp": config(11, 2, 3, DEPTH=32),  # tx without using its symmetry
    "one": config(7, 1, 1, 12, 10, 0),  # one multiplier, full precision
    "uneven": config(10, 3, 4, 12, 18, 9),  # 12 taps' worth of clocks for 10
    "parallel": config(5, 4, 5, 8, 8, 6),  # an output every clock
    "wide": config(16, 2, 4, 25, 18, 17),  # the widest operands: 48-bit sums
    "sym_odd": config(9, 1, 1, 12, 10, 0, SYM=1),
    "sym_even": config(14, 3, 2, 12, 18, 9, SYM=1),  # 4 clocks, one idle
    "sym_parallel": config(8, 4, 4, 8, 8, 6, SYM=1),
    "sym_wide": config(16, 2, 4, 24, 18, 17, SYM=1),
    "antisym": config(11, 4, 2, 16, 16, 15, SYM=-1, ODD_SHORT=1),
}


@pytest.mark.parametrize("tag", CONFIGS)
def test_fir_mac(tag):
    sim.run("fir_mac", parameters=CONFIGS[tag], tag=tag)
