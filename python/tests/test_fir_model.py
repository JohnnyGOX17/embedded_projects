from fractions import Fraction

import numpy as np
import pytest
from dsplib.fir import coef_init, coef_writes, fir, folded, polyphase_fir
from dsplib.fir_design import polyphase, quantize, rrc
from scipy.signal import upfirdn


@pytest.mark.parametrize(
    "beta", [0.2, 0.25, 0.5, 1.0]
)  # 0.25 and 0.5 land taps on 1/(4 beta)
def test_rrc_pair_has_no_isi(beta):
    sps = 4
    h = rrc(beta, sps, span=64)
    assert len(h) == 64 * sps + 1
    np.testing.assert_allclose(h, h[::-1], atol=1e-12)
    pair = np.convolve(h, h)[::sps]
    centre = len(pair) // 2
    assert pair[centre] == pytest.approx(1)
    assert np.abs(np.delete(pair, centre)).max() < 1e-3  # only the truncation is left


def test_rrc_arms_are_delayed_copies():
    bank = polyphase(rrc(0.25, 2, 10, arms=32), 32)
    assert bank.shape == (32, 21)
    np.testing.assert_allclose(np.sum(bank**2, axis=1), 1, atol=2e-3)
    np.testing.assert_allclose(bank[0], rrc(0.25, 2, 10), atol=2e-3)


def test_quantize_fills_the_word():
    for peak in (0.3, 0.9999, 1.0, 3.7):
        h = peak * np.array([1.0, -0.5, 0.123])
        taps, frac = quantize(h, 16)
        assert 2**14 <= np.abs(taps).max() <= 2**15 - 1
        assert np.abs(taps / 2.0**frac - h).max() <= 0.5 / 2.0**frac


@pytest.mark.parametrize("up,down", [(1, 1), (2, 1), (1, 2), (3, 2)])
def test_fir_matches_upfirdn(up, down):
    rng = np.random.default_rng(0)
    x = rng.integers(-(2**15), 2**15, (2, 500))
    h = rng.integers(-(2**15), 2**15, 21)
    y = fir(x, h, up, down)
    np.testing.assert_array_equal(y, upfirdn(h, x, up, down)[:, : y.shape[1]])
    # rounded once, half to even, exactly
    z = fir(x, h, up, down, shift=15)
    assert z[0].tolist() == [round(Fraction(int(v), 2**15)) for v in y[0]]


def test_modem_pulse_shaping_error():
    """The modem's quantized pair: 21 taps up by 2, then the matched filter's 32 arms of 18."""
    rng = np.random.default_rng(0)
    s = rng.integers(0, 2, (2, 3000)) * 2 - 1
    tx, tx_frac = quantize(rrc(0.25, 2, 10), 16)
    rx, rx_frac = quantize(polyphase(rrc(0.25, 2, 9, 32)[:-1], 32), 16)
    x = fir(s * 2**11, tx, up=2, shift=tx_frac)
    n = np.arange(40, 2900)
    y = polyphase_fir(x, rx, 2 * n + 19, 0, rx_frac)
    ref = s[:, 40:2900]
    gain = np.sum(y * ref) / np.sum(ref**2)
    assert gain == pytest.approx(2**11, rel=0.01)
    evm = np.sqrt(np.mean((y - gain * ref) ** 2)) / gain
    assert evm < 0.008


def test_coef_writes_cover_the_bank():
    bank = np.arange(1, 31).reshape(3, 10)
    mem = dict(coef_writes(bank, n_mac=4))  # 3 clocks: k takes 2 bits, mac 2
    for arm in range(3):
        for t in range(12):
            assert mem[arm << 4 | t // 3 << 2 | t % 3] == (
                bank[arm, t] if t < 10 else 0
            )
    assert coef_init([(0, 1), (1, -2)], width=8) == "16'hfe01"


def test_folded_uses_symmetry_where_it_saves():
    odd = polyphase(
        quantize(rrc(0.25, 2, 10), 16)[0], 2
    )  # 11 and 10 taps, both symmetric
    assert folded(odd, 4) == {
        "TAPS": 11,
        "ARMS": 2,
        "N_MAC": 2,
        "SYM": 1,
        "ODD_SHORT": 1,
    }
    assert folded(odd, 11)["SYM"] == 0  # one multiplier either way
    rx = polyphase(
        quantize(rrc(0.25, 2, 9, 32)[:-1], 16)[0], 32
    )  # arms mirror each other instead
    assert folded(rx, 9) == {"TAPS": 18, "ARMS": 32, "N_MAC": 2, "SYM": 0}
    assert folded([1, -2, 3, 0, -3, 2, -1], 4)["SYM"] == -1
    assert folded([1, 2, 3, 4, 4, 3, 2, 1], 4)["N_MAC"] == 1
    writes = dict(coef_writes(odd, 2, sym=1, odd_short=1))  # 3 clocks
    assert [writes[1 << 3 | m << 2 | k] for m in (0, 1) for k in (0, 1, 2)] == [
        *odd[1, :5],
        0,
    ]
