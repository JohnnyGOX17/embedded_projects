"""Over-the-air check of a PLUTO with one antenna on TX and one on RX: `uv run python apps/pluto_modem/ota_qpsk.py [Msym/s [MHz]]`.

Sends bursts of random QPSK (2 Msym/s unless given, 75% on) for about 2 s, and counts bit errors in 4 received ones.
The same data with the TX LO off must not be received: that rules out a digital path inside the chip.
Plots what was sent and received to build/pluto/pluto_modem/ota_qpsk_<Msym/s>M_bw<MHz>.png.
It transmits, at 40 dB below full power, in the 902-928 MHz band, which is licence-free only in the Americas.
"""

import sys
from datetime import datetime

import matplotlib as mpl
import numpy as np
from dsplib.plot import COLORS, INK_2, MUTED, STYLE
from matplotlib.figure import Figure
from scipy.signal import resample, welch
from test_pluto_modem import ROOT, N, loop_back, pluto

LO = 915_000_000
SPS = 2  # samples per symbol
RATE = round(float(sys.argv[1] if len(sys.argv) > 1 else 2) * SPS * 1e6)  # samples/s
# rf_bandwidth; above 20 MHz the PLUTO must run as an AD9364 (boards/pluto/README.md)
BANDWIDTH = min(RATE, round(float(sys.argv[2] if len(sys.argv) > 2 else 26) * 1e6))
SYMBOLS = 1536  # in a burst; the rest of the N samples is silence
RX_GAIN = 40
BETA = 0.25  # roll-off
FULL_SCALE = 2048  # 12-bit samples
PLOT = (
    ROOT
    / f"build/pluto/pluto_modem/ota_qpsk_{RATE / SPS / 1e6:g}M_bw{BANDWIDTH / 1e6:g}.png"
)

F = np.fft.fftfreq(N)
# root-raised-cosine filter; TX repeats every N samples, so filtering and shifting by FFT is exact
RRC = np.sqrt(
    0.5 - 0.5 * np.sin(np.pi * np.clip((np.abs(F) * SPS - 0.5) / BETA, -0.5, 0.5))
)
# in the order they are written back: the RX gain can only be set in manual mode
SETTINGS = {
    "rate": "-i ad9361-phy voltage0 sampling_frequency",
    "tx_lo": "-o ad9361-phy altvoltage1 frequency",
    "rx_lo": "-o ad9361-phy altvoltage0 frequency",
    "tx_bw": "-o ad9361-phy voltage0 rf_bandwidth",
    "rx_bw": "-i ad9361-phy voltage0 rf_bandwidth",
    "rx_gain": "-i ad9361-phy voltage0 hardwaregain",
    "rx_gain_mode": "-i ad9361-phy voltage0 gain_control_mode",
    "tx_gain": "-o ad9361-phy voltage0 hardwaregain",
    "tx_lo_off": "-o ad9361-phy altvoltage1 powerdown",
}


def get(attrs) -> list[str]:
    lines = pluto("; ".join(f"iio_attr -c {a}" for a in attrs)).decode().splitlines()
    return [
        line.split()[0] for line in lines
    ]  # gains read as "40.0 dB", but only the number can be written


def put(**values) -> None:
    pluto(
        "; ".join(
            f"iio_attr -c {SETTINGS[k]} {v} >/dev/null" for k, v in values.items()
        )
    )


def shift(x: np.ndarray, delay: float) -> np.ndarray:
    """One period of a signal, `delay` samples earlier."""
    return np.fft.ifft(np.fft.fft(x) * np.exp(2j * np.pi * F * delay))


def receive(rx: np.ndarray, sym: np.ndarray, x: np.ndarray):
    """The symbols of one burst, its delay in samples and its gain. The known symbols only set those last two."""
    y = np.fft.ifft(np.fft.fft(rx) * RRC)
    corr = resample(np.fft.ifft(np.fft.fft(y) * np.conj(np.fft.fft(x))), 128 * N)
    delay = np.argmax(np.abs(corr)) / 128
    got = shift(y, delay)[: SYMBOLS * SPS : SPS]
    gain = np.vdot(sym, got) / SYMBOLS
    return got / gain, delay, gain


def trial(name: str, tx: np.ndarray, sym: np.ndarray, x: np.ndarray):
    """Send tx, and return the bit errors and EVM of 4 bursts, and the received samples."""
    rx = loop_back(np.stack([tx.real, tx.imag], 1)) @ [1, 1j]
    got = np.concatenate([receive(r, sym, x)[0] for r in rx.reshape(4, N)])
    sent = np.tile(sym, 4)
    errors = int(np.sum(got.real * sent.real < 0) + np.sum(got.imag * sent.imag < 0))
    evm = np.sqrt(np.mean(np.abs(got - sent) ** 2))
    level = 10 * np.log10(np.mean(np.abs(rx - rx.mean()) ** 2) / FULL_SCALE**2)
    print(
        f"{name}: {errors} bit errors in {8 * SYMBOLS}, EVM {100 * evm:.1f} %, RX level {level:.1f} dBFS"
    )
    return errors, evm, rx


