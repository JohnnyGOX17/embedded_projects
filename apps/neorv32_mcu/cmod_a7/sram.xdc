# SRAM timing. async_sram gives a read 16.7 ns, from the address register to the register that samples the data. The chip
# takes up to 10 ns (tAA), which leaves 4.4 ns to get out of the FPGA, 1.8 to get in, and 0.5 for the board
set_max_delay -datapath_only 4.4 -from [get_cells {sram/sram_a_reg[*] sram/sram_dq_o_reg[*] sram/sram_oe_n_reg sram/sram_we_n_reg}] -to [get_ports {sram_a[*] sram_dq[*] sram_oe_n sram_we_n}]
set_max_delay -datapath_only 1.8 -from [get_ports {sram_dq[*]}] -to [get_cells {sram/dq_reg[*]}]
# the data drivers turn on 16.7 ns before the write pulse ends, and the chip wants the data 6 ns before that (tSD)
set_max_delay -datapath_only 10.0 -from [get_cells sram/sram_dq_oe_reg] -to [get_ports {sram_dq[*]}]
