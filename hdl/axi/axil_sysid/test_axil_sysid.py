"""cocotb testbench for axil_sysid.

just test-hdl axil_sysid
"""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles
from cocotbext.axi import AxiLiteBus, AxiLiteMaster
from dsplib import sim

REGS = {  # in address order
    "DESIGN_ID": int.from_bytes(b"TEST", "big"),
    "VERSION": 0x0001_0203,
    "GIT_HASH": 0x5A1A_CDA4,
    "GIT_DIRTY": 1,
    "GIT_DATE": 0x2026_1221,
    "GIT_TIME": 0x0009_0807,
    "BUILD_DATE": 0x2026_1222,
    "BUILD_TIME": 0x0023_5958,
}


@cocotb.test(timeout_time=100, timeout_unit="us")
async def registers(dut):
    """Each register reads its parameter, the rest of the window reads 0, and writes are
    acknowledged but change nothing. Stalled responses hold."""
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    axil = AxiLiteMaster(AxiLiteBus.from_prefix(dut, "s_axil"), dut.clk, dut.rst)
    stalls = iter([0, 1, 1, 0, 1, 1, 1, 0] * 200)
    axil.read_if.r_channel.set_pause_generator(stalls)
    axil.write_if.b_channel.set_pause_generator(iter([1, 0, 1] * 200))
    dut.rst.value = 1
    await ClockCycles(dut.clk, 4)
    dut.rst.value = 0

    want = list(REGS.values())
    for base in (0x4500_0000, 0):  # address bits above the window are ignored
        assert await axil.read_dwords(base, 8) == want
        for i in range(8):
            assert (await axil.write(base + 4 * i, b"\xff" * 4)).resp == 0
        assert await axil.read_dwords(base, 8) == want
        assert await axil.read_dwords(base + 0x20, 4) == [0] * 4
        assert await axil.read_dword(base + 0xFFFC) == 0


def test_axil_sysid():
    sim.run("axil_sysid", parameters=REGS, toplevel="axil_sysid_flat")
