set dotenv-load  # .env holds machine-local settings, e.g. VIVADO_SETTINGS

# Boards: one just module each, e.g. `just pluto` lists the ADALM PLUTO's recipes
mod pluto 'boards/pluto/pluto.just'
mod cmod_a7 'boards/cmod_a7/cmod_a7.just'

# Apps with recipes of their own
mod neorv32_mcu 'apps/neorv32_mcu/neorv32_mcu.just'

# Check system tools are installed (see README Prerequisites)
doctor:
    #!/usr/bin/env bash
    rc=0
    for t in just uv rustup cargo verilator verible-verilog-lint; do
        command -v $t >/dev/null || { echo "MISSING: $t"; rc=1; }
    done
    command -v vivado >/dev/null || [[ -f "${VIVADO_SETTINGS:-}" ]] || echo "optional: no vivado on PATH and no VIVADO_SETTINGS in .env (only needed for just synth and board builds)"
    command -v kas-container >/dev/null && command -v podman >/dev/null || echo "optional: kas-container (uv tool install kas) and podman are only needed for just pluto fw"
    command -v dfu-util >/dev/null || echo "optional: dfu-util is only needed for just pluto ram/flash-boot (see boards/pluto/README.md Setup)"
    exit $rc

# Install project dependencies (Python env, Rust components)
setup: doctor
    uv sync
    rustup component add clippy rustfmt

# Format SystemVerilog in place (4-space indent); `just fmt --verify` to only check
fmt *args:
    find hdl -name '*.sv' -o -name '*.svh' | xargs -r verible-verilog-format --indentation_spaces=4 --wrap_spaces=4 --inplace {{ if args == "--verify" { "--verify" } else { "" } }}

# Lint SystemVerilog; rules come from .rules.verible_lint if present
lint:
    find hdl -name '*.sv' -o -name '*.svh' | xargs -r verible-verilog-lint --rules_config_search

# Run Python model tests
test-py *args:
    uv run pytest python/tests {{ args }}

# Run HDL testbenches: all, one family (`just test-hdl dsp`) or one block (`just test-hdl nco`); PLOT=1 opens capture plots
test-hdl *args:
    #!/usr/bin/env bash
    set -eu -- {{ args }}
    dir=hdl
    if [[ $# -gt 0 && $1 != -* ]]; then  # a block (nco) or a family (dsp), at any depth under hdl/
        dir=$(find hdl -type d -name "$1" -print -quit)
        [[ -n $dir ]] || { echo "no block or family named $1 under hdl/" >&2; exit 1; }
        shift
    fi
    uv run pytest "$dir" "$@"

# Replay a block's saved captures without re-simulating
plot block:
    uv run python -m dsplib.plot build/{{ block }}

# Vivado synth + place & route of one block vs its synth.toml (hdl/.../<block>/) (local; Vivado from .env VIVADO_SETTINGS)
synth block *args:
    scripts/with-vivado.sh uv run python -m dsplib.synth {{ block }} {{ args }}

# Run any command with Vivado's environment loaded, e.g. `just vivado vivado build/nco/synth/dither0/post_route.dcp`
[no-cd]
vivado +cmd:
    {{ justfile_directory() }}/scripts/with-vivado.sh {{ cmd }}

# Check each block's README synthesis results match its current sources (no Vivado needed)
synth-check:
    uv run python -m dsplib.synth --check
