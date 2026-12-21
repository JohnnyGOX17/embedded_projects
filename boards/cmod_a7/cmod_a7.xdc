# Digilent CMOD A7 (rev B) on-board I/O, from Digilent's Cmod-A7-Master.xdc. Shared by every
# design on this board: a design declares only the ports it uses (-quiet skips the rest;
# a used port missing here still fails bitgen as unconstrained). Header and SRAM pins: copy from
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

# Bank 0 runs at 3.3 V
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]
