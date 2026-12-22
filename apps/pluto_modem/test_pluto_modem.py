"""Hardware test of the pluto_modem design, loaded on an attached PLUTO: `just pluto load pluto_modem`, then
`uv run pytest apps/pluto_modem`. The AD9361 loops TX back to RX digitally with its TX LO off, so nothing is radiated.
"""

import re
import subprocess
from pathlib import Path

import numpy as np
import pytest

ROOT = Path(__file__).parents[2]
BUILD_INFO = ROOT / "build/pluto/pluto_modem/build_info.svh"
N = 4096  # samples in the cyclic TX buffer


def pluto(script: str, stdin: bytes | None = None) -> bytes:
    r = subprocess.run(
        ["just", "pluto", "ssh", f"set -e; {script}"],
        cwd=ROOT,
        input=stdin,
        capture_output=True,
        check=False,
        timeout=60,
    )
    assert r.returncode == 0, r.stderr.decode()
    return r.stdout


def set_rate(sps: int) -> None:
    pluto(f"iio_attr -c -i ad9361-phy voltage0 sampling_frequency {sps} >/dev/null")


def loop_back(iq: np.ndarray) -> np.ndarray:
    """Send N I/Q pairs (12-bit) over and over; return 4N received ones, from a single DMA transfer."""
    out = pluto(
        "cat > /tmp/tx.iq;"
        f"iio_writedev -c -b {N} cf-ad9361-dds-core-lpc voltage0 voltage1 < /tmp/tx.iq >/dev/null 2>&1 & tx=$!;"
        # the first capture flushes samples from before TX started
        f"sleep 1; iio_readdev -b {4 * N} -s {4 * N} cf-ad9361-lpc voltage0 voltage1 >/dev/null;"
        f"iio_readdev -b {4 * N} -s {4 * N} cf-ad9361-lpc voltage0 voltage1; kill $tx; wait $tx || true; rm /tmp/tx.iq",
        (iq * 16).astype("<i2").tobytes(),  # the DAC takes the top 12 bits
    )
    return np.frombuffer(out, "<i2").reshape(-1, 2)


@pytest.fixture(scope="module")
def loopback():
    phy = "iio_attr -c -o ad9361-phy"
    rate = int(pluto("iio_attr -c -i ad9361-phy voltage0 sampling_frequency"))
    pluto(
        f"{phy} altvoltage1 powerdown 1 >/dev/null; iio_attr -D ad9361-phy loopback 1 >/dev/null"
    )
    yield
    pluto("iio_attr -D ad9361-phy loopback 0 >/dev/null")
    set_rate(rate)
    pluto(f"{phy} altvoltage1 powerdown 0 >/dev/null")


def test_system_id():
    """The registers read what the last build generated, and an unmapped address is a bus error, not a hang."""
    want = re.findall(r"`define BUILD_INFO_\w+ \d+'[hb](\w+)", BUILD_INFO.read_text())
    got = pluto(
        "for i in 0 1 2 3 4 5 6 7; do devmem $((0x45000000 + 4 * i)); done"
    ).split()
    assert [int(v, 16) for v in got] == [int.from_bytes(b"MDEM", "big")] + [
        int(v, 16) for v in want
    ]
    assert (
        pluto("devmem 0x45010000 >/dev/null 2>&1 || echo $?").strip() == b"135"
    )  # 128 + SIGBUS


@pytest.mark.parametrize("msps", [4, 61.44])
def test_dma_loopback(loopback, msps):
    """Random samples come back bit-exact and without gaps, up to the AD9361's highest rate."""
    set_rate(int(msps * 1e6))
    tx = np.random.default_rng(1).integers(-2048, 2048, (N, 2))
    rx = loop_back(tx)
    corr = np.fft.ifft(np.fft.fft(rx[:N] @ [1, 1j]) * np.conj(np.fft.fft(tx @ [1, 1j])))
    lag = int(np.argmax(np.abs(corr)))
    np.testing.assert_array_equal(rx, np.roll(np.tile(tx, (4, 1)), lag, axis=0))
