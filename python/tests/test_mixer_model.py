import numpy as np
import pytest
from dsplib.mixer import mixer

N = 4096


def samples(limit: int) -> np.ndarray:
    return np.random.default_rng(0).integers(-limit, limit, (2, N))


@pytest.mark.parametrize("down", [True, False])
@pytest.mark.parametrize("out_w", [17, 20, 14])
def test_matches_ideal_mixer(down, out_w):
    # A tuning word with no bits below the ROM's phase resolution: no phase truncation
    i, q = samples(2**15)
    k = 397
    i_out, q_out = mixer(i, q, k << 20, down=down, out_w=out_w)
    theta = (
        2 * np.pi * (k * np.arange(N) + 0.5) / 2**12
    )  # half-LSB offset, as in the NCO
    amp = (2**15 - 1) / 2**15
    ideal = (
        (i + 1j * q) * amp * np.exp((-1j if down else 1j) * theta) * 2.0 ** (out_w - 17)
    )
    # output rounding, plus the NCO's rounding scaled by the input
    bound = 0.5 + np.abs(i + 1j * q) * np.sqrt(0.5) / 2**15 * 2.0 ** (out_w - 17) + 1e-6
    assert np.all(np.abs(i_out - ideal.real) <= bound)
    assert np.all(np.abs(q_out - ideal.imag) <= bound)
    assert max(np.abs(i_out).max(), np.abs(q_out).max()) < 2 ** (out_w - 1)


def test_up_then_down_returns_the_input():
    # The two NCOs are exact conjugates, so even phase-truncation error cancels
    i, q = samples(1000)
    i2, q2 = mixer(*mixer(i, q, 0x0123_4567, down=False), 0x0123_4567, in_w=17)
    bound = (
        0.5 + np.sqrt(0.5) + 0.15
    )  # both roundings, and gain error at |x| <= 1000 * sqrt(2)
    assert np.abs(i2 - i).max() <= bound and np.abs(q2 - q).max() <= bound
