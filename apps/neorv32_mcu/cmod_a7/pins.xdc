# DIP header pins, from Digilent's Cmod-A7-Master.xdc: the trailing number is the module's DIP pin. Pins 15 and 16 are
# analog inputs, 24 is VU and 25 is GND. Pins 32-48 are free.

set_property -dict { PACKAGE_PIN M3  IOSTANDARD LVCMOS33 } [get_ports {gpio[1]}]     ;# 1
set_property -dict { PACKAGE_PIN L3  IOSTANDARD LVCMOS33 } [get_ports {gpio[2]}]     ;# 2
set_property -dict { PACKAGE_PIN A16 IOSTANDARD LVCMOS33 } [get_ports {gpio[3]}]     ;# 3
set_property -dict { PACKAGE_PIN K3  IOSTANDARD LVCMOS33 } [get_ports {gpio[4]}]     ;# 4
set_property -dict { PACKAGE_PIN C15 IOSTANDARD LVCMOS33 } [get_ports {gpio[5]}]     ;# 5
set_property -dict { PACKAGE_PIN H1  IOSTANDARD LVCMOS33 } [get_ports {gpio[6]}]     ;# 6
set_property -dict { PACKAGE_PIN A15 IOSTANDARD LVCMOS33 } [get_ports {gpio[7]}]     ;# 7
set_property -dict { PACKAGE_PIN B15 IOSTANDARD LVCMOS33 } [get_ports {gpio[8]}]     ;# 8
set_property -dict { PACKAGE_PIN A14 IOSTANDARD LVCMOS33 } [get_ports {gpio[9]}]     ;# 9
set_property -dict { PACKAGE_PIN J3  IOSTANDARD LVCMOS33 } [get_ports {gpio[10]}]    ;# 10
set_property -dict { PACKAGE_PIN J1  IOSTANDARD LVCMOS33 } [get_ports {gpio[11]}]    ;# 11
set_property -dict { PACKAGE_PIN K2  IOSTANDARD LVCMOS33 } [get_ports {gpio[12]}]    ;# 12
set_property -dict { PACKAGE_PIN L1  IOSTANDARD LVCMOS33 } [get_ports {gpio[13]}]    ;# 13
set_property -dict { PACKAGE_PIN L2  IOSTANDARD LVCMOS33 } [get_ports {gpio[14]}]    ;# 14
set_property -dict { PACKAGE_PIN M1  IOSTANDARD LVCMOS33 } [get_ports {uart1_txd}]   ;# 17
set_property -dict { PACKAGE_PIN N3  IOSTANDARD LVCMOS33 } [get_ports {uart1_rxd}]   ;# 18
set_property -dict { PACKAGE_PIN P3  IOSTANDARD LVCMOS33 } [get_ports {twi_sda}]     ;# 19
set_property -dict { PACKAGE_PIN M2  IOSTANDARD LVCMOS33 } [get_ports {twi_scl}]     ;# 20
set_property -dict { PACKAGE_PIN N1  IOSTANDARD LVCMOS33 } [get_ports {spi_sck}]     ;# 21
set_property -dict { PACKAGE_PIN N2  IOSTANDARD LVCMOS33 } [get_ports {spi_mosi}]    ;# 22
set_property -dict { PACKAGE_PIN P1  IOSTANDARD LVCMOS33 } [get_ports {spi_miso}]    ;# 23
set_property -dict { PACKAGE_PIN R3  IOSTANDARD LVCMOS33 } [get_ports {spi_csn[0]}]  ;# 26
set_property -dict { PACKAGE_PIN T3  IOSTANDARD LVCMOS33 } [get_ports {spi_csn[1]}]  ;# 27
set_property -dict { PACKAGE_PIN R2  IOSTANDARD LVCMOS33 } [get_ports {pwm[3]}]      ;# 28
set_property -dict { PACKAGE_PIN T1  IOSTANDARD LVCMOS33 } [get_ports {pwm[4]}]      ;# 29
set_property -dict { PACKAGE_PIN T2  IOSTANDARD LVCMOS33 } [get_ports {pwm[5]}]      ;# 30
set_property -dict { PACKAGE_PIN U1  IOSTANDARD LVCMOS33 } [get_ports {pwm[6]}]      ;# 31

# Idle levels for unconnected pins. Too weak (about 50 kOhm) for a real I2C bus: that still needs external pull-ups
set_property PULLTYPE PULLUP [get_ports {uart1_rxd twi_sda twi_scl}]
