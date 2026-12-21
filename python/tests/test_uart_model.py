from dsplib.uart import EVEN, NONE, ODD, clks_per_bit, frame


def test_frame_layout():
    assert frame(0x55) == [0, 1, 0, 1, 0, 1, 0, 1, 0, 1]  # 8N1, LSB first
    assert frame(0b10011, data_w=5, stop_bits=2) == [0, 1, 1, 0, 0, 1, 1, 1]


def test_parity_over_all_chars():
    for c in range(128):
        ones = c.bit_count()
        for parity, total in ((EVEN, 0), (ODD, 1)):
            f = frame(c, data_w=7, parity=parity)
            assert len(f) == 10 and f[1:8] == frame(c, data_w=7, parity=NONE)[1:8]
            assert (ones + f[8]) % 2 == total


def test_clks_per_bit_rounds():
    assert clks_per_bit(12_000_000, 115_200) == 104  # 104.17
    assert clks_per_bit(12_000_000, 921_600) == 13  # 13.02
    assert clks_per_bit(100_000_000, 230_400) == 434  # 434.03
    assert clks_per_bit(10, 4) == 3  # 2.5 rounds up, as in the HDL
