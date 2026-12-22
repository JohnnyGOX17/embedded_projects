# Write a bitstream to the CMOD A7's flash over JTAG: vivado -mode batch -source flash.tcl -tclargs <bit> <flash part>
# The flash is not in the JTAG chain, so Vivado first loads a helper design into the FPGA that passes data on to it
lassign $argv bit part
set bin [file rootname $bit].bin
write_cfgmem -force -format bin -size 4 -interface spix1 -loadbit "up 0 $bit" $bin
if {[file size $bin] > 0x220000} { error "$bin reaches into the user's part of the flash, from 0x220000 on" }

open_hw_manager
connect_hw_server
open_hw_target
set dev [lindex [get_hw_devices xc7a15t*] 0]
set mem [create_hw_cfgmem -hw_device $dev [lindex [get_cfgmem_parts $part] 0]]
set_property PROGRAM.FILES $bin $mem
set_property PROGRAM.ADDRESS_RANGE use_file $mem  ;# erase only the sectors that the file needs
set_property PROGRAM.UNUSED_PIN_TERMINATION pull-none $mem
foreach {step on} {BLANK_CHECK 0 ERASE 1 CFG_PROGRAM 1 VERIFY 1 CHECKSUM 0} { set_property PROGRAM.$step $on $mem }

create_hw_bitstream -hw_device $dev [get_property PROGRAM.HW_CFGMEM_BITFILE $dev]
program_hw_devices $dev
program_hw_cfgmem -hw_cfgmem $mem
boot_hw_device $dev  ;# load the design from the flash, as at power-up
