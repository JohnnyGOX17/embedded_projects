"""cocotb testbench for axi4_to_axil: AXI4 bursts in, a cocotbext-axi AXI4-Lite memory out.

just test-hdl axi4_to_axil
"""

import cocotb
import numpy as np
import pytest
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, Combine, ReadOnly, RisingEdge
from cocotbext.axi import (
    AxiBus,
    AxiLiteBus,
    AxiLiteSlave,
    AxiMaster,
    MemoryRegion,
)
from dsplib import sim

FIXED, INCR, WRAP = range(3)
OKAY, SLVERR = 0, 2
SIZE = 4096  # bytes of memory
BAD = 0x800  # the memory refuses accesses to this word


class Memory(MemoryRegion):
    async def _read(self, address, length, **kwargs):
        if address & ~3 == BAD:
            raise ValueError("bad address")
        return await super()._read(address, length, **kwargs)

    async def _write(self, address, data, **kwargs):
        if address & ~3 == BAD:
            raise ValueError("bad address")
        await super()._write(address, data, **kwargs)


def beats(addr: int, n: int, size: int, burst: int) -> list[int]:
    """Byte address of each beat, from the AXI specification's burst equations."""
    step = 1 << size
    if burst == FIXED:
        return [addr] * n
    aligned = addr // step * step
    if burst == INCR:
        return [addr] + [aligned + i * step for i in range(1, n)]
    low = addr // (step * n) * (step * n)
    return [low + (addr - low + i * step) % (step * n) for i in range(n)]


def random_pauses(rng, p: float):
    while True:
        yield bool(rng.random() < p)


async def start(dut, rng, p_stall: float) -> Memory:
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    for sig in ("awvalid", "wvalid", "bready", "arvalid", "rready"):
        getattr(dut, f"s_axi_{sig}").value = 0
    mem = Memory(SIZE)
    mem.mem[:] = rng.bytes(SIZE)
    slave = AxiLiteSlave(
        AxiLiteBus.from_prefix(dut, "m_axil"), dut.clk, dut.rst, target=mem
    )
    for ch in (
        slave.write_if.aw_channel,
        slave.write_if.w_channel,
        slave.write_if.b_channel,
        slave.read_if.ar_channel,
        slave.read_if.r_channel,
    ):
        ch.set_pause_generator(random_pauses(rng, p_stall))
    dut.rst.value = 1
    await ClockCycles(dut.clk, 4)
    dut.rst.value = 0
    await ClockCycles(dut.clk, 2)
    return mem


async def handshake(dut, valid, ready) -> None:
    """Hold valid until the edge where ready is also high."""
    valid.value = 1
    while True:
        await ReadOnly()
        done = ready.value
        await RisingEdge(dut.clk)
        if done:
            break
    valid.value = 0


async def address(dut, ch: str, id_: int, addr: int, n: int, size: int, burst: int):
    for field, v in {
        "id": id_, "addr": addr, "len": n - 1, "size": size, "burst": burst, "prot": 0,
    }.items():  # fmt: skip
        getattr(dut, f"s_axi_{ch}{field}").value = v
    await handshake(
        dut, getattr(dut, f"s_axi_{ch}valid"), getattr(dut, f"s_axi_{ch}ready")
    )


async def accept(dut, rng, ch: str, fields: list[str]) -> list[int]:
    """Take one B or R beat, with ready low for a random time first."""
    ready = getattr(dut, f"s_axi_{ch}ready")
    await ClockCycles(dut.clk, int(rng.integers(1, 4)))
    ready.value = 1
    while True:
        await ReadOnly()
        valid = getattr(dut, f"s_axi_{ch}valid").value
        got = [getattr(dut, f"s_axi_{ch}{f}").value for f in fields]
        await RisingEdge(dut.clk)
        if valid:
            ready.value = 0
            return [int(v) for v in got]


