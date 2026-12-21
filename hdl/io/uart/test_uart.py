"""cocotb testbench for uart.sv (uart_tx + uart_rx) against the dsplib.uart line model.

just test-hdl uart            # every frame format below
"""

import cocotb
import numpy as np
import pytest
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, ReadOnly, RisingEdge
from dsplib import sim
from dsplib.uart import ODD, clks_per_bit, frame

OVERRUN, FRAME_ERR, PARITY_ERR = 4, 2, 1  # m_axis_tuser bits


def fmt() -> dict:
    p = sim.dut_params()
    return {"data_w": p["DATA_W"], "parity": p["PARITY"], "stop_bits": p["STOP_BITS"]}


def cpb() -> int:
    p = sim.dut_params()
    return clks_per_bit(p["CLK_FREQ_HZ"], p["BAUD"])


def levels(bits, period: float) -> np.ndarray:
    """Line level each clock for `bits` sent at `period` clocks per bit (may be fractional)."""
    bits = np.asarray(bits)
    return bits[(np.arange(int(np.ceil(len(bits) * period))) / period).astype(int)]


def line(chars, gap: int = 0) -> np.ndarray:
    """Model frames at the DUT's exact baud, each followed by `gap` idle clocks."""
    idle = np.ones(gap, dtype=int)
    return np.concatenate(
        [np.r_[levels(frame(c, **fmt()), cpb()), idle] for c in chars]
    )


class Uart:
    """Clock and reset, then a per-cycle record of both sides of the DUT. The monitor also
    checks the AXI4-Stream rule that held m_axis data does not change before its handshake."""

    def __init__(self, dut):
        self.dut = dut
        self.tx_line = []  # uart_tx each cycle
        self.sent = []  # (cycle, char) accepted on s_axis; its frame starts the next cycle
        self.received = []  # (char, tuser) taken from m_axis

    async def start(self):
        dut = self.dut
        cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
        dut.rst.value = 1
        dut.s_axis_tvalid.value = 0
        dut.s_axis_tdata.value = 0
        dut.m_axis_tready.value = 1
        dut.uart_rx.value = 1
        await ClockCycles(dut.clk, 3)
        dut.rst.value = 0
        cocotb.start_soon(self._monitor())

    async def _monitor(self):
        dut = self.dut
        held = None
        while (
            True
        ):  # from the first cycle out of reset, where send() may already hand off
            await ReadOnly()
            cycle = len(self.tx_line)
            self.tx_line.append(int(dut.uart_tx.value))
            if dut.s_axis_tvalid.value and dut.s_axis_tready.value:
                self.sent.append((cycle, int(dut.s_axis_tdata.value)))
            if dut.m_axis_tvalid.value:
                cur = (int(dut.m_axis_tdata.value), int(dut.m_axis_tuser.value))
                assert held in (None, cur), (
                    f"m_axis changed while held: {held} -> {cur}"
                )
                held = None if dut.m_axis_tready.value else cur
                if held is None:
                    self.received.append(cur)
            else:
                assert held is None, "m_axis_tvalid dropped before its handshake"
            await RisingEdge(dut.clk)

    async def send(self, chars, gaps=None):
        """Offer each char on s_axis, after gaps[i] idle cycles; returns when all are taken."""
        dut = self.dut
        for i, c in enumerate(chars):
            dut.s_axis_tvalid.value = 0
            if gaps is not None and gaps[i]:
                await ClockCycles(dut.clk, int(gaps[i]))
            dut.s_axis_tvalid.value = 1
            dut.s_axis_tdata.value = int(c)
            await ReadOnly()
            while not dut.s_axis_tready.value:
                await RisingEdge(dut.clk)
                await ReadOnly()
            await RisingEdge(dut.clk)
        dut.s_axis_tvalid.value = 0

    async def drive(self, levels_):
        """Drive uart_rx one level per clock, then idle."""
        for v in levels_:
            self.dut.uart_rx.value = int(v)
            await RisingEdge(self.dut.clk)
        self.dut.uart_rx.value = 1


@cocotb.test()
async def uart_tx_frames(dut):
    """Back-to-back, then gapped, characters: uart_tx must match the model cycle for cycle,
    and with s_axis_tvalid held high the frames must follow each other with no idle time."""
    u = Uart(dut)
    await u.start()
    rng = np.random.default_rng(1)
    frame_clks = len(frame(0, **fmt())) * cpb()
    chars = rng.integers(0, 2 ** fmt()["data_w"], 48).tolist()
    gaps = [0] * 16 + rng.integers(0, 2 * frame_clks, 32).tolist()

    await u.send(chars, gaps)
    await ClockCycles(dut.clk, frame_clks + 2)

    expect = np.ones(len(u.tx_line), dtype=int)
    for cycle, c in u.sent:
        expect[cycle + 1 : cycle + 1 + frame_clks] = levels(frame(c, **fmt()), cpb())
    cycles = np.array([cycle for cycle, _ in u.sent])
    assert [c for _, c in u.sent] == chars
    np.testing.assert_array_equal(np.diff(cycles[:16]), frame_clks, "back-to-back")
    assert np.all(np.diff(cycles) >= frame_clks), "accepted a char mid-frame"
    np.testing.assert_array_equal(u.tx_line, expect, "uart_tx")


