# The PS7 IP defines its own clocks: clk_fpga_0 (100 MHz buses) and clk_fpga_1 (200 MHz IDELAY reference).

create_clock -name rx_clk    -period 16.27 [get_ports rx_clk_in]                ;# AD9361 data clock, 61.44 MHz at most
create_clock -name spi0_clk  -period 40    [get_pins -hier */EMIOSPI0SCLKO]

# These clocks are unrelated. Every crossing between them goes through a synchronizer, a Gray-coded pointer or data held
# stable by a handshake. All of those are safe when the path is shorter than a 100 MHz bus cycle (only a reset reaches the
# 200 MHz clock), so one bound per clock pair replaces the per-register exceptions that ADI's IP packaging generates.
set_max_delay -datapath_only -from [get_clocks clk_fpga_0] -to [get_clocks rx_clk]     10.0
set_max_delay -datapath_only -from [get_clocks rx_clk]     -to [get_clocks clk_fpga_0] 10.0
set_max_delay -datapath_only -from [get_clocks clk_fpga_1] -to [get_clocks rx_clk]     10.0
set_max_delay -datapath_only -from [get_clocks rx_clk]     -to [get_clocks clk_fpga_1] 10.0
set_max_delay -datapath_only -from [get_clocks clk_fpga_0] -to [get_clocks clk_fpga_1] 10.0
set_max_delay -datapath_only -from [get_clocks clk_fpga_1] -to [get_clocks clk_fpga_0] 10.0
