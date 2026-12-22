# NEORV32 microcontroller on the CMOD A7: C, C++ and Rust programs from sw/<program> → build → upload over the USB UART.
# Loaded by the root justfile as `mod neorv32_mcu`; the FPGA design builds with `just cmod_a7 build neorv32_mcu`.

root := justfile_directory()
neorv32 := root / "third_party/neorv32"
out := root / "build/neorv32_mcu"
# channel B of the CMOD A7's USB bridge; other boards take /dev/ttyUSB* numbers too
port := env("NEORV32_PORT", "$(echo /dev/serial/by-id/usb-Digilent_*-if01-port0)")

# Compile sw/<program>, or NEORV32's own sw/example/<program> → build/neorv32_mcu/<program>/{main.elf,neorv32_exe.bin}
build program="hello":
    #!/usr/bin/env bash
    set -euo pipefail
    src={{ source_directory() }}/sw/{{ program }}
    [[ -d $src ]] || src={{ neorv32 }}/sw/example/{{ program }}  # our program wins over an example of the same name
    [[ -d $src ]] || { echo "no program {{ program }} in apps/neorv32_mcu/sw or third_party/neorv32/sw/example" >&2; exit 1; }
    mkdir -p {{ out }}/{{ program }}
    with={{ root }}/scripts/with-vivado.sh
    make="$with make -s -C {{ out }}/{{ program }} -f {{ source_directory() }}/sw/Makefile PROGRAM_DIR=$src"
    if [[ ! -f $src/Cargo.toml ]]; then
        $make exe asm
    else  # Rust: Cargo links the ELF, which then becomes a bootloader file like any other
        (cd $src && CARGO_TARGET_DIR={{ out }}/{{ program }}/target cargo build --release)
        image_gen={{ neorv32 }}/sw/image_gen/image_gen
        $make $image_gen
        cd {{ out }}/{{ program }}
        cp target/riscv32imac-unknown-none-elf/release/{{ program }} main.elf
        $with ${RISCV_PREFIX:-riscv64-unknown-elf-}size main.elf
        $with ${RISCV_PREFIX:-riscv64-unknown-elf-}objcopy -O binary main.elf elf.bin
        $image_gen -t exe -b 0 -i elf.bin -o neorv32_exe.bin
    fi

# Build a program, upload it to the bootloader and open the console (Ctrl-C to leave)
run program="hello": (build program)
    #!/usr/bin/env bash
    set -euo pipefail
    port={{ port }}
    [[ -e $port ]] || { echo "no serial port $port: is the CMOD A7 plugged in? NEORV32_PORT overrides it" >&2; exit 1; }
    exec 9<>$port  # stays open until the console is up, so nothing the program prints first gets lost
    stty -F $port 19200 raw -echo
    wait_for() {
        local seen= c
        until [[ $seen == *"$1"* ]]; do
            IFS= read -rN1 -t10 -u9 c || { printf 'no "%s" from the bootloader within 10 s, but: %q\n' "$1" "$seen" >&2; exit 1; }
            seen+=$c
        done
    }
    read -rp "Press BTN0 on the board (reset), then Enter: " || true
    printf ' u' >&9  # stop the auto-boot countdown, start an upload
    wait_for 'neorv32_exe.bin... '
    cat {{ out }}/{{ program }}/neorv32_exe.bin >&9
    wait_for OK
    printf e >&9  # execute
    {{ just_executable() }} -f {{ root }}/justfile neorv32_mcu console

# Terminal on the board's UART, 19200 baud (Ctrl-C to leave)
console:
    #!/usr/bin/env bash
    set -euo pipefail
    port={{ port }}
    [[ -e $port ]] || { echo "no serial port $port: is the CMOD A7 plugged in? NEORV32_PORT overrides it" >&2; exit 1; }
    exec 9<>$port
    stty -F $port 19200 raw -echo
    [[ -t 0 ]] && { tty=$(stty -g); stty -icanon -echo; }  # keys go to the board as they are typed
    cat <&9 &
    trap 'kill %1; [[ -z ${tty:-} ]] || stty $tty' EXIT
    cat >&9
