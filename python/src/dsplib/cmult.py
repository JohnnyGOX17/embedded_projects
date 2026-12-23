"""Complex multiplier model, bit-exact with hdl/dsp/cmult/cmult.sv.

The full-precision product is scaled by 2**-shift and rounded once, to nearest with ties to
even (convergent rounding), which adds no DC bias. The HDL's 3- and 4-multiplier versions
compute the same exact sums, so one model covers both.
"""

import numpy as np


def round_even(x, shift: int) -> np.ndarray:
    """x / 2**shift rounded to nearest, ties to even; exact for |x| < 2**53."""
    return np.rint(np.ldexp(np.asarray(x, dtype=float), -shift)).astype(np.int64)


def cmult(
    a_i, a_q, b_i, b_q, shift: int = 15, conj_b: bool = False
) -> tuple[np.ndarray, np.ndarray]:
    """Return integer (p_i, p_q) = round(a * b / 2**shift), or a * conj(b) with conj_b."""
    a_i, a_q, b_i, b_q = (np.asarray(v, dtype=np.int64) for v in (a_i, a_q, b_i, b_q))
    if conj_b:
        b_q = -b_q
    return (
        round_even(a_i * b_i - a_q * b_q, shift),
        round_even(a_q * b_i + a_i * b_q, shift),
    )
