"""Complex mixer (NCO + complex multiplier) model, bit-exact with hdl/dsp/mixer/mixer.sv.

Mixes I/Q samples with the NCO's tone: down-conversion multiplies by its conjugate (shift by
-f), up-conversion by the tone itself (shift by +f), where f = phase_inc / 2**phase_w cycles
per sample. No filtering or rate change.
"""

import numpy as np

from dsplib.cmult import cmult
from dsplib.nco import nco


def mixer(
    i,
    q,
    phase_inc,
    down: bool = True,
    in_w: int = 16,
    out_w: int | None = None,
    nco_w: int = 16,
    real_only: bool = False,
    **nco_kwargs,
) -> tuple[np.ndarray, np.ndarray]:
    """Return integer (i_out, q_out), one per input sample; q_out is 0 with real_only.

    `phase_inc` is a scalar or a per-sample array. Outputs are out_w bits (default in_w + 1)
    with the input's full scale at 2**(out_w - 2). nco_kwargs: phase_w, addr_w, dither.
    """
    out_w = in_w + 1 if out_w is None else out_w
    cos, sin = nco(phase_inc, len(i), out_w=nco_w, **nco_kwargs)
    i_out, q_out = cmult(i, q, cos, sin, shift=in_w + nco_w - out_w, conj_b=down)
    return i_out, np.zeros_like(q_out) if real_only else q_out
