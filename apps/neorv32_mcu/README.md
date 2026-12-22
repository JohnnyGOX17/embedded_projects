# neorv32_mcu

A RISC-V microcontroller on the [CMOD A7](../../boards/cmod_a7/README.md), for prototyping microcontroller software: the [NEORV32](https://github.com/stnolting/neorv32) processor with its peripherals on the module's pins. **Status: experiment.** It runs on a board: bootloader, console, timer and random numbers. The header pins, buttons and RGB LED have only been checked in simulation.

```
git submodule update --init third_party/neorv32

just cmod_a7 build neorv32_mcu     # FPGA design -> build/cmod_a7/neorv32_mcu/top.bit, about 3 min
just cmod_a7 program neorv32_mcu   # over JTAG; lost on power cycle

just neorv32_mcu run hello         # compile sw/hello, upload it over the USB UART, open the console
just neorv32_mcu run hello_rust    # the same in Rust, on Embassy
just neorv32_mcu console           # only the console
```

The FPGA is built once. After that, `run` alone takes a changed program to the board: press BTN0 when it asks, and the program is running a few seconds later. Ctrl-C leaves the console (`just` reports it as an error). Another reset returns to the bootloader, where typing `e`, then `y`, in the console starts the uploaded program again.

## The microcontroller

| | |
| --- | --- |
| CPU | RV32IMAC at 100 MHz, single-cycle multiplier and shifter |
| Memory | 64 KB for the program at `0x0000_0000`, 16 KB RAM at `0x8000_0000` |
| Peripherals | GPIO with interrupts, 2 UARTs, SPI, I2C ("TWI"), 7 PWM channels, general-purpose timer, machine timer (CLINT), watchdog, true random number generator |

| DIP pin | Function | On the module | Function |
| --- | --- | --- | --- |
| 1-14 | GPIO 1-14, inputs after reset | LED0 | GPIO 0, output. The bootloader blinks it |
| 17, 18 | UART1 TX, RX | LED1 | GPIO 15, output |
| 19, 20 | I2C SDA, SCL. Add pull-ups | BTN0 | Reset |
| 21, 22, 23 | SPI SCK, MOSI, MISO | BTN1 | GPIO 16, input |
| 26, 27 | SPI chip select 0, 1 | RGB LED | PWM 0 (red), 1 (green), 2 (blue) |
| 28-31 | PWM 3-6 | USB | UART0, 19200 baud |

All I/O is 3.3 V. GPIO pins drive only after the program makes them outputs (`neorv32_gpio_pin_dir_set`).

## Programs

A program is a directory in [`sw/`](sw) with C, C++ or assembly files. Copy [`sw/hello`](sw/hello/main.c) to start one. It gets NEORV32's [driver library](https://stnolting.github.io/neorv32/sw/files.html), startup code and linker script, plus newlib with a 4 KB heap.

NEORV32's own [examples](https://github.com/stnolting/neorv32/tree/v1.13.9/sw/example) run by name too, e.g. `just neorv32_mcu run demo_trng` for statistics and health tests of the random numbers. Those that need their own makefile (FreeRTOS, CoreMark) or hardware left out here don't.

The C compiler is the RISC-V GCC that comes with Vivado/Vitis 2025.1. For another one, put it on the `PATH` and set `RISCV_PREFIX`, e.g. `riscv-none-elf-`.

### Rust

A directory with a `Cargo.toml` is built with Cargo. [`sw/hello_rust`](sw/hello_rust/src/main.rs) does what `hello` does, as two [Embassy](https://embassy.dev) tasks. To start another program, copy it and change the package name in `Cargo.toml` to the new directory's name. `rustup` installs the target on the first build.

The hardware support is [`embassy-neorv32`](https://crates.io/crates/embassy-neorv32) 0.2.1. **It is written for NEORV32 v1.12.8, and this is v1.13.9**, which changed some registers. The crate compiles all the same, so mind which parts of it you use:

| Part of the crate | On this microcontroller |
| --- | --- |
| Startup, `embassy-time`, GPIO outputs, `SysInfo::clock_freq` | Work, `hello_rust` uses them |
| PWM, watchdog, GPIO inputs | Same registers, not tried |
| GPIO 1-14 as outputs | The crate doesn't know the new direction register: also set the pin's bit in `0xFFFC_0008` |
| UART, TRNG | **Don't work.** Use [`drivers.rs`](sw/hello_rust/src/drivers.rs), which has blocking UART output and the TRNG |
| SPI, I2C | **Don't work**: their registers changed too, and there is no replacement here yet |

### Console

The console is found by the board's USB name. `NEORV32_PORT` overrides it.

## Design

| File | |
| --- | --- |
| [`cmod_a7/build.tcl`](cmod_a7/build.tcl) | The Vivado project: sources, runs, timing check |
| [`cmod_a7/top.vhd`](cmod_a7/top.vhd) | Clock, processor configuration, pins |
| [`cmod_a7/pins.xdc`](cmod_a7/pins.xdc) | Header pins. On-board ones are in the board's `cmod_a7.xdc` |
| [`sw/Makefile`](sw/Makefile) | C compiler flags. The CPU extensions and memory sizes must match `top.vhd` |
| [`sw/hello_rust/`](sw/hello_rust) | For Rust, the same is in `.cargo/config.toml` and `memory.x`, and the clock in `Cargo.toml` |
| [`neorv32_mcu.just`](neorv32_mcu.just) | Build, upload, console |

It uses 3,284 LUTs (32%), 2,496 flip-flops (12%), 4 DSP48s and 22 of the 25 block RAMs. The slowest path has 0.9 ns to spare.

**To change the microcontroller**, edit the generics in `top.vhd`: [`neorv32_top.vhd`](https://github.com/stnolting/neorv32/blob/v1.13.9/rtl/core/neorv32_top.vhd) lists them all.

**The random number generator** is [neoTRNG](https://github.com/stnolting/neoTRNG) 3.4. It has no submodule of its own because NEORV32 includes it, in `neorv32_trng.vhd`. It has the default size: three ring oscillators, of 5, 7 and 9 inverters.

## Verification

[`test_neorv32_mcu.py`](test_neorv32_mcu.py) programs an attached board, uploads `hello` and `hello_rust`, and checks that random numbers come back at the right pace: `uv run pytest apps/neorv32_mcu`, after `just cmod_a7 build neorv32_mcu`.

On the board, `demo_trng` gives about 516 KB/s of random bytes and passes its two NIST SP 800-90B health tests (a few seconds each). Its histogram of 4,194,304 bytes is as even as chance allows: chi-squared 275 with 255 degrees of freedom. That is a sanity check, not a certification for cryptography.