def random_burst(rng) -> tuple[int, int, int, int]:
    burst, size = int(rng.integers(3)), int(rng.integers(3))
    n = int(rng.choice([2, 4, 8, 16])) if burst == WRAP else int(rng.integers(1, 17))
    addr = int(rng.integers(SIZE // 2 - 64))
    if burst == WRAP:  # must start aligned
        addr = addr >> size << size
    return addr, n, size, burst


@cocotb.test(timeout_time=2, timeout_unit="ms")
async def bursts(dut):
    """Every burst type, length and size, with stalls on every channel: data, strobes, IDs,
    RLAST and the single write response must match a byte-level model of the memory."""
    rng = np.random.default_rng(1)
    mem = await start(dut, rng, 0.3)
    model = bytearray(mem.mem[:])

    for _ in range(150):
        addr, n, size, burst = random_burst(rng)
        id_ = int(rng.integers(2**12))
        lanes = [
            sum(1 << b for b in range(4) if a & 3 <= b < (a & 3 | (1 << size) - 1) + 1)
            for a in beats(addr, n, size, burst)
        ]
        await address(dut, "aw", id_, addr, n, size, burst)
        for i, a in enumerate(beats(addr, n, size, burst)):
            data, strb = rng.bytes(4), lanes[i] & int(rng.integers(16))
            dut.s_axi_wdata.value = int.from_bytes(data, "little")
            dut.s_axi_wstrb.value = strb
            dut.s_axi_wlast.value = i == n - 1
            for b in range(4):
                if strb >> b & 1:
                    model[(a & ~3) + b] = data[b]
            await ClockCycles(dut.clk, int(rng.integers(0, 3)) + 1)
            await handshake(dut, dut.s_axi_wvalid, dut.s_axi_wready)
        assert await accept(dut, rng, "b", ["id", "resp"]) == [id_, OKAY]
        assert bytes(mem.mem[:]) == bytes(model), (
            f"write {addr:#x} {n=} {size=} {burst=}"
        )

        addr, n, size, burst = random_burst(rng)
        await address(dut, "ar", id_, addr, n, size, burst)
        for i, a in enumerate(beats(addr, n, size, burst)):
            word = int.from_bytes(model[a & ~3 : (a & ~3) + 4], "little")
            got = await accept(dut, rng, "r", ["id", "data", "resp", "last"])
            assert got == [id_, word, OKAY, i == n - 1], f"{addr:#x} {n=} {burst=} {i=}"


@cocotb.test(timeout_time=2, timeout_unit="ms")
async def errors(dut):
    """An error on one beat is reported on that read beat, and in the write burst's response."""
    rng = np.random.default_rng(2)
    await start(dut, rng, 0.0)
    await address(dut, "ar", 1, BAD - 4, 3, 2, INCR)
    resp = [(await accept(dut, rng, "r", ["resp"]))[0] for _ in range(3)]
    assert resp == [OKAY, SLVERR, OKAY]
    for first, want in ((BAD - 4, SLVERR), (BAD + 4, OKAY)):
        await address(dut, "aw", 1, first, 3, 2, INCR)
        for _ in range(3):
            dut.s_axi_wstrb.value = 15
            await handshake(dut, dut.s_axi_wvalid, dut.s_axi_wready)
        assert await accept(dut, rng, "b", ["resp"]) == [want]


@cocotb.test(timeout_time=2, timeout_unit="ms")
async def concurrent_traffic(dut):
    """cocotbext-axi's AXI4 manager with reads and writes in flight together."""
    rng = np.random.default_rng(3)
    await start(dut, rng, 0.2)
    master = AxiMaster(AxiBus.from_prefix(dut, "s_axi"), dut.clk, dut.rst)

    async def worker(base):
        for _ in range(30):
            addr, data = (
                base + int(rng.integers(64)),
                rng.bytes(int(rng.integers(1, 180))),
            )
            await master.write(addr, data)
            assert (await master.read(addr, len(data))).data == data

    await Combine(*(cocotb.start_soon(worker(i * 256)) for i in range(4)))


@pytest.mark.parametrize("tag", ["default"])
def test_axi4_to_axil(tag):
    params = {"ADDR_W": 32, "DATA_W": 32, "ID_W": 12, "USER_W": 1}  # as a Zynq GP port
    sim.run("axi4_to_axil", parameters=params, tag=tag, toplevel="axi4_to_axil_flat")
