"""cocotb testbench for the AXI register slices (axis, axil, axi4), through their flat wrappers.

just test-hdl axi_reg_slice

A slice is one independent skid buffer per channel, so every channel of every bus gets the same
checks against the ideal model: a 2-deep FIFO with 1 cycle latency and no bubbles.
"""

import cocotb
import numpy as np
import pytest
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, Combine, FallingEdge, ReadOnly, RisingEdge
from dsplib import sim

AX = [
    "id",
    "addr",
    "len",
    "size",
    "burst",
    "lock",
    "cache",
    "prot",
    "qos",
    "region",
    "user",
]
BUSES = {  # port prefix: {channel: payload fields}
    "axis": {"t": ["data", "keep", "last", "id", "dest", "user"]},
    "axil": {
        "aw": ["addr", "prot"],
        "w": ["data", "strb"],
        "b": ["resp"],
        "ar": ["addr", "prot"],
        "r": ["data", "resp"],
    },
    "axi": {
        "aw": AX,
        "w": ["data", "strb", "last", "user"],
        "b": ["id", "resp", "user"],
        "ar": AX,
        "r": ["id", "data", "resp", "last", "user"],
    },
}


class Channel:
    """One channel's handles: `src` is the side the slice receives on, `dst` the side it drives."""

    def __init__(self, dut, bus: str, ch: str, fields: list[str]):
        src, dst = ("m", "s") if ch in ("b", "r") else ("s", "m")

        def port(side, sig):
            return getattr(dut, f"{side}_{bus}_{ch}{sig}")

        self.dut, self.name = dut, f"{bus} {ch}"
        self.src = [port(src, f) for f in fields]
        self.dst = [port(dst, f) for f in fields]
        self.src_valid, self.src_ready = port(src, "valid"), port(src, "ready")
        self.dst_valid, self.dst_ready = port(dst, "valid"), port(dst, "ready")
        self.rng = np.random.default_rng(sum(self.name.encode()))

    def random_beat(self) -> list[int]:
        return [
            int.from_bytes(self.rng.bytes(len(h) // 8 + 1), "little") % 2 ** len(h)
            for h in self.src
        ]

    def drive(self, beat: list[int] | None, ready: bool) -> None:
        """Offer `beat` (None: valid low, junk payload) and set the output side's ready."""
        self.src_valid.value = int(beat is not None)
        for h, v in zip(self.src, beat or self.random_beat()):
            h.value = v
        self.dst_ready.value = int(ready)

    def outputs(self) -> tuple[bool, bool, list[int] | None]:
        """(ready, valid, payload if valid) driven by the slice."""
        valid = bool(self.dst_valid.value)
        payload = [int(h.value) for h in self.dst] if valid else None
        return bool(self.src_ready.value), valid, payload

    async def traffic(self, n: int, p_valid: float, p_ready: float) -> None:
        """Pass n random beats. Every cycle, the outputs must equal the FIFO model's and must
        not react to inputs that change mid-cycle, i.e. there is no combinational path."""
        fifo, beat, sent, got = [], None, 0, 0
        while got < n:
            await FallingEdge(self.dut.clk)
            before = self.outputs()
            if beat is None and sent < n and self.rng.random() < p_valid:
                beat = self.random_beat()
            ready = self.rng.random() < p_ready
            self.drive(beat, ready)
            await ReadOnly()
            out = self.outputs()
            assert out == before, f"{self.name}: output depends on an input"
            want = (len(fifo) < 2, bool(fifo), fifo[0] if fifo else None)
            assert out == want, f"{self.name}: beat {got}"

            if fifo and ready:
                fifo.pop(0)
                got += 1
            if beat is not None and out[0]:
                fifo.append(beat)
                beat = None
                sent += 1
        await RisingEdge(self.dut.clk)  # the last handshake


async def start(dut) -> list[Channel]:
    bus = next(b for b in BUSES if hasattr(dut, f"s_{b}_{next(iter(BUSES[b]))}valid"))
    chans = [Channel(dut, bus, ch, f) for ch, f in BUSES[bus].items()]
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    for c in chans:
        c.drive(None, False)
    await reset(dut, chans)
    return chans


async def reset(dut, chans) -> None:
    """Returns once out of reset and ready; no handshake output may be high before that."""
    await FallingEdge(dut.clk)
    dut.rst.value = 1
    for _ in range(3):
        await FallingEdge(dut.clk)
        for c in chans:
            assert c.outputs() == (False, False, None), f"{c.name}: active in reset"
    dut.rst.value = 0
    await RisingEdge(dut.clk)


async def all_traffic(chans, *args) -> None:
    await Combine(*(cocotb.start_soon(c.traffic(*args)) for c in chans))


@cocotb.test(timeout_time=1, timeout_unit="ms")
async def random_stalls(dut):
    """All channels at once: full rate, then stalls on the input, the output and both."""
    chans = await start(dut)
    for p_valid, p_ready in [(1, 1), (0.5, 1), (1, 0.5), (0.5, 0.5), (0.9, 0.9)]:
        await all_traffic(chans, 500, p_valid, p_ready)


@cocotb.test(timeout_time=1, timeout_unit="ms")
async def reset_drops_held_beats(dut):
    """Reset with both registers full and valid still high: nothing comes out afterwards."""
    chans = await start(dut)
    await FallingEdge(dut.clk)
    for c in chans:
        c.drive(c.random_beat(), False)
    await ClockCycles(dut.clk, 3)
    await FallingEdge(dut.clk)
    for c in chans:
        assert c.outputs()[:2] == (False, True), f"{c.name}: not full"
    await reset(dut, chans)
    await all_traffic(chans, 50, 0.5, 0.5)


CONFIGS = {  # tag, also the module prefix: parameters
    "axis": {"DATA_W": 24, "ID_W": 4, "DEST_W": 5, "USER_W": 7},
    "axil": {"ADDR_W": 12, "DATA_W": 32},
    "axi4": {"ADDR_W": 40, "DATA_W": 64, "ID_W": 5, "USER_W": 6},
}


@pytest.mark.parametrize("tag", CONFIGS)
def test_axi_reg_slice(tag):
    sim.run(
        "axi_reg_slice",
        parameters=CONFIGS[tag],
        tag=tag,
        toplevel=f"{tag}_reg_slice_flat",
    )
