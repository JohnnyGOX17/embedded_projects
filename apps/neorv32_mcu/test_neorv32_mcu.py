"""Hardware test of the neorv32_mcu design on an attached CMOD A7: `just cmod_a7 build neorv32_mcu`, then
`uv run pytest apps/neorv32_mcu`.
"""

import re
import subprocess
from pathlib import Path

import pytest


def sh(cmd: str) -> str:
    r = subprocess.run(
        cmd,
        shell=True,
        cwd=Path(__file__).parents[2],
        capture_output=True,
        text=True,
        check=False,
        timeout=60,
    )
    assert r.returncode == 0, r.stdout + r.stderr
    return r.stdout


@pytest.mark.parametrize("program", ["hello", "hello_rust"])
def test_hello(program):
    """The bootloader takes a program over the UART, its timer keeps time, and it gets fresh numbers from the TRNG."""
    sh(f"just neorv32_mcu build {program}")
    sh("just cmod_a7 program neorv32_mcu")  # also a reset into the bootloader
    # Enter at the BTN0 prompt. The console ends with its input
    out = sh(f"(echo; sleep 9) | just neorv32_mcu run {program}")
    assert "NEORV32 at 100000000 Hz" in out
    random = re.findall(r"random: 0x(\w{8})", out)
    # every half second, for what the upload leaves of the 9 s
    assert 4 <= len(random) <= 18
    assert len(set(random)) == len(random)
