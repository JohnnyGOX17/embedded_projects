# Vivado project for the PLUTO, from sources to bitstream, in batch: `just pluto build pluto_modem` runs this in
# build/pluto/pluto_modem/. To look inside afterwards: vivado project/pluto_modem.xpr

set name           pluto_modem
set version        0.2.0  ;# major.minor.patch, read back from the system ID registers
set part           xc7z010clg225-1
set synth_strategy "Vivado Synthesis Defaults"
set impl_strategy  "Vivado Implementation Defaults"
set jobs           8

set src  [file dirname [file normalize [info script]]]
set repo [file normalize $src/../../..]

create_project -force $name project -part $part
config_ip_cache -use_cache_location [file normalize ip_cache]  ;# rebuilds skip IP that hasn't changed

# Sources
source $repo/scripts/vivado/build_info.tcl
write_build_info $repo $version build_info.svh

set files {}
set include_dirs [list [pwd]]
set fh [open $src/files.f]
foreach line [split [read $fh] \n] {
    if {$line eq "" || [string match #* $line]} continue
    lappend files $repo/$line
    if {[string match *h [file extension $line]]} { lappend include_dirs [file dirname $repo/$line] }
}
close $fh
add_files -norecurse $files
set_property include_dirs [lsort -unique $include_dirs] [current_fileset]
set_property top top [current_fileset]

source $src/ip.tcl

add_files -fileset constrs_1 -norecurse [list $src/pins.xdc $src/async_reg.xdc $src/timing.xdc]

# Build
proc run {name} {
    launch_runs $name -jobs $::jobs {*}[expr {$name eq "impl_1" ? {-to_step write_bitstream} : {}}]
    wait_on_run $name
    if {[get_property PROGRESS [get_runs $name]] ne "100%"} { error "$name failed: [get_property DIRECTORY [get_runs $name]]/runme.log" }
}
# pl_spi's data inputs reach pins through logic, or not at all, so its IOB hint can't apply
set_msg_config -id {Place 30-73} -string pl_spi -new_severity WARNING
set_property strategy $synth_strategy [get_runs synth_1]
set_property strategy $impl_strategy [get_runs impl_1]
run synth_1
run impl_1

# setup, hold and pulse width
foreach stat {WNS WHS TPWS} { lappend slack $stat [get_property STATS.$stat [get_runs impl_1]] }
puts "timing: $slack"
if {[lindex $slack 1] < 0 || [lindex $slack 3] < 0 || [lindex $slack 5] < 0} { error "timing not met" }

file copy -force project/$name.runs/impl_1/top.bit system_top.bit  ;# the name the load and firmware recipes expect
