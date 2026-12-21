"""UART line model, bit-exact with hdl/io/uart/: the line levels of one character's frame.

A frame is a start bit (0), the data bits LSB first, an optional parity bit and 1 or 2 stop
bits (1); the line idles at 1. Each bit lasts clks_per_bit() clock cycles.
"""

NONE, ODD, EVEN = 0, 1, 2  # the HDL's PARITY values


def clks_per_bit(clk_freq_hz: int, baud: int) -> int:
    """Clock cycles per bit, rounded as uart.sv does."""
    return (clk_freq_hz + baud // 2) // baud


def frame(
    char: int, data_w: int = 8, parity: int = NONE, stop_bits: int = 1
) -> list[int]:
    data = [(char >> i) & 1 for i in range(data_w)]
    # even: data + parity hold an even number of ones; odd: flip it
    par = [sum(data) % 2 ^ (parity == ODD)] if parity != NONE else []
    return [0, *data, *par, *[1] * stop_bits]
