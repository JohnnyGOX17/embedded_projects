# Apps

End-to-end systems: blocks from `hdl/`, `dsplib` and `rust/` composed on a board from [`boards/`](../boards), with everything else they need to run (FPGA top level, embedded SW, OS additions, system tests). The model is [Maia SDR](https://maia-sdr.org/), which ships its own FPGA design, software and firmware image for the ADALM PLUTO.

An app grows in place from experiment to prototype to release. Anything in it that can be simulated on its own becomes a block in `hdl/` (with its model and cocotb test), even if only this app uses it so far. Anything every design on a board needs goes in `boards/<board>/`.

## Layout

```
apps/<app>/
├── README.md        # what it does, how to build and run it, status (experiment, prototype, release)
├── <board>/         # its FPGA design for that board, built by the board's recipes (e.g. pluto/)
├── sw/              # software that runs on the board or the host
└── test_<app>.py    # system and hardware-in-the-loop tests
```

- **PLUTO designs**: start from [`pluto_modem/pluto/`](pluto_modem/pluto), an RTL project with no block design. A block design in the shape of [`boards/pluto/base/`](../boards/pluto/base) works too. The board recipes take the app's name as the design: `just pluto build <app>`, `just pluto load <app>`, `just pluto fw <app>`, with outputs in `build/pluto/<app>/`. A board design of the same name takes precedence.
- **CMOD A7 designs**: `just cmod_a7 build <app>` and `just cmod_a7 program <app>`, with outputs in `build/cmod_a7/<app>/`. See [`neorv32_mcu/cmod_a7/`](neorv32_mcu/cmod_a7) for a design with its own Vivado project script.
- **OS**: `just pluto fw <app>` packs the board's OS image ([`boards/pluto/os`](../boards/pluto/os)) with the app's bitstream. An app that needs its own packages or kernel drivers in the image puts a Yocto layer in its `pluto/` directory; wiring that layer into `fw` (e.g. a kas overlay on `boards/pluto/os/kas.yml`) comes with the first app that needs it.
- **App recipes**: for recipes of its own (run, capture, ...), give the app `apps/<app>/<app>.just` and add `mod <app> 'apps/<app>/<app>.just'` to the root justfile.

## Apps

- [`pluto_modem`](pluto_modem/README.md): an OTA modem on the PLUTO. So far the radio alone, from scratch in RTL, without modem DSP.
- [`neorv32_mcu`](neorv32_mcu/README.md): a RISC-V microcontroller on the CMOD A7, for prototyping microcontroller software.
