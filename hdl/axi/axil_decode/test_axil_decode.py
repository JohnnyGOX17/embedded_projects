"""cocotb testbench for axil_decode with two windows, each a cocotbext-axi AXI4-Lite memory.

just test-hdl axil_decode
"""

import cocotb
import numpy as np
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, RisingEdge
from cocotbext.axi import AxiLiteBus, AxiLiteMaster, AxiLiteRam
from dsplib import sim

BASES = (0x4000_0000, 0x7C40_0000)  # defaults of axil_decode_flat
WINDOW = 1 << 16
OKAY, DECERR = 0, 3


def random_pauses(rng, p: float):
    while True:
        yield bool(rng.random() < p)


async def start(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    rams = [
        AxiLiteRam(
            AxiLiteBus.from_prefix(dut, f"m{i}_axil"), dut.clk, dut.rst, size=WINDOW
        )
        for i in range(2)
    ]
    master = AxiLiteMaster(AxiLiteBus.from_prefix(dut, "s_axil"), dut.clk, dut.rst)
    dut.rst.value = 1
    await ClockCycles(dut.clk, 4)
    dut.rst.value = 0
    await ClockCycles(dut.clk, 2)
    return master, rams


def channels(port):
    return [
        port.write_if.aw_channel,
        port.write_if.w_channel,
        port.write_if.b_channel,
        port.read_if.ar_channel,
        port.read_if.r_channel,
    ]


@cocotb.test(timeout_time=2, timeout_unit="ms")
async def routing(dut):
    """Random reads and writes, in flight together and with stalls everywhere: each reaches only
    its own window, and addresses outside every window (the bytes next to one included) get
    DECERR and change nothing."""
    rng = np.random.default_rng(1)
    master, rams = await start(dut)
    for ch in channels(master) + channels(rams[0]) + channels(rams[1]):
        ch.set_pause_generator(random_pauses(rng, 0.3))
    model = [bytearray(WINDOW), bytearray(WINDOW)]
    for ram, m in zip(rams, model):
        m[:] = rng.bytes(WINDOW)
        ram.write(0, bytes(m))

    unmapped = [0, 0xFFFF_FFFC] + [b + d for b in BASES for d in (-4, WINDOW)]
    for _ in range(300):
        wdata = rng.bytes(4)
        ops, wants = [], []
        for write in (True, False):
            if rng.random() < 0.2:
                addr, want = int(rng.choice(unmapped)), (DECERR, None)
            else:
                i, off = int(rng.integers(2)), int(rng.choice([0, 4, 0x100, 0xFFFC]))
                off += (
                    0 if write else 8 * (off == 0x100)
                )  # never read what is being written
                if not write and wants[0][1] == (i, off):
                    continue
                addr, want = BASES[i] + off, (OKAY, (i, off))
            ops.append(
                master.init_write(addr, wdata) if write else master.init_read(addr, 4)
            )
            wants.append(want)
        for op, (resp, loc), write in zip(ops, wants, (True, False)):
            await op.wait()
            assert op.data.resp == resp
            if loc and write:
                model[loc[0]][loc[1] : loc[1] + 4] = wdata
            elif loc:
                assert op.data.data == model[loc[0]][loc[1] : loc[1] + 4]
    for ram, m in zip(rams, model):
        assert ram.read(0, WINDOW) == bytes(m)


@cocotb.test(timeout_time=2, timeout_unit="ms")
async def queued_writes(dut):
    """Writes queued back to back, so the next one's data waits while this one's address is
    stalled: every word must land at its own address."""
    rng = np.random.default_rng(2)
    master, rams = await start(dut)
    for ram in rams:
        ram.write_if.aw_channel.set_pause_generator(random_pauses(rng, 0.7))
    data = [rng.bytes(4) for _ in range(200)]
    ops = [master.init_write(BASES[i % 2] + 4 * i, d) for i, d in enumerate(data)]
    for op in ops:
        await op.wait()
    for i, d in enumerate(data):
        assert rams[i % 2].read(4 * i, 4) == d


@cocotb.test(timeout_time=100, timeout_unit="us")
async def subordinate_waits_for_aw_and_w(dut):
    """AXI lets a subordinate hold AWREADY until it sees WVALID (AMD's IP does), or the reverse,
    so the decoder must offer both without waiting for either."""
    master, rams = await start(dut)
    aw, w = rams[0].write_if.aw_channel, rams[0].write_if.w_channel

    async def accept_after(ch, other_valid):
        ch.pause = True
        while not other_valid.value:
            await FallingEdge(dut.clk)
        ch.pause = False

    for ch, other in ((aw, dut.m0_axil_wvalid), (w, dut.m0_axil_awvalid)):
        await RisingEdge(dut.clk)
        cocotb.start_soon(accept_after(ch, other))
        await master.write(BASES[0], b"\x01\x02\x03\x04")
        assert rams[0].read(0, 4) == b"\x01\x02\x03\x04"
        rams[0].write(0, bytes(4))


def test_axil_decode():
    sim.run("axil_decode", toplevel="axil_decode_flat")
