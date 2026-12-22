# embedded_projects

A monorepo sandbox for FPGA and embedded systems work, taking an idea from experiment to prototype to released capability in one tree. It holds three kinds of things:

- **Blocks** (`hdl/`, `python/`, `rust/`): reusable FPGA and SW building blocks, each with a bit-exact model, a simulation testbench and a synthesis check. DSP (NCO, FIR, FFT, ...) for real-time waveforms and SDR systems is the first family; general HDL (UART, SPI, FIFOs, AXI infrastructure, ...) and embedded SW sit beside it under the same conventions.
- **Boards** (`boards/<board>/`): everything tied to one dev kit, such as the [ADALM PLUTO](boards/pluto/README.md) SDR (Zynq-7010 + AD9363) or a [Digilent CMOD A7](boards/cmod_a7/README.md) (Artix-7): base FPGA designs, boot chain and OS, and the recipes that build, program and smoke-test the hardware.
- **Apps** (`apps/<app>/`): end-to-end systems built from blocks on a board, e.g. a full modem on the PLUTO with its own FPGA design, embedded SW and firmware image. See [apps/README.md](apps/README.md).

Being one repo, an app uses blocks and board support by path at whatever revision is checked out, with no submodules or packages to keep in step (the only submodules are third-party code: ADI's PLUTO firmware and the NEORV32 processor). Every block, board and app is driven through the same `just` recipes, so people and AI tools can create, modify and deploy them quickly.

## Repo Layout

- Python is used to create floating-point, and sometimes fixed-point, algorithms that model the intended behavior, as well as operate as reusable methods, and bit-exact comparisons, in [cocotb](https://www.cocotb.org/) HDL testbenches- `cocotb` testbenches allow us to drive DUTs with complex stimulus while operating with fast, open-source simulators like [Verilator](https://www.veripool.org/verilator/). The Python library (`dsplib`, named for its first family) also holds the shared sim and synth runners, numerical analysis and plotting used by every block.
- Rust is used for host-side and embedded SW: DSP kernels, mainly optimized for resource constrained edge compute like SDRs attached to a Raspberry Pi, or the small ARM cores in an FPGA SoC, plus drivers and apps for the boards. In cases where SIMD exploitation is necessary, it is better to have the code statically compiled, optimized and then profiled for a specific CPU architecture, rather than trying to be overly generic or support dynamic runtime dispatch.
- SystemVerilog is used for FPGA HDL and each module has similar checks for: functional and numeric correctness (e.g. aforementioned Python `cocotb` testbenches) and synthesis mapping (e.g. common scripting to Xilinx Vivado to check a block maps to the intended primitives like DSP48s and BRAMs, estimates resource utilization and even timing closure estimate for a given part).
- Top-level [justfile](./justfile) for local, and CI/CD, processes of running all HDL testbenches, and SW tests, as well as any builds. Each board adds its recipes as a `just` module (`just pluto ...`).
- Where things go: anything that can be simulated on its own is a block in `hdl/` (with its model in `dsplib`, and `rust/` for SW), even if only one app uses it so far, so it gets the shared test and synth flow. Anything that knows about a specific chip or board (the AD9361, the Zynq PS, a board's pins and clocks) belongs in `boards/<board>/`. An app holds only what composes those into a system: its top-level design for each board, its SW, OS additions and system tests.
- Blocks are split by language at the top level, since each toolchain wants its own root. Within each language, a block (ideally) uses the same name everywhere (`fir`, `nco`, `uart`, ...) so it is easy to find across Python, HDL and Rust.

```
embedded_projects/
├── justfile                 # test-py, test-hdl, test-rust, synth, ci; `mod` per board (`just pluto ...`)
├── pyproject.toml           # uv project; python/ is the one package
├── Cargo.toml               # workspace root: members = ["rust/*"]
├── rust-toolchain.toml
├── .github/workflows/
├── python/
│   ├── src/dsplib/          # models (fir.py, nco.py), fixed-point utils, sim/synth runners, plotting
│   └── tests/               # pure-Python model tests (no HDL)
├── hdl/
│   ├── common/              # shared packages, primitives, utility modules
│   └── <family>/            # a family of blocks: dsp/ (nco, fir), io/ (uart, spi), axi/ (buses)
│       └── <block>/         # any reusable block; names are unique across families
│           ├── <block>.sv
│           ├── files.f          # filelist, shared by Verilator, cocotb and Vivado
│           ├── test_<block>.py  # cocotb test, imports dsplib
│           ├── synth.toml       # Vivado target clock, parameter sets, expected primitive counts
│           └── README.md        # algorithm (math), dataflow (mermaid), interface, synth results
├── rust/                    # one crate per SW kernel or driver (rust/fir/, rust/nco/, ...)
├── scripts/vivado/          # synth.tcl: out-of-context synth + place & route; build_info.tcl: version header
├── boards/<board>/          # one dev kit each: <board>.just recipes, base FPGA designs, constraints, boot, OS
│   ├── pluto/               # ADALM PLUTO: `just pluto ...`; base/ (ADI reference design), os/ (Yocto), boot/
│   └── cmod_a7/             # Digilent CMOD A7-15T: `just cmod_a7 ...`; base/ (NCO LED demo), pin constraints
├── apps/<app>/              # end-to-end systems: <board>/ FPGA design, sw/, OS additions, system tests
├── third_party/             # submodules
│   ├── plutosdr-fw/         # ADI PLUTO firmware @ v0.40 (pins ADI hdl, linux, u-boot, buildroot)
│   └── neorv32/             # NEORV32 RISC-V processor @ v1.13.9, with its SW library
├── docs/
└── build/                   # gitignored: sim, synth, board and app build outputs
```

In this way:
- `uv sync`, `cargo build` and `just` all work from the repo root with no extra config. The Cargo workspace and `rust-toolchain.toml` pin Rust, and `uv` pins Python.
- HDL tests live beside the HDL as the SV, `files.f`, cocotb test and `synth.toml` sit in one directory. The Python model stays in `dsplib` because the testbench, notebooks and `apps/` all reuse it.
- One Vivado entry point as `just synth <block>` reads the block's `synth.toml`, runs the shared Tcl once per parameter set and writes the results into the block's README, so every block has the same calling convention (also what Claude Code uses). Note Vivado is local only, CI runs the Verilator/cocotb, pytest and cargo jobs. `just synth` is a manual step, run when a block's HDL changes; `just synth-check` (no Vivado) catches READMEs whose results are older than the HDL.
- Block discovery by finding `hdl/**/<block>/files.f`, so adding a block (or a family directory) needs no registration; blocks are named without their family (`just test-hdl nco`, `build/nco/`), and `just test-hdl dsp` runs a whole family.
- A new board is a directory `boards/<board>/` with a `<board>.just` and one `mod <board> 'boards/<board>/<board>.just'` line in the root justfile; its recipes are then `just <board> <recipe>`, and `just <board>` lists them.

## Prerequisites

System tools, installed once per machine ([Vivado](https://www.amd.com/en/products/software/adaptive-socs-and-fpgas/vivado.html) is optional and only needed for `just synth`; it is a manual install and not supported on macOS):

| Tool | Used for | macOS | Linux |
| --- | --- | --- | --- |
| [just](https://just.systems) | task runner | `brew install just` | `apt install just` / `cargo install just` |
| [uv](https://docs.astral.sh/uv/) | Python + deps | `brew install uv` | `curl -LsSf https://astral.sh/uv/install.sh \| sh` |
| [rustup](https://rustup.rs) | Rust toolchain | `brew install rustup` or the rustup.rs script | rustup.rs script |
| [Verilator](https://www.veripool.org/verilator/) (5.x) | HDL simulation | `brew install verilator` | build from source if the distro package is older than 5.x |
| [Verible](https://github.com/chipsalliance/verible) | SV lint/format | [release binaries](https://github.com/chipsalliance/verible/releases) | [release binaries](https://github.com/chipsalliance/verible/releases) |

`just doctor` checks that these are on your `PATH`.

> [!IMPORTANT]
> `just synth`, `just vivado` and `just pluto build/fw` find Vivado through a gitignored `.env` in the repo root that points at **your** install's settings script:
> ```
> VIVADO_SETTINGS=/tools/Xilinx/2025.1/Vivado/settings64.sh
> ```
> (or have `vivado` already on your `PATH`). Synthesis targets the ADALM PLUTO's Zynq-7010 (`xc7z010clg225-1`) by default, with Vivado 2025.1, the version ADI's PLUTO firmware v0.40 requires; a block's `synth.toml` can set `part` for another board's FPGA (e.g. the CMOD A7-35T's `xc7a35tcpg236-1`). `just doctor` lists Vivado as optional. `just vivado <cmd>` runs any command with that environment, e.g. `just vivado vivado build/nco/synth/dither0/post_route.dcp`.

**NOTE:** Verilator calls `python3` while building cocotb sims, so always run simulations through `uv run` (or `just`) so the project's Python is first on `PATH`.

## Setup

```
just setup
```

Runs `just doctor`, then `uv sync` (**NOTE:** Python 3.13 venv pinned in `.python-version` because `cocotb` does not yet support Python 3.15+) and installs the `clippy` and `rustfmt` Rust components. It is safe to rerun.

## Develop & Test

```
just test-py                  # Python model tests (python/tests)
just test-hdl                 # every HDL testbench; `just test-hdl <block>` for one block
PLOT=1 just test-hdl <block>  # ...and open time/frequency plots of what the testbench captured
just plot <block>             # replay the last run's plots without re-simulating
```

> [!TIP]
> **Plotting over SSH:** with no display, plots are served at `http://localhost:8988` on the remote machine instead of opening windows. Forward the port from your laptop (`ssh -L 8988:localhost:8988 <host>`, or `LocalForward 8988 localhost:8988` under that host in `~/.ssh/config`) and open the URL there. Press Ctrl-C in the terminal to continue: `just plot <block>` shows every parameter set on one page and needs one Ctrl-C; `PLOT=1 just test-hdl <block>` needs one per set, hides the URL (pytest captures it), and `just` then reports SIGINT even when the tests passed.

Each block follows the pattern:
- `python/src/dsplib/<block>.py` is a bit-exact model; `python/tests/test_<block>_model.py` checks it against ideal math (the `_model` suffix keeps it from clashing with the `cocotb` test module name).
- `hdl/<family>/<block>/test_<block>.py` holds the `@cocotb.test()` coroutines (not named `test_*`, so pytest skips them) and one pytest function that calls `dsplib.sim.run(block, parameters, tag)` per parameter set. Each set builds into `build/<block>/<tag>/`, and the cocotb tests read the parameters back with `sim.dut_params()`.
- Testbenches compare DUT output bit-exactly against the model, check timing (latency, gaps), and check quality metrics where they apply (e.g. SFDR via `dsplib.spectral`) against limits from theory.
- Call `dsplib.plot.save_capture(name, x, **meta)` *before* asserting, so a failing run still leaves something to plot. With `PLOT=1` the plots open after the sim, including on failure, though they never open when `CI` is set.
- `hdl/<family>/<block>/synth.toml` lists the Vivado parameter sets and the primitives each should map to (see [Synthesis](#synthesis)).
- `hdl/<family>/<block>/README.md` documents the block: the algorithm in GitHub math (`` $`...`$ `` inline, ```` ```math ```` blocks), a ```` ```mermaid ```` dataflow diagram, the parameter/port interface, what the tests check, and the intended FPGA mapping, followed by the generated synthesis results. [`hdl/dsp/nco/README.md`](hdl/dsp/nco/README.md) is the reference.

## Synthesis

Vivado checks that a block maps to the intended primitives (DSP48s fully pipelined, ROMs in BRAM with output registers, ...), how much of the target part (default the PLUTO's Zynq-7010, else `part` in `synth.toml`) it uses, and whether it closes timing. This is local only, and needs Vivado set up (see [Prerequisites](#prerequisites)).

```
just synth <block>                  # every config in the block's synth.toml; updates its README.md
just synth <block> --tag <tag>      # one config (README not updated)
just synth <block> --synth-only     # skip place & route: faster, optimistic timing (README not updated)
just synth <block> --part <part>    # another part, e.g. xc7a15tcpg236-1 for the CMOD A7 (README not updated)
just synth-check                    # no Vivado: list blocks whose README results are older than their HDL
```

- For each `[[config]]`, [`scripts/vivado/synth.tcl`](scripts/vivado/synth.tcl) runs a non-project, out-of-context synth + place & route of the block's `files.f` with that config's parameters into `build/<block>/synth/<tag>/`. That directory gets utilization/timing/DRC reports, `vivado.log`, a `result.json` and `post_route.dcp`; open the checkpoint with `vivado build/<block>/synth/<tag>/post_route.dcp` to inspect the netlist or placement.
- [`dsplib.synth`](python/src/dsplib/synth.py) checks each result:
  - every `expect` entry: an uppercase primitive (`DSP48E1 = 2`, `RAMB18E1 = 1`) or a utilization group (`lut`, `lutram`, `ff`, `bram`, `dsp`), given as an exact count or `{ min, max }`
  - timing met at `period_ns`
  - no critical warnings
  - no DSP48 pipelining DRCs (`DPIP-1`, `DPOP-1`, `DPOP-2`)

  By convention, hard primitives get exact counts and LUT/FF get a ceiling about 20% above the baseline, to absorb Vivado version drift.
- When a full run passes, the generated section between the `synth:begin`/`synth:end` markers of the block README is rewritten: a resource and timing table per config, the hard-block configuration (e.g. BRAM `DOA_REG=1`), and the worst path. The marker records a hash of the block's sources and `synth.toml`; `just synth-check` compares it to the current files, so stale results are visible without Vivado.

## Boards

Each board's recipes build full FPGA bitstreams and firmware, load them onto the attached hardware and smoke-test it.

| Board | FPGA / SoC | Recipes | Docs |
| --- | --- | --- | --- |
| [ADALM PLUTO](https://wiki.analog.com/university/tools/pluto) | Zynq-7010 + AD9363 | `just pluto ...` | [boards/pluto/README.md](boards/pluto/README.md) |
| [CMOD A7-15T](https://digilent.com/reference/programmable-logic/cmod-a7/start) | Artix-7 `xc7a15tcpg236-1` | `just cmod_a7 ...` | [boards/cmod_a7/README.md](boards/cmod_a7/README.md) |

```
just pluto init           # fetch ADI's plutosdr-fw @ v0.40 + its hdl (`init full` adds linux/u-boot/br2-external for firmware images)
just pluto build base     # Vivado: boards/pluto/base → build/pluto/base/system_top.{xsa,bit,bit.bin}
just pluto load base      # reprogram the running PLUTO's FPGA in seconds, then `just pluto smoke`
```

## Apps

An app is an end-to-end system in `apps/<app>/`. Its design for a board builds with that board's recipes under the app's name, e.g. `just pluto build <app>` builds `apps/<app>/pluto/`, and `just cmod_a7 build <app>` builds `apps/<app>/cmod_a7/`. Conventions are in [apps/README.md](apps/README.md).

