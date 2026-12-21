# Runs on the PLUTO (piped in by `just pluto load`): reprogram the FPGA with /lib/firmware/dsplib.bit.bin.
# Every driver on fabric registers (or, like ad9361, on PS SPI/GPIO routed through the fabric) is
# unbound first so nothing touches the PL mid-load, then rebound so the AD9361 is reset, re-initialized
# and its LVDS interface retuned against the new bitstream.
# shortcut: this list is the stock ADI design's; a design that adds a driver on PL needs its device added here.
set -e

# named after its device-tree bus node: amba: on ADI's release image, axi: on our Yocto build
fake=$(cd /sys/bus/platform/devices && echo *:iio_axi_tdd_0@0)
# bus driver device, consumers first; rebinding walks the list backwards
devices="platform adi_iio_fakedev $fake
platform cf_axi_dds 79024000.cf-ad9361-dds-core-lpc
platform cf_axi_adc 79020000.cf-ad9361-lpc
platform adi-axi-tdd 7c440000.axi-tdd-0
platform dma-axi-dmac 7c420000.dma-controller
platform dma-axi-dmac 7c400000.dma-controller
spi ad9361 spi0.0
platform xilinx_spi 7c430000.spi
platform xiic-i2c 41600000.i2c"

echo "$devices" | while read -r bus drv dev; do
    [ -e "/sys/bus/$bus/devices/$dev/driver" ] && echo "$dev" > "/sys/bus/$bus/drivers/$drv/unbind"
done
echo "unbound PL drivers"

mgr=/sys/class/fpga_manager/fpga0
echo 0 > $mgr/flags  # full (not partial) reconfiguration
echo dsplib.bit.bin > $mgr/firmware
state=$(cat $mgr/state)
echo "fpga0: $state"
[ "$state" = operating ] || { echo "FPGA load failed"; exit 1; }

# a supplier's bind can auto-probe its consumers, so only bind what is still unbound
echo "$devices" | sed -n '1!G;h;$p' | while read -r bus drv dev; do
    [ -e "/sys/bus/$bus/devices/$dev/driver" ] || echo "$dev" > "/sys/bus/$bus/drivers/$drv/bind"
done

unbound=$(echo "$devices" | while read -r bus drv dev; do [ -e "/sys/bus/$bus/devices/$dev/driver" ] || echo "$dev"; done)
[ -z "$unbound" ] || { echo "not rebound: $unbound"; dmesg | tail -20; exit 1; }
dmesg | grep -E 'ad9361|cf_axi' | tail -4
echo "rebound PL drivers"
