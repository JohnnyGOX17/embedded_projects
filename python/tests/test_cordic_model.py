import numpy as np
import pytest
from dsplib.cordic import atan_table, cordic, error_bound, gain

# (w, phase_w, iterations)
CONFIGS = [(16, 32, 18), (12, 24, 12), (16, 32, 12), (8, 16, 10)]


def inputs(w, phase_w, n=50_000, seed=0):
    """Random full-range vectors and angles, plus tiny vectors and full-scale corners."""
    rng = np.random.default_rng(seed)
    fs = 1 << (w - 1)
    x, y = rng.integers(-fs, fs, n), rng.integers(-fs, fs, n)
    x[:1000], y[:1000] = rng.integers(-4, 5, 1000), rng.integers(-4, 5, 1000)
    x[1000:1004], y[1000:1004] = [-fs, -fs, fs - 1, -fs], [-fs, fs - 1, -fs, 0]
    return x, y, rng.integers(0, 1 << phase_w, n)


def test_tables():
    # 45, 26.57 and 14.04 deg
    assert atan_table(3, 32) == [1 << 29, 0x12E4051E, 0x09FB385B]
    assert abs(gain(32) - 1.6467602581210656) < 1e-15


@pytest.mark.parametrize("w, phase_w, n", CONFIGS)
def test_rotation_within_bound(w, phase_w, n):
    x, y, z = inputs(w, phase_w)
    xo, yo, _ = cordic(x, y, z, w, phase_w, n)
    th = 2 * np.pi * z / 2.0**phase_w
    bound, _ = error_bound(np.hypot(x, y), w, phase_w, n)
    assert np.all(np.abs(xo - (x * np.cos(th) - y * np.sin(th))) <= bound)
    assert np.all(np.abs(yo - (x * np.sin(th) + y * np.cos(th))) <= bound)
    assert np.abs(np.concatenate([xo, yo])).max() < 1 << w  # fits w + 1 bits


@pytest.mark.parametrize("w, phase_w, n", CONFIGS)
def test_vectoring_within_bound(w, phase_w, n):
    x, y, z = inputs(w, phase_w)
    xo, _, zo = cordic(x, y, z, w, phase_w, n, vectoring=True)
    mag = np.hypot(x, y)
    mag_bound, phase_bound = error_bound(mag, w, phase_w, n)
    assert np.all(np.abs(xo - mag) <= mag_bound)
    nz = mag > 0  # the angle of (0, 0) is undefined
    angle = 2 * np.pi * (zo - z) / 2.0**phase_w  # z_out = z_in + atan2(y, x)
    err = np.abs(np.angle(np.exp(1j * (angle - np.arctan2(y, x)))))
    assert np.all(err[nz] <= phase_bound[nz])
