# Digilent CMOD A7 (rev B) on-board I/O, from Digilent's Cmod-A7-Master.xdc. Shared by every
# design on this board: a design declares only the ports it uses (-quiet skips the rest;
# a used port missing here still fails bitgen as unconstrained). DIP header pins: copy from
# https://github.com/Digilent/digilent-xdc/blob/master/Cmod-A7-Master.xdc when a design needs them.

# 12 MHz oscillator
set_property -dict { PACKAGE_PIN L17 IOSTANDARD LVCMOS33 } [get_ports sysclk]
create_clock -name sys_clk_pin -period 83.33 -waveform {0 41.66} [get_ports sysclk]

# LEDs (active high)
set_property -quiet -dict { PACKAGE_PIN A17 IOSTANDARD LVCMOS33 } [get_ports -quiet {led[0]}]
set_property -quiet -dict { PACKAGE_PIN C16 IOSTANDARD LVCMOS33 } [get_ports -quiet {led[1]}]

# RGB LED (active low)
set_property -quiet -dict { PACKAGE_PIN B17 IOSTANDARD LVCMOS33 } [get_ports -quiet led0_b]
set_property -quiet -dict { PACKAGE_PIN B16 IOSTANDARD LVCMOS33 } [get_ports -quiet led0_g]
set_property -quiet -dict { PACKAGE_PIN C17 IOSTANDARD LVCMOS33 } [get_ports -quiet led0_r]

# Buttons (active high)
set_property -quiet -dict { PACKAGE_PIN A18 IOSTANDARD LVCMOS33 } [get_ports -quiet {btn[0]}]
set_property -quiet -dict { PACKAGE_PIN B18 IOSTANDARD LVCMOS33 } [get_ports -quiet {btn[1]}]

# USB-UART (FT2232 channel B); names are from the host's view
set_property -quiet -dict { PACKAGE_PIN J18 IOSTANDARD LVCMOS33 } [get_ports -quiet uart_rxd_out]
set_property -quiet -dict { PACKAGE_PIN J17 IOSTANDARD LVCMOS33 } [get_ports -quiet uart_txd_in]

# SRAM: ISSI IS61WV5128BLL-10BLI, 512K x 8. Its timing depends on the design's clock, so it is not constrained here
set_property -quiet -dict { PACKAGE_PIN M18 IOSTANDARD LVCMOS33 } [get_ports -quiet {sram_a[0]}]
set_property -quiet -dict { PACKAGE_PIN M19 IOSTANDARD LVCMOS33 } [get_ports -quiet {sram_a[1]}]
set_property -quiet -dict { PACKAGE_PIN K17 IOSTANDARD LVCMOS33 } [get_ports -quiet {sram_a[2]}]
set_property -quiet -dict { PACKAGE_PIN N17 IOSTANDARD LVCMOS33 } [get_ports -quiet {sram_a[3]}]
set_property -quiet -dict { PACKAGE_PIN P17 IOSTANDARD LVCMOS33 } [get_ports -quiet {sram_a[4]}]
set_property -quiet -dict { PACKAGE_PIN P18 IOSTANDARD LVCMOS33 } [get_ports -quiet {sram_a[5]}]
set_property -quiet -dict { PACKAGE_PIN R18 IOSTANDARD LVCMOS33 } [get_ports -quiet {sram_a[6]}]
set_property -quiet -dict { PACKAGE_PIN W19 IOSTANDARD LVCMOS33 } [get_ports -quiet {sram_a[7]}]
set_property -quiet -dict { PACKAGE_PIN U19 IOSTANDARD LVCMOS33 } [get_ports -quiet {sram_a[8]}]
set_property -quiet -dict { PACKAGE_PIN V19 IOSTANDARD LVCMOS33 } [get_ports -quiet {sram_a[9]}]
set_property -quiet -dict { PACKAGE_PIN W18 IOSTANDARD LVCMOS33 } [get_ports -quiet {sram_a[10]}]
set_property -quiet -dict { PACKAGE_PIN T17 IOSTANDARD LVCMOS33 } [get_ports -quiet {sram_a[11]}]
set_property -quiet -dict { PACKAGE_PIN T18 IOSTANDARD LVCMOS33 } [get_ports -quiet {sram_a[12]}]
set_property -quiet -dict { PACKAGE_PIN U17 IOSTANDARD LVCMOS33 } [get_ports -quiet {sram_a[13]}]
set_property -quiet -dict { PACKAGE_PIN U18 IOSTANDARD LVCMOS33 } [get_ports -quiet {sram_a[14]}]
set_property -quiet -dict { PACKAGE_PIN V16 IOSTANDARD LVCMOS33 } [get_ports -quiet {sram_a[15]}]
set_property -quiet -dict { PACKAGE_PIN W16 IOSTANDARD LVCMOS33 } [get_ports -quiet {sram_a[16]}]
set_property -quiet -dict { PACKAGE_PIN W17 IOSTANDARD LVCMOS33 } [get_ports -quiet {sram_a[17]}]
set_property -quiet -dict { PACKAGE_PIN V15 IOSTANDARD LVCMOS33 } [get_ports -quiet {sram_a[18]}]
set_property -quiet -dict { PACKAGE_PIN W15 IOSTANDARD LVCMOS33 } [get_ports -quiet {sram_dq[0]}]
set_property -quiet -dict { PACKAGE_PIN W13 IOSTANDARD LVCMOS33 } [get_ports -quiet {sram_dq[1]}]
set_property -quiet -dict { PACKAGE_PIN W14 IOSTANDARD LVCMOS33 } [get_ports -quiet {sram_dq[2]}]
set_property -quiet -dict { PACKAGE_PIN U15 IOSTANDARD LVCMOS33 } [get_ports -quiet {sram_dq[3]}]
set_property -quiet -dict { PACKAGE_PIN U16 IOSTANDARD LVCMOS33 } [get_ports -quiet {sram_dq[4]}]
set_property -quiet -dict { PACKAGE_PIN V13 IOSTANDARD LVCMOS33 } [get_ports -quiet {sram_dq[5]}]
set_property -quiet -dict { PACKAGE_PIN V14 IOSTANDARD LVCMOS33 } [get_ports -quiet {sram_dq[6]}]
set_property -quiet -dict { PACKAGE_PIN U14 IOSTANDARD LVCMOS33 } [get_ports -quiet {sram_dq[7]}]
set_property -quiet -dict { PACKAGE_PIN P19 IOSTANDARD LVCMOS33 } [get_ports -quiet sram_oe_n]
set_property -quiet -dict { PACKAGE_PIN R19 IOSTANDARD LVCMOS33 } [get_ports -quiet sram_we_n]
set_property -quiet -dict { PACKAGE_PIN N19 IOSTANDARD LVCMOS33 } [get_ports -quiet sram_ce_n]

