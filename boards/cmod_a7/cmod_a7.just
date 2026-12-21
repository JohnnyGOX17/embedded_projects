# Digilent CMOD A7-15T (xc7a15tcpg236-1): boards/cmod_a7/<design> or apps/<app>/cmod_a7 → bitstream → JTAG.
# Loaded by the root justfile as `mod cmod_a7`; see boards/cmod_a7/README.md.

root := justfile_directory()
vivado := root / "scripts/with-vivado.sh vivado -mode batch -nojournal -notrace"

# Vivado project build/cmod_a7/<design>/<design>.xpr → top.bit; fails if timing is not met
build design="base":
    #!/usr/bin/env bash
    set -euo pipefail
    src={{ root }}/boards/cmod_a7/{{ design }} out={{ root }}/build/cmod_a7/{{ design }}
    [[ -d $src ]] || src={{ root }}/apps/{{ design }}/cmod_a7  # a board design wins over an app of the same name
    [[ -f $src/files.f ]] || { echo "no design at boards/cmod_a7/{{ design }} or apps/{{ design }}/cmod_a7" >&2; exit 1; }
    mkdir -p $out && cd $out
    {{ vivado }} -log vivado.log -source {{ source_directory() }}/build.tcl -tclargs $src {{ root }}

# Program the FPGA over JTAG with build/cmod_a7/<design>/top.bit (lost on power cycle)
program design="base":
    {{ vivado }} -nolog -source {{ source_directory() }}/program.tcl -tclargs {{ root }}/build/cmod_a7/{{ design }}/top.bit
