# Vivado project for the CMOD A7, from sources to bitstream, in batch: `just cmod_a7 build neorv32_mcu` runs this in
# build/cmod_a7/neorv32_mcu/. To look inside afterwards: vivado neorv32_mcu.xpr

set name neorv32_mcu
set part xc7a15tcpg236-1

set src     [file dirname [file normalize [info script]]]
set repo    [file normalize $src/../../..]
set neorv32 $repo/third_party/neorv32

create_project -force $name . -part $part

# The processor: upstream's own file list, in the VHDL library its sources refer to
set fh [open $neorv32/rtl/file_list_core.f]
set core [string map [list {$NEORV32_HOME} $neorv32] [split [string trim [read $fh]] \n]]
close $fh
add_files -norecurse $core
set_property library neorv32 [get_files $core]

add_files -norecurse $src/top.vhd
set_property file_type {VHDL 2008} [get_files *.vhd]
set_property top top [current_fileset]

# on-board I/O from the board's shared file, header pins from ours
add_files -fileset constrs_1 -norecurse [list $repo/boards/cmod_a7/cmod_a7.xdc $src/pins.xdc]

launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1

set run [get_runs impl_1]
if {[get_property PROGRESS $run] ne "100%"} { error "impl_1 failed: see $name.runs/{synth_1,impl_1}/runme.log" }
foreach stat {WNS WHS TPWS} { lappend slack $stat [get_property STATS.$stat $run] }
puts "timing: $slack"
if {[lindex $slack 1] < 0 || [lindex $slack 3] < 0 || [lindex $slack 5] < 0} { error "timing not met" }

file copy -force $name.runs/impl_1/top.bit top.bit
