# Vivado project for one CMOD A7 design, run by `just cmod_a7 build <design>` from
# build/cmod_a7/<design>/:  vivado -mode batch -source build.tcl -tclargs <design dir> <repo>
# Recreates <design>.xpr from <design dir>/files.f + cmod_a7.xdc, then builds top.bit.

lassign $argv src repo
set name [file tail [pwd]]
create_project -force $name . -part xc7a15tcpg236-1

foreach line [split [read [open $src/files.f]] \n] {
    set f [string trim [regsub {(#|//).*} $line {}]]
    if {$f ne ""} { add_files $repo/$f }
}
add_files -fileset constrs_1 [file dirname [info script]]/cmod_a7.xdc
set_property top top [current_fileset]

launch_runs impl_1 -to_step write_bitstream
wait_on_run impl_1

set run [get_runs impl_1]
if {[get_property PROGRESS $run] ne "100%"} { error "impl_1 failed: see $name.runs/impl_1/runme.log" }
set wns [get_property STATS.WNS $run]
set whs [get_property STATS.WHS $run]
if {$wns < 0 || $whs < 0} { error "timing not met: WNS $wns ns, WHS $whs ns" }
file copy -force $name.runs/impl_1/top.bit top.bit
puts "top.bit: WNS $wns ns, WHS $whs ns"
