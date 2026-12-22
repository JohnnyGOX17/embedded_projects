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
    [[ -f $src/build.tcl || -f $src/files.f ]] || { echo "no design at boards/cmod_a7/{{ design }} or apps/{{ design }}/cmod_a7" >&2; exit 1; }
    mkdir -p $out && cd $out
    rm -f top.bit  # a failed build must not leave the old one to be programmed
    script=$src/build.tcl  # a design's own project script, or the shared one
    [[ -f $script ]] || script={{ source_directory() }}/build.tcl
    {{ vivado }} -log vivado.log -source $script -tclargs $src {{ root }}

# Program the FPGA over JTAG with build/cmod_a7/<design>/top.bit (lost on power cycle)
program design="base":
    {{ vivado }} -nolog -source {{ source_directory() }}/program.tcl -tclargs {{ root }}/build/cmod_a7/{{ design }}/top.bit

# Boards with a Micron flash need part=n25q32-3.3v-spi-x1_x2_x4
# Write build/cmod_a7/<design>/top.bit to the flash, for every power-up, and start it. Replaces the design there
flash design="base" part="mx25l3273f-spi-x1_x2_x4":
    {{ vivado }} -nolog -source {{ source_directory() }}/flash.tcl -tclargs {{ root }}/build/cmod_a7/{{ design }}/top.bit {{ part }}

# Update the resource table in apps/<design>/README.md from its last build
util design:
    @cd {{ root }} && uv run python boards/util.py cmod_a7 {{ design }}
