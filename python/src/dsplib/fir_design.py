"""FIR coefficient design: float taps, their polyphase arms, and quantization to integers."""

import numpy as np


def rrc(beta: float, sps: int, span: int, arms: int = 1) -> np.ndarray:
    """Root-raised-cosine taps over `span` symbols at `sps` samples per symbol, times `arms` for a
    polyphase bank: `span * sps * arms + 1` of them, symmetric, with roll-off 0 < beta <= 1.

    Each arm (`polyphase(h, arms)`) has unit energy, so a transmit and receive pair at one arm
    has a gain of 1 at the symbol instant, up to the truncation to `span`.
    """
    n = span * sps * arms
    t = (np.arange(n + 1) - n / 2) / (sps * arms)  # in symbols
    den = np.pi * t * (1 - (4 * beta * t) ** 2)
    zero = np.isclose(den, 0)  # t = 0 and +-1/(4 beta), where the limits below apply
    h = np.divide(
        np.sin(np.pi * t * (1 - beta)) + 4 * beta * t * np.cos(np.pi * t * (1 + beta)),
        den,
        out=np.zeros_like(t),
        where=~zero,
    )
    a = np.pi / (4 * beta)
    edge = (
        beta / np.sqrt(2) * ((1 + 2 / np.pi) * np.sin(a) + (1 - 2 / np.pi) * np.cos(a))
    )
    h[zero] = np.where(np.isclose(t[zero], 0), 1 - beta + 4 * beta / np.pi, edge)
    return h * np.sqrt(arms / np.sum(h**2))


def polyphase(h, arms: int) -> np.ndarray:
    """Split taps into `arms` rows, arm a holding h[a::arms], padded with zeros to equal length."""
    h = np.asarray(h)
    return np.pad(h, (0, -len(h) % arms)).reshape(-1, arms).T


def quantize(h, width: int) -> tuple[np.ndarray, int]:
    """Round taps to `width`-bit integers, scaled by the largest power of two that fits.

    Returns (integer taps, frac): h ~ taps / 2**frac, so filtering with `shift=frac` keeps the
    design's gain exactly.
    """
    h = np.asarray(h, dtype=float)
    full_scale = 2 ** (width - 1) - 1
    frac = int(np.floor(np.log2(full_scale / np.abs(h).max())))
    if np.abs(np.rint(np.ldexp(h, frac + 1))).max() <= full_scale:  # rounds down to fit
        frac += 1
    return np.rint(np.ldexp(h, frac)).astype(np.int64), frac
