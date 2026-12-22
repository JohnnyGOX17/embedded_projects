"""Hardware test of the neorv32_mcu design on an attached CMOD A7: `just cmod_a7 build neorv32_mcu`, then
`uv run pytest apps/neorv32_mcu`.
"""

import re
import subprocess
from pathlib import Path

import pytest

REPO = Path(__file__).parents[2]


def sh(cmd: str, stdin: str = "") -> str:
    r = subprocess.run(
        cmd,
        shell=True,
        cwd=REPO,
        input=stdin,
        capture_output=True,
        text=True,
        check=False,
        timeout=60,
    )
    assert r.returncode == 0, r.stdout + r.stderr
    return r.stdout


@pytest.fixture(scope="module", autouse=True)
def fpga():
    sh("just cmod_a7 program neorv32_mcu")


@pytest.mark.parametrize("program", ["hello", "hello_rust"])
def test_hello(program):
    """The bootloader takes a program over the UART, its timer keeps time, and it gets fresh numbers from the TRNG."""
    sh(f"just neorv32_mcu build {program}")
    # into the bootloader
    sh(f"just neorv32_mcu debug {program}", "monitor reset halt\n")
    # Enter at the BTN0 prompt. The console ends with its input
    out = sh(f"(echo; sleep 9) | just neorv32_mcu run {program}")
    assert "NEORV32 at 120000000 Hz" in out
    random = re.findall(r"random: 0x(\w{8})", out)
    # every half second, for what the upload leaves of the 9 s
    assert 4 <= len(random) <= 18
    assert len(set(random)) == len(random)


def test_sysid():
    """The Rust program says which build it runs on: the one whose bitstream we just loaded."""
    header = (REPO / "build/cmod_a7/neorv32_mcu/build_info.svh").read_text()
    info = dict(re.findall(r"BUILD_INFO_(\w+) \d+'[hb](\w+)", header))
    major, minor, patch = bytes.fromhex(info["VERSION"])[1:]
    out = start("hello_rust")
    assert f"design: NMCU v{major}.{minor}.{patch}\n" in out
    git, built = re.search(r"git:    (.*)\nbuilt:  (.*) UTC", out).groups()
    assert git.startswith(info["GIT_HASH"])
    assert ("uncommitted" in git) == (info["GIT_DIRTY"] == "1")
    # the dates and times, without their separators
    assert (
        re.sub(r"\D", "", git.split(", ")[1]) == info["GIT_DATE"] + info["GIT_TIME"][2:]
    )
    assert re.sub(r"\D", "", built) == info["BUILD_DATE"] + info["BUILD_TIME"][2:]


def start(program: str, env: str = "") -> str:
    """Load a program over JTAG, and what it prints in its first seconds."""
    sh(f"{env} just neorv32_mcu build {program}")
    return sh(
        f"sleep 5 | just neorv32_mcu console & echo load | just neorv32_mcu debug {program} >&2; wait"
    )


def test_board():
    """SRAM, flash and XADC. The flash keeps the count of starts through a reset."""
    counts = []
    for _ in range(2):
        out = start("board")
        assert "SRAM: 512 KB, ok" in out
        assert re.search(r"JEDEC ID 0x00(c22016|20ba16)", out)  # Macronix or Micron
        counts.append(int(re.search(r"starts of this program: (\d+)", out)[1]))
        vccint, vccaux = map(
            int, re.search(r"INT (\d+) mV.*AUX (\d+) mV", out).groups()
        )
        assert 950 <= vccint <= 1050 and 1710 <= vccaux <= 1890
        assert 10 < float(re.search(r"([\d.]+) C", out)[1]) < 85
    assert counts[0] > 0 and counts[1] == counts[0] + 1


def test_program_in_sram():
    out = start("hello", "CODE=sram DATA=sram")
    assert "hello from a NEORV32" in out and out.count("random: 0x") >= 4


def test_debug():
    """GDB loads a program over JTAG, stops it at a breakpoint, and a watchpoint sees each write to the LED."""
    sh("just neorv32_mcu build hello")
    led = "*(unsigned*)0xFFFC0004"  # GPIO output register, LED1 is bit 15
    out = sh(
        "just neorv32_mcu debug hello",
        f"load\nbreak neorv32_gpio_pin_toggle\ncontinue\nbacktrace\ndelete\nwatch {led}\n"
        + f"continue\nprint {led}\n" * 2,
    )
    assert re.search(r"#1 .* in main \(\)", out)
    assert re.findall(r"\$\d = (\d+)", out) == ["32768", "0"]
