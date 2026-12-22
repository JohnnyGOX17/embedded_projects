"""cocotb testbench for async_sram with a model of the CMOD A7's SRAM that enforces its datasheet timing.

just test-hdl async_sram
"""

import cocotb
import numpy as np
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, RisingEdge
from dsplib import sim

CLK_NS = 8.334  # 120 MHz
# through the FPGA's output and input pins, the most that apps/neorv32_mcu/cmod_a7/sram.xdc allows
OUT_NS, IN_NS = 4.4, 1.8
# ISSI IS61WV5128BLL-10, read and write cycle switching characteristics
T_AA, T_DOE, T_HZOE, T_PWE, T_SD = 10, 4.5, 4, 8, 6


class Sram:
    """The chip and its pins. Everything the DUT drives changes on a clock edge, so looking once per cycle sees it all.
    Reading before the data is due gives garbage, and a write that breaks the timing fails the test."""

    def __init__(self, dut, rng):
        self.dut, self.rng = dut, rng
        self.mem = bytearray(rng.bytes(1 << len(dut.sram_a)))
        cocotb.start_soon(self.run())

    async def run(self):
        dut, cycle = self.dut, 0
        since = {}  # signal: (value, the cycle it took it)
        while True:
            await FallingEdge(dut.clk)
            cycle += 1
            last_we_n = since.get("we_n", (1, 0))
            for name in ("a", "dq_o", "dq_oe", "oe_n", "we_n"):
                value = getattr(dut, f"sram_{name}").value
                if name not in since or value != since[name][0]:
                    since[name] = (value, cycle)

            # ns that each signal has held its value, up to the coming clock edge
            held = {n: (cycle - c + 1) * CLK_NS for n, (_, c) in since.items()}

            oe_n, we_n, dq_oe = (int(since[n][0]) for n in ("oe_n", "we_n", "dq_oe"))
            assert oe_n or not dq_oe, "both sides drive the data pins"
            if dq_oe:
                assert held["oe_n"] - held["dq_oe"] >= T_HZOE

            if not we_n or not last_we_n[0]:  # WE low, or just gone high
                assert dq_oe and oe_n
                # with a cycle to spare on both sides of the pulse: skew between pins eats a setup or hold of 0
                assert since["a"][1] < since["we_n"][1]
                assert since["dq_o"][1] < since["we_n"][1]
            if we_n and not last_we_n[0]:
                assert (cycle - last_we_n[1]) * CLK_NS >= T_PWE
                assert held["dq_o"] - CLK_NS >= T_SD
                self.mem[int(since["a"][0])] = int(since["dq_o"][0])

            pins = OUT_NS + IN_NS
            good = not oe_n and we_n
            good = good and held["a"] >= T_AA + pins and held["oe_n"] >= T_DOE + pins
            dut.sram_dq_i.value = (
                self.mem[int(since["a"][0])] if good else int(self.rng.integers(256))
            )


async def start(dut):
    cocotb.start_soon(Clock(dut.clk, CLK_NS, unit="ns").start())
    dut.wb_stb.value = 0
    dut.rst.value = 1
    await ClockCycles(dut.clk, 3)
    dut.rst.value = 0
    return Sram(dut, np.random.default_rng(1))


async def access(dut, adr: int, sel: int, wdata: int | None = None):
    """One bus access, started right after the last one: (read data, cycles from strobe to acknowledge)."""
    dut.wb_stb.value = 1
    dut.wb_adr.value = adr
    dut.wb_sel.value = sel
    dut.wb_we.value = wdata is not None
    dut.wb_dat_w.value = wdata or 0
    await RisingEdge(dut.clk)
    dut.wb_stb.value = 0
    for cycles in range(1, 20):
        await RisingEdge(dut.clk)
        if dut.wb_ack.value:
            return dut.wb_dat_r.value, cycles
    raise AssertionError("no acknowledge")


@cocotb.test(timeout_time=2, timeout_unit="ms")
async def random_accesses(dut):
    """Reads and writes of any bytes of a word, back to back and spaced out: the right bytes change, and only those."""
    sram = await start(dut)
    rng = np.random.default_rng(2)
    model = bytearray(sram.mem)
    top = len(model) - 4
    words = [0, 4, top] + [int(rng.integers(top // 4)) * 4 for _ in range(5)]
    for _ in range(2000):
        adr, sel = int(rng.choice(words)), int(rng.integers(16))
        lanes = [i for i in range(4) if sel >> i & 1]
        if rng.random() < 0.5:
            data = rng.bytes(4)
            await access(dut, adr, sel, int.from_bytes(data, "little"))
            for i in lanes:
                model[adr + i] = data[i]
        else:
            got, _ = await access(dut, adr, sel)
            for i in lanes:
                assert int(got[8 * i + 7 : 8 * i]) == model[adr + i]
        if rng.random() < 0.3:
            await ClockCycles(dut.clk, int(rng.integers(1, 5)))
    await ClockCycles(dut.clk, 3)
    assert sram.mem == model


@cocotb.test(timeout_time=100, timeout_unit="us")
async def latency(dut):
    """The numbers in README.md."""
    await start(dut)
    assert (await access(dut, 0, 0xF))[1] == 11
    assert (await access(dut, 0, 0xF, 1))[1] == 13
    assert (await access(dut, 0, 0x1))[1] == 5
    assert (await access(dut, 0, 0x1, 1))[1] == 4


def test_async_sram():
    sim.run("async_sram")
