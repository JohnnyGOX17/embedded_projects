# Digilent CMOD A7 builds

Board support for the [Digilent CMOD A7-15T](https://digilent.com/reference/programmable-logic/cmod-a7/start): an Artix-7 `xc7a15tcpg236-1` in a 48-pin DIP module, with a 12 MHz oscillator, 2 LEDs, an RGB LED, 2 buttons, and USB JTAG plus a UART over one micro-USB. Blocks stay in [`hdl/`](../../hdl); a design here places them on the board's pins.

## Layout

```
boards/cmod_a7/
├── cmod_a7.just     # `just cmod_a7 <recipe>`
├── cmod_a7.xdc      # on-board I/O pins (from Digilent's master XDC), SRAM, flash and analog inputs included, shared by every design
├── build.tcl        # Vivado project from <design>/files.f + cmod_a7.xdc → top.bit
├── program.tcl      # JTAG programming
├── flash.tcl        # writes a design to the flash, for power-up
└── <design>/        # one FPGA design per directory
    ├── files.f          # sources, repo-relative (blocks from hdl/ plus the design's own)
    └── top.sv           # module `top`; port names match cmod_a7.xdc
```

A design declares only the board ports it uses. Constraints on undeclared ports are skipped, and a declared port that is missing from `cmod_a7.xdc` fails at bitgen as unconstrained. The 44 digital DIP header pins are not in `cmod_a7.xdc`: copy them from [Digilent's master XDC](https://github.com/Digilent/digilent-xdc/blob/master/Cmod-A7-Master.xdc) when a design needs them. An app's design for this board goes in `apps/<app>/cmod_a7/`, with the same shape. A design that needs more than a source list (its own constraints, a VHDL library) has its own `build.tcl` instead of `files.f`, like [`neorv32_mcu`](../../apps/neorv32_mcu/cmod_a7/build.tcl).

## Usage

```
just cmod_a7 build base     # build/cmod_a7/base/base.xpr → top.bit; fails if timing is not met
just cmod_a7 program base   # JTAG; lost on power cycle
just cmod_a7 flash base     # to the flash: the FPGA loads it at every power-up
just cmod_a7 util neorv32_mcu   # write the last build's resource use into the app's README
just vivado vivado build/cmod_a7/base/base.xpr   # open the project in the GUI
```

`build` recreates the project from scratch every time, so the design directory only ever holds sources. JTAG needs Vivado's cable udev rules (`<install>/data/xicom/cable_drivers/lin64/install_script/install_drivers/install_drivers`, run as root).

**How `flash` works.** The flash hangs on the FPGA's pins, not on JTAG. [`flash.tcl`](flash.tcl) has Vivado load a small helper design into the FPGA, which passes data from JTAG on to the flash. Vivado erases the 64 KB sectors that the design needs, writes them, reads them back to compare, and has the FPGA load itself from there. It takes about 80 s and replaces the design in the flash. Everything from `0x22_0000` on stays as it is. JTAG works whatever is in the flash, so a bad design there can always be replaced. Boards with a Micron flash need `part=n25q32-3.3v-spi-x1_x2_x4`; only the Macronix one has been tried.

## Designs

- **`base`**: the [NCO](../../hdl/dsp/nco/README.md) at 1 Hz from the 12 MHz clock. `sin_out` and `cos_out` each drive a first-order delta-sigma modulator onto `led[0]` and `led[1]`, so the two LEDs fade in and out a quarter period apart. The RGB LED is held off.
