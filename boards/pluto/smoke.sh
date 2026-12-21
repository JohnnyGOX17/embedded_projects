# Runs on the PLUTO (piped in by `just pluto smoke`): is the FPGA programmed, are the AD9361 IIO
# devices probed, and does RX DMA return live samples?
set -e
fail() { echo "SMOKE FAIL: $*"; exit 1; }

state=$(cat /sys/class/fpga_manager/fpga0/state)
echo "fpga0: $state"
[ "$state" = operating ] || fail "FPGA manager state is $state"

for dev in ad9361-phy cf-ad9361-lpc cf-ad9361-dds-core-lpc; do
    grep -qx "$dev" /sys/bus/iio/devices/iio:device*/name || fail "IIO device $dev not probed"
done
echo "iio: ad9361-phy cf-ad9361-lpc cf-ad9361-dds-core-lpc"

# 16384 samples x (I, Q) x int16
n=$(iio_readdev -b 4096 -s 16384 cf-ad9361-lpc voltage0 voltage1 | wc -c)
[ "$n" -eq 65536 ] || fail "RX capture returned $n bytes, expected 65536"
# receiver noise alone gives many distinct values; a stuck data path gives one or two
distinct=$(iio_readdev -b 4096 -s 4096 cf-ad9361-lpc voltage0 voltage1 | od -An -v -td2 -w2 | sort -u | wc -l)
[ "$distinct" -gt 16 ] || fail "RX samples look stuck: $distinct distinct values"
echo "rx: $n bytes, $distinct distinct values in 4096 samples"
echo "SMOKE OK"
