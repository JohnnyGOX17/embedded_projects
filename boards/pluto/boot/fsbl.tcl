# xsct: build the FSBL from our sources (boards/pluto/boot/fsbl) against a BSP generated from a design's XSA.
# usage: xsct fsbl.tcl <system_top.xsa> <workspace> <fsbl source dir>
# The first run creates the app + BSP from Xilinx's Zynq FSBL template; later runs only copy our sources over the
# template's and rebuild. shortcut: the BSP and ps7_init come from the XSA of that first run; delete the workspace to
# regenerate them after changing the PS configuration.
lassign $argv xsa ws src
setws $ws
if {![file exists $ws/fsbl]} {
    app create -name fsbl -hw $xsa -proc ps7_cortexa9_0 -os standalone -lang C -template {Zynq FSBL}
    app config -name fsbl -set build-config release
    # print the FSBL banner and boot progress on the console UART
    app config -name fsbl -add define-compiler-symbols FSBL_DEBUG_INFO
}
foreach f [glob $src/*] { file copy -force $f $ws/fsbl/src/ }
app build -name fsbl
