# Program the CMOD A7's FPGA over JTAG (the micro-USB): vivado -mode batch -source program.tcl -tclargs <bit>
open_hw_manager
connect_hw_server
open_hw_target
set dev [lindex [get_hw_devices xc7a15t*] 0]
set_property PROGRAM.FILE [lindex $argv 0] $dev
program_hw_devices $dev