@cocotb.test()
async def uart_rx_baud_tolerance(dut):
    """Characters from a sender 3% fast, exact and 3% slow, with 0 to 2 idle bits between
    them: every one must be received with no error flags. Sampling mid-bit (to within a
    clock) leaves about ±4% for these frames."""
    u = Uart(dut)
    await u.start()
    rng = np.random.default_rng(2)
    chars = rng.integers(0, 2 ** fmt()["data_w"], 72).tolist()
    segs = []
    for i, c in enumerate(chars):
        segs.append(levels(frame(c, **fmt()), cpb() * (1 + (-0.03, 0, 0.03)[i // 24])))
        segs.append(np.ones(rng.integers(0, 2 * cpb() + 1), dtype=int))

    await u.drive(np.concatenate([*segs, np.ones(2 * cpb(), dtype=int)]))

    assert u.received == [(c, 0) for c in chars]


@cocotb.test()
async def uart_rx_errors(dut):
    """Parity and framing errors are flagged on their character; a low glitch shorter than
    half a bit is ignored; a break (line held low for frames) gives one character, not many."""
    u = Uart(dut)
    await u.start()
    f, n = fmt(), cpb()
    par_bit = 1 + f["data_w"]  # index in the frame
    stop_bit = par_bit + (f["parity"] != 0)

    def bad(c, flip):
        b = frame(c, **f)
        b[flip] ^= 1
        return levels(b, n)

    cases = [  # (line, what m_axis must give for it)
        (line([0x15]), [(0x15, 0)]),
        (bad(0x0A, stop_bit), [(0x0A, FRAME_ERR)]),
        (np.zeros(n // 2 - 2, dtype=int), []),  # glitch
        (  # break: all zeros, which also fails odd parity
            np.zeros(3 * len(frame(0, **f)) * n, dtype=int),
            [(0, FRAME_ERR | (PARITY_ERR if f["parity"] == ODD else 0))],
        ),
    ]
    if f["parity"]:
        cases.append((bad(0x11, par_bit), [(0x11, PARITY_ERR)]))
    cases.append((line([0x1B]), [(0x1B, 0)]))
    idle = np.ones(2 * n, dtype=int)

    await u.drive(np.concatenate([np.r_[idle, seg] for seg, _ in cases] + [idle]))

    assert u.received == [want for _, wants in cases for want in wants]


@cocotb.test()
async def uart_rx_overrun(dut):
    """With m_axis_tready low, the first character waits unchanged and the two after it are
    dropped; the next character delivered carries the overrun flag."""
    u = Uart(dut)
    await u.start()
    dut.m_axis_tready.value = 0
    await u.drive(line([1, 2, 3], gap=cpb()))
    dut.m_axis_tready.value = 1
    await u.drive(line([4], gap=2 * cpb()))

    assert u.received == [(1, 0), (4, OVERRUN)]


@cocotb.test()
async def uart_loopback(dut):
    """uart_tx wired back to uart_rx: a back-to-back stream comes back intact while
    m_axis_tready toggles at random."""
    u = Uart(dut)
    await u.start()
    rng = np.random.default_rng(3)

    async def wire():
        while True:
            await FallingEdge(dut.clk)
            dut.uart_rx.value = dut.uart_tx.value

    async def random_ready():
        while True:
            await RisingEdge(dut.clk)
            dut.m_axis_tready.value = int(rng.random() < 0.5)

    cocotb.start_soon(wire())
    cocotb.start_soon(random_ready())
    chars = rng.integers(0, 2 ** fmt()["data_w"], 64).tolist()
    await u.send(chars)
    await ClockCycles(dut.clk, 2 * len(frame(0, **fmt())) * cpb())

    assert u.received == [(c, 0) for c in chars]


CONFIGS = {  # frame formats; 12 MHz is the CMOD A7's clock
    "8n1": {
        "CLK_FREQ_HZ": 12_000_000,
        "BAUD": 921_600,
        "DATA_W": 8,
        "PARITY": 0,
        "STOP_BITS": 1,
    },
    "7e2": {
        "CLK_FREQ_HZ": 12_000_000,
        "BAUD": 1_000_000,
        "DATA_W": 7,
        "PARITY": 2,
        "STOP_BITS": 2,
    },
    "5o1": {
        "CLK_FREQ_HZ": 12_000_000,
        "BAUD": 750_000,
        "DATA_W": 5,
        "PARITY": 1,
        "STOP_BITS": 1,
    },
}  # 13 (rounded from 13.02), 12 and 16 clocks per bit


@pytest.mark.parametrize("tag", CONFIGS)
def test_uart(tag):
    sim.run("uart", parameters=CONFIGS[tag], tag=tag)