def plot(tx, rx, rx_off, sym, x, errors: int, evm: float) -> None:
    """Rows: sent, received. Columns: waveform, constellation, spectrum."""
    first = slice(0, 44 * SPS)  # shown of the waveform, with 4 symbols before the burst
    t = np.arange(first.stop) / RATE * 1e6 - 4 * SPS / RATE * 1e6
    _, delay, gain = receive(rx[:N], sym, x)
    aligned = shift(rx[:N], delay) * np.exp(-1j * np.angle(gain))
    rows = [
        ("Sent", tx, tx, [receive(tx, sym, x)[0]]),
        ("Received", aligned, rx, [receive(r, sym, x)[0] for r in rx.reshape(4, N)]),
    ]
    style = {**STYLE, "axes.prop_cycle": mpl.cycler(color=COLORS)}
    with mpl.rc_context(style):
        fig = Figure(figsize=(13, 7.5))
        fig.suptitle(
            f"Over-the-air QPSK at {LO / 1e6:g} MHz, {RATE / SPS / 1e6:g} Msym/s  ·  EVM {100 * evm:.1f} %, {errors} bit errors in "
            f"{8 * SYMBOLS}  ·  {datetime.now():%Y-%m-%d %H:%M}",
            x=0.01,
            ha="left",
            fontsize=9.5,
            color=INK_2,
        )
        axes = fig.subplots(2, 3, width_ratios=[1.5, 1, 1.5])
        for (name, wave, samples, symbols), (ax_t, ax_c, ax_f) in zip(
            rows, axes, strict=True
        ):
            w = np.roll(wave, 4 * SPS)[first] / FULL_SCALE
            ax_t.plot(t, w.real, lw=1.4, label="I")
            ax_t.plot(t, w.imag, lw=1.4, label="Q")
            ax_t.legend(
                loc="lower right", bbox_to_anchor=(1, 1), ncols=2, borderaxespad=0.3
            )
            ax_t.set(
                title=f"{name}: start of the burst",
                xlabel="Time (µs)",
                ylabel="Amplitude (of full scale)",
            )
            ax_t.margins(y=0.08)

            s = np.concatenate(symbols)
            ax_c.plot(sym.real, sym.imag, "+", ms=26, mew=0.8, color=MUTED)  # ideal
            ax_c.plot(s.real, s.imag, "o", ms=2, mew=0, alpha=0.4, color=COLORS[0])
            ax_c.set(
                title=f"{name}: {len(s)} symbols"
                + (f", EVM {100 * evm:.1f} %" if name == "Received" else ""),
                xlabel="I",
                ylabel="Q",
                xlim=(-1.2, 1.2),
                ylim=(-1.2, 1.2),
                aspect="equal",
            )

            spectra = [("", samples, COLORS[0])]
            if name == "Received":
                spectra = [
                    ("TX LO off", rx_off, MUTED),
                    ("TX LO on", samples, COLORS[0]),
                ]
            for label, v, color in spectra:
                f, p = welch(v / FULL_SCALE, RATE, nperseg=1024, return_onesided=False)
                ax_f.plot(
                    np.fft.fftshift(f) / 1e6,
                    10 * np.log10(np.fft.fftshift(p) * 1e3),
                    lw=1.4,
                    color=color,
                    label=label,
                )
            if name == "Received":
                ax_f.legend(
                    loc="lower right", bbox_to_anchor=(1, 1), ncols=2, borderaxespad=0.3
                )
            ax_f.set(
                title=f"{name}: spectrum",
                xlabel=f"Offset from {LO / 1e6:g} MHz (MHz)",
                ylabel="Power (dBFS per kHz)",
            )
        PLOT.parent.mkdir(parents=True, exist_ok=True)
        fig.savefig(PLOT, dpi=150)
    print(f"plot: {PLOT.relative_to(ROOT)}")


def main() -> int:
    # equal counts of the 4 symbols: the AD9361's DC and quadrature tracking takes an imbalance in the repeated data for
    # its own error, and distorts the signal
    k = np.random.default_rng().permutation(np.arange(SYMBOLS) % 4)
    sym = np.exp(1j * np.pi / 4 * (2 * k + 1))
    x = np.zeros(N, complex)
    x[: SYMBOLS * SPS : SPS] = sym
    tx = np.fft.ifft(np.fft.fft(x) * RRC)
    tx = np.round(tx * 2000 / np.abs(tx).max())

    saved = dict(zip(SETTINGS, get(SETTINGS.values()), strict=True))
    try:
        put(tx_gain=-40, rate=RATE)
        put(tx_lo=LO, rx_lo=LO, tx_bw=BANDWIDTH, rx_bw=BANDWIDTH)
        put(rx_gain_mode="manual", rx_gain=RX_GAIN, tx_lo_off=1)
        off, _, rx_off = trial("TX LO off", tx, sym, x)
        put(tx_lo_off=0)
        on, evm, rx = trial("TX LO on ", tx, sym, x)
    finally:
        put(**saved)
    plot(tx, rx, rx_off, sym, x, on, evm)
    ok = on == 0 and off > SYMBOLS  # about half of the 8 * SYMBOLS bits, by chance
    print("OTA OK" if ok else "OTA FAILED")
    return not ok


if __name__ == "__main__":
    sys.exit(main())
