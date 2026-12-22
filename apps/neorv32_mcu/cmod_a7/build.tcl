# Vivado project for the CMOD A7, from sources to bitstream, in batch: `just cmod_a7 build neorv32_mcu` runs this in
# build/cmod_a7/neorv32_mcu/. To look inside afterwards: vivado neorv32_mcu.xpr

set name    neorv32_mcu
set version 0.1.0  ;# major.minor.patch, read back from the system ID registers
set part    xc7a15tcpg236-1

set src     [file dirname [file normalize [info script]]]
set repo    [file normalize $src/../../..]
set neorv32 $repo/third_party/neorv32

create_project -force $name . -part $part

# The processor: upstream's own file list, in the VHDL library its sources refer to
set fh [open $neorv32/rtl/file_list_core.f]
set core [string map [list {$NEORV32_HOME} $neorv32] [split [string trim [read $fh]] \n]]
close $fh

# Its bootloader, told where the flash is: SPI chip select 2, and programs above the FPGA's own 2.1 MB. The stock one
# stores them at 4 MB, which on this 4 MB flash is address 0: it would erase the FPGA's design
file delete -force bootloader
file copy $neorv32/sw/bootloader bootloader
if {![info exists env(RISCV_PREFIX)]} { set env(RISCV_PREFIX) riscv64-unknown-elf- }
exec -ignorestderr env -u LD_LIBRARY_PATH \
    "USER_FLAGS=-DSPI_FLASH_CS=2 -DSPI_FLASH_BASE_ADDR=0x00220000 -DSPI_FLASH_CLK_PRSC=CLK_PRSC_4" \
    make -s -C bootloader NEORV32_HOME=$neorv32 bl_image
set stock $neorv32/rtl/core/neorv32_bootrom_image.vhd
lset core [lsearch -exact $core $stock] [file normalize bootloader/neorv32_bootrom_image.vhd]

add_files -norecurse $core
set_property library neorv32 [get_files $core]

source $repo/scripts/vivado/build_info.tcl
write_build_info $repo $version build_info.svh
set_property include_dirs [pwd] [current_fileset]

add_files -norecurse [list $src/top.vhd $src/bscane2_dtm.vhd $src/xbus_sysid.sv $repo/hdl/io/async_sram/async_sram.sv \
    $repo/hdl/axi/axi_if/axil_if.sv $repo/hdl/axi/axil_sysid/axil_sysid.sv]
set_property file_type {VHDL 2008} [get_files *.vhd]
set_property top top [current_fileset]

# on-board I/O from the board's shared file, header pins from ours
add_files -fileset constrs_1 -norecurse [list $repo/boards/cmod_a7/cmod_a7.xdc $src/pins.xdc $src/sram.xdc $src/cpu.xdc]

# for speed: 120 MHz is close to the limit. Comparison in the app's README
set_property strategy Performance_ExplorePostRoutePhysOpt [get_runs impl_1]
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1

set run [get_runs impl_1]
if {[get_property PROGRESS $run] ne "100%"} { error "impl_1 failed: see $name.runs/{synth_1,impl_1}/runme.log" }
foreach stat {WNS WHS TPWS} { lappend slack $stat [get_property STATS.$stat $run] }
puts "timing: $slack"
if {[lindex $slack 1] < 0 || [lindex $slack 3] < 0 || [lindex $slack 5] < 0} { error "timing not met" }

file copy -force $name.runs/impl_1/top.bit top.bit