# QSPI flash, 4 MB, which also holds the FPGA's power-up design. The clock is on a normal pin too: no STARTUPE2 needed
set_property -quiet -dict { PACKAGE_PIN K19 IOSTANDARD LVCMOS33 } [get_ports -quiet qspi_cs]
set_property -quiet -dict { PACKAGE_PIN D18 IOSTANDARD LVCMOS33 } [get_ports -quiet {qspi_dq[0]}]
set_property -quiet -dict { PACKAGE_PIN D19 IOSTANDARD LVCMOS33 } [get_ports -quiet {qspi_dq[1]}]
set_property -quiet -dict { PACKAGE_PIN G18 IOSTANDARD LVCMOS33 } [get_ports -quiet {qspi_dq[2]}]
set_property -quiet -dict { PACKAGE_PIN F18 IOSTANDARD LVCMOS33 } [get_ports -quiet {qspi_dq[3]}]
set_property -quiet -dict { PACKAGE_PIN E19 IOSTANDARD LVCMOS33 } [get_ports -quiet qspi_sck]

# Analog inputs, DIP pins 15 and 16: XADC channels VAUX4 and VAUX12, behind a divider (2.32k over 1k: 3.32 V reads as 1 V)
set_property -quiet -dict { PACKAGE_PIN G3  IOSTANDARD LVCMOS33 } [get_ports -quiet {xa_p[0]}]
set_property -quiet -dict { PACKAGE_PIN G2  IOSTANDARD LVCMOS33 } [get_ports -quiet {xa_n[0]}]
set_property -quiet -dict { PACKAGE_PIN H2  IOSTANDARD LVCMOS33 } [get_ports -quiet {xa_p[1]}]
set_property -quiet -dict { PACKAGE_PIN J2  IOSTANDARD LVCMOS33 } [get_ports -quiet {xa_n[1]}]

# Bank 0 runs at 3.3 V
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]

# Loading from the flash at power-up: 0.5 s, not 6. The clock may be up to 50% fast, so give the data a whole cycle
set_property BITSTREAM.CONFIG.CONFIGRATE 33 [current_design]
set_property BITSTREAM.CONFIG.SPI_FALL_EDGE YES [current_design]
