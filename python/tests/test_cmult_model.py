from fractions import Fraction

import numpy as np
from dsplib.cmult import cmult, round_even


def test_round_even_is_exact_and_unbiased():
    shift = 3
    x = np.arange(-64, 64)  # whole periods of the rounding pattern, both signs
    y = round_even(x, shift)
    # Python rounds a Fraction half to even, exactly
    assert y.tolist() == [round(Fraction(int(v), 1 << shift)) for v in x]
    assert np.sum((y << shift) - x) == 0


def test_cmult_matches_exact_product():
    rng = np.random.default_rng(0)
    a_i, a_q = rng.integers(-(2**24), 2**24, (2, 1000))
    b_i, b_q = rng.integers(-(2**17), 2**17, (2, 1000))
    for conj_b in (False, True):
        p_i, p_q = cmult(a_i, a_q, b_i, b_q, shift=17, conj_b=conj_b)
        s = -1 if conj_b else 1
        for k in range(1000):
            ai, aq, bi, bq = (int(v[k]) for v in (a_i, a_q, b_i, b_q))
            assert p_i[k] == round(Fraction(ai * bi - s * aq * bq, 2**17))
            assert p_q[k] == round(Fraction(aq * bi + s * ai * bq, 2**17))
