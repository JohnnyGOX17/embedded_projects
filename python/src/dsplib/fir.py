"""FIR and polyphase FIR model, bit-exact with hdl/dsp/fir_mac/fir_mac.sv.

Every output is one exact sum of products, scaled by 2**-shift and rounded once, to nearest with
ties to even. How the HDL divides the taps among multipliers doesn't change the result.
"""

import numpy as np

from dsplib.cmult import round_even


def polyphase_fir(x, bank, newest, arm=0, shift: int = 0) -> np.ndarray:
    """One output per entry of `newest` and `arm`: round(sum_k bank[arm, k] x[newest - k] / 2**shift).

    x holds integer samples along its last axis (e.g. shape (2, n) for I and Q) and is 0 before
    index 0. This is the HDL's push/start interface: `newest` is the last sample pushed.
    """
    x, bank = np.asarray(x, dtype=np.int64), np.atleast_2d(bank).astype(np.int64)
    newest, arm = np.broadcast_arrays(newest, arm)
    taps = bank.shape[1]
    padded = np.concatenate([np.zeros((*x.shape[:-1], taps), np.int64), x], axis=-1)
    window = padded[..., np.asarray(newest)[:, None] + taps - np.arange(taps)]
    return round_even(np.sum(window * bank[arm], axis=-1), shift)


def fir(x, h, up: int = 1, down: int = 1, shift: int = 0) -> np.ndarray:
    """Filter x with integer taps h, changing its rate by up/down: insert up-1 zeros after every
    sample, filter, keep every down-th output. Only the outputs that are kept are computed."""
    bank = np.pad(h, (0, -len(h) % up)).reshape(-1, up).T
    n = np.arange(0, np.shape(x)[-1] * up, down)
    return polyphase_fir(x, bank, n // up, n % up, shift)


def folded(bank, clocks: int) -> dict:
    """The fir_mac.sv parameters that filter with `bank` (arms x integer taps) at an output every
    `clocks` clocks, on the fewest multipliers. Symmetric or antisymmetric arms are detected, and
    used where they save one."""
    bank = np.atleast_2d(bank)
    arms, taps = bank.shape
    p = {"TAPS": taps, "ARMS": arms, "N_MAC": -(-taps // clocks), "SYM": 0}
    n_mac = -(-((taps + 1) // 2) // clocks)
    for sym in (1, -1):
        for odd_short in (0, 1):
            mirrored = [
                np.array_equal(row[: taps - s], sym * row[: taps - s][::-1])
                and not row[taps - s :].any()
                for row, s in zip(bank, np.arange(arms) % 2 * odd_short)
            ]
            if all(mirrored) and n_mac < p["N_MAC"]:
                p |= {"N_MAC": n_mac, "SYM": sym, "ODD_SHORT": odd_short}
    return p


def coef_writes(bank, n_mac: int, sym: int = 0, odd_short: int = 0) -> list[tuple]:
    """(h_addr, h_data) pairs that load a bank into fir_mac.sv, tap 0 meeting the newest sample.

    h_addr is {arm, mac, k}: each multiplier holds clks taps of every arm. With sym that is only
    the first half of an arm and its middle tap; the rest is 0.
    """
    bank = np.array(np.atleast_2d(bank))
    arms, taps = bank.shape
    if sym:
        for a, row in enumerate(bank):
            row[(taps - a % 2 * odd_short + 1) // 2 :] = 0
        taps = (taps + 1) // 2
    clks = -(-taps // n_mac)
    k_w, mac_w = (max((n - 1).bit_length(), 1) for n in (clks, n_mac))
    slots = np.zeros((arms, 1 << mac_w, 1 << k_w), np.int64)
    slots[:, :n_mac, :clks] = np.pad(
        bank[:, :taps], ((0, 0), (0, clks * n_mac - taps))
    ).reshape(arms, n_mac, clks)
    return list(enumerate(slots.ravel().tolist()))


def coef_init(writes, width: int) -> str:
    """The same writes as a literal for fir_mac.sv's COEFS: the coefficients at power-up."""
    value = sum((h & (1 << width) - 1) << addr * width for addr, h in writes)
    return f"{len(writes) * width}'h{value:x}"
