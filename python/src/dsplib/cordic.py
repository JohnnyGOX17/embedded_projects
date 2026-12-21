"""CORDIC model, bit-exact with hdl/dsp/cordic/cordic.sv.

Rotation (vectoring=False) rotates the vector (x, y) by the angle z. Vectoring rotates (x, y)
onto the +x axis: x becomes its magnitude and its angle is added to z. Both outputs are
gain-compensated. Angles are unsigned phase_w-bit fractions of a turn (2**phase_w = 360
degrees), as for the NCO.

Fixed point: inputs gain g = frac_bits() fractional guard bits; each micro-rotation shifts
with floor (arithmetic right shift); the gain constant and atan table are rounded to nearest.
"""

import math

import numpy as np


def frac_bits(iterations: int) -> int:
    """Fractional guard bits: $clog2(iterations) + 2."""
    return (iterations - 1).bit_length() + 2


def atan_table(iterations: int, phase_w: int) -> list[int]:
    """round(atan(2**-i) / (2*pi) * 2**phase_w), as the HDL computes it at elaboration."""
    return [
        math.floor(math.atan(2.0**-i) / (2 * math.pi) * 2.0**phase_w + 0.5)
        for i in range(iterations)
    ]


def gain(iterations: int) -> float:
    """CORDIC gain K = prod(sqrt(1 + 2**-2i)), i < iterations."""
    k = 1.0
    for i in range(iterations):
        k = k * math.sqrt(1.0 + 2.0 ** (-2 * i))
    return k


def comp_const(w: int, iterations: int) -> int:
    """Gain compensation multiplier: round(2**(w+1) / K)."""
    return math.floor(2.0 ** (w + 1) / gain(iterations) + 0.5)


def error_bound(mag, w: int = 16, phase_w: int = 32, iterations: int | None = None):
    """Worst-case error of each output, in output LSBs, for an input vector of magnitude
    `mag` (array or scalar): (rotation x/y and vectoring magnitude, vectoring angle in radians).

    Terms: output rounding (1/2); floor in every micro-rotation (n stages, sqrt(2) * 2**-g
    each); the gain constant's rounding (K * 2**-(w+2) relative); the angle left after n
    micro-rotations (atan(2**-(n-1))) plus the atan table's rounding (n * pi / 2**phase_w).
    """
    n = w + 2 if iterations is None else iterations
    trunc = n * math.sqrt(2) * 2.0 ** -frac_bits(n)
    angle = math.atan(2.0 ** -(n - 1)) + n * math.pi / 2.0**phase_w
    mag = np.asarray(mag, dtype=float)
    xy = 0.5 + trunc + mag * (gain(n) * 2.0 ** -(w + 2) + angle)
    with np.errstate(divide="ignore"):
        phase = angle + np.arcsin(np.minimum(1.0, trunc / mag))
    return xy, phase


def cordic(x, y, z, w=16, phase_w=32, iterations=None, vectoring=False):
    """Return (x_out, y_out, z_out) integer arrays, one per input sample.

    x, y: signed w-bit inputs. z: unsigned phase_w-bit angle. Outputs x, y are signed w+1
    bits; z_out is unsigned phase_w bits. iterations defaults to w + 2.
    """
    n = w + 2 if iterations is None else iterations
    g = frac_bits(n)
    mask = (1 << phase_w) - 1
    half = 1 << (phase_w - 1)
    x = np.asarray(x, dtype=np.int64) << g
    y = np.asarray(y, dtype=np.int64) << g
    z = np.asarray(z, dtype=np.int64) & mask

    # Fold into the half-plane the micro-rotations reach (+-99.9 deg): negate x, y and add
    # 180 deg to z when the vector (vectoring) or the angle (rotation) is outside +-90 deg.
    flip = (
        (x < 0)
        if vectoring
        else (((z >> (phase_w - 1)) ^ (z >> (phase_w - 2))) & 1) == 1
    )
    x, y, z = np.where(flip, -x, x), np.where(flip, -y, y), np.where(flip, z ^ half, z)

    for i, a in enumerate(atan_table(n, phase_w)):
        # rotate counter-clockwise by atan(2**-i)?
        ccw = (y < 0) if vectoring else (z < half)
        dx, dy = y >> i, x >> i
        x, y, z = (
            np.where(ccw, x - dx, x + dx),
            np.where(ccw, y + dy, y - dy),
            np.where(ccw, z - a, z + a) & mask,
        )

    c, s = comp_const(w, n), g + w + 1
    return (x * c + (1 << (s - 1))) >> s, (y * c + (1 << (s - 1))) >> s, z
