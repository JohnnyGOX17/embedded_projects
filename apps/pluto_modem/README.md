# pluto_modem

An OTA modem on the ADALM PLUTO. **Status: experiment.** There is no modem yet: this is the radio alone, written from scratch in RTL as the base to add DSP to.

It is a much simplified shell of ADI's v0.40 design ([`boards/pluto/base`](../../boards/pluto/base)), without a block design. The blocks it keeps are at ADI's addresses and interrupts, so our kernel and IIO work with it. It adds a [system ID](../../hdl/axi/axil_sysid/README.md).

```
just pluto build pluto_modem    # sources -> build/pluto/pluto_modem/system_top.bit{,.bin}, about 5 min
just pluto load pluto_modem     # program the running PLUTO (a power cycle restores the flashed design)
just pluto sysid                # version, Git commit and build time of the design it is running
uv run pytest apps/pluto_modem  # hardware test, needs the design loaded
```

Left out, to make room for DSP:

| Function in ADI's design | DSP48s | Without it |
| --- | ---: | --- |
| x8 FIRs, RX and TX | 44 | The lowest sample rate is the AD9361's: 2.083 MSPS, or 0.521 with its internal FIR loaded |
| Second channel | 14 | 1R1T only, which is the PLUTO's default (U-Boot's `mode` variable) |
| `axi_ad9361`'s DC filter, IQ correction and DDS on the first channel | 14 | The tone and `calib*` settings are still listed in IIO, but do nothing. The AD9361 still does its own DC and quadrature correction |

## Design

```mermaid
flowchart LR
    ps["Zynq PS<br/>(sys_ps7)"]
    ps -- "GP0, AXI3" --> br["axi4_to_axil"] --> dec["axil_decode"]
    dec -- "AXI4-Lite" --> regs["system ID, I2C, SPI,<br/>and every radio block"]
    ad["axi_ad9361"] --> cp["util_cpack2"] --> rx["axi_dmac"] -- HP1 --> ps
    ps -- HP2 --> tx["axi_dmac"] --> up["util_upack2"] --> ad
    ad <--> chip[/"AD9361 pins"/]
```

| File in [`pluto/`](pluto) | |
| --- | --- |
| [`build.tcl`](pluto/build.tcl) | The Vivado project: part, version, strategies, sources, runs, timing check |
| [`files.f`](pluto/files.f) | Source list: ours, and ADI's Verilog straight from the submodule |
| [`ip.tcl`](pluto/ip.tcl) | AMD IP, made with `create_ip`: the PS7 (DDR, MIO, clocks, ports), I2C and SPI |
| [`top.sv`](pluto/top.sv) | PS, reset, register bus and address map, system ID, header pins |
| [`radio.sv`](pluto/radio.sv) | AD9361 interface, pack/unpack, DMA, TDD |
| [`pins.xdc`](pluto/pins.xdc), [`timing.xdc`](pluto/timing.xdc), [`async_reg.xdc`](pluto/async_reg.xdc) | Pins; clocks and clock crossings; synchronizer flip-flops |
| [`devicetree.dtsi`](pluto/devicetree.dtsi) | Device tree changes for the firmware image: tells the drivers that the FIRs are gone |

| Address | Block | IRQ_F2P |
| --- | --- | ---: |
| `0x4160_0000` | `pl_i2c` (AXI IIC), header pins | 15 |
| `0x4500_0000` | `axil_sysid` | |
| `0x7902_0000` | `axi_ad9361` | |
| `0x7C40_0000` | RX `axi_dmac` | 13 |
| `0x7C42_0000` | TX `axi_dmac` | 12 |
| `0x7C43_0000` | `pl_spi` (AXI Quad SPI), header pins | 11 |
| `0x7C44_0000` | `axi_tdd` | |

Everything on the bus runs at 100 MHz (`clk`). The sample side runs on `l_clk`, the AD9361's data clock, at up to 61.44 MHz.

**To add a block:** put it in `files.f`, add a name and an address to `reg_t` and `BASE` in `top.sv`, and connect its `axil_if.s` port to `regs[NAME]`. Sample processing goes in `radio.sv`, between `axi_ad9361` and the pack/unpack blocks. A block with a kernel driver also needs a node in `devicetree.dtsi`, and its device in [`fpga_load.sh`](../../boards/pluto/fpga_load.sh).

**To look inside** after a build: `vivado build/pluto/pluto_modem/project/pluto_modem.xpr`. The next build recreates that project, so changes made in the GUI are lost.

## Notes

- **Version:** set in `build.tcl`. Each build also records the Git commit, whether the tree had uncommitted changes, and the time, in `build/pluto/pluto_modem/build_info.svh`.
- **Sample rate:** set it on `ad9361-phy`. `cf-ad9361-lpc` and `cf-ad9361-dds-core-lpc` have the same setting, but there ADI's driver ignores or refuses most rates.
  After `load`, a PLUTO flashed with `base` still has a device tree that promises the FIRs: those two then also accept 1/8 of the AD9361's rate and report it, while the samples keep coming at the full rate. This design's own firmware image always reports the real rate (`just pluto fw pluto_modem`, then `just pluto ram pluto_modem`).
- **Clock crossings:** ADI's IP packaging writes an exception for each crossing register. Here one `set_max_delay -datapath_only` per clock pair covers them all, so a new crossing is bounded too, but it still needs a proper synchronizer.
- **Boot image:** `just pluto boot` needs an XSA, which only block designs export. Use `base`: the PS settings are the same, so its FSBL fits.

## Verification

[`test_pluto_modem.py`](test_pluto_modem.py) runs on a PLUTO with the AD9361 in digital loopback and its TX LO off, so it doesn't transmit:
- `test_system_id` compares the registers with the last build's `build_info.svh`, and checks that an unmapped address gives a bus error rather than a hang.
- `test_dma_loopback` sends random samples through both DMAs at 4 and 61.44 MSPS. They must come back bit-exact and without gaps.

The loopback test gives the same results on ADI's design.

### Over the air

[`ota_qpsk.py`](ota_qpsk.py) needs an antenna on TX and one on RX, and **transmits**: random QPSK bursts at 915 MHz, 40 dB below full power, for about 2 s. The 902-928 MHz band is licence-free only in the Americas; change `LO` elsewhere.

```sh
uv run python apps/pluto_modem/ota_qpsk.py
```

It passes if 4 bursts arrive without bit errors, and nothing arrives with the TX LO off. It puts the radio's settings back afterwards, and plots the waveform, constellation and spectrum of both sides to `build/pluto/pluto_modem/ota_qpsk.png`. To see how much of the signal comes through the antennas, unscrew the RX one and compare the RX level.
