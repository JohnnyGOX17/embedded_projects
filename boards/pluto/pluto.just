# ADALM PLUTO system builds: boards/pluto/<design> or apps/<app>/pluto → bitstream → device, and full firmware images.
# Loaded by the root justfile as `mod pluto`; see boards/pluto/README.md for the loop.

root := justfile_directory()
fw := root / "third_party/plutosdr-fw"
host := env("PLUTO_HOST", "192.168.2.1")
# The PLUTO is a USB-local device at a fixed IP whose host key changes on reflash; it has no sftp-server, hence scp -O
ssh_opts := "-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=5"
ssh := "ssh " + ssh_opts + " root@" + host
scp := "scp -O " + ssh_opts
yocto := root / "build/pluto/yocto"
# FIT signing keys: outside the repo and build/, since the device's U-Boot carries the public key
keys := env("KEYS_DIR", env("HOME") / ".local/share/dsplib/pluto-keys")
# U-Boot host tools (mkimage, fdt_add_pubkey, ...) built from the pinned U-Boot by `_u-boot-tools`
tools := root / "build/pluto/u-boot-tools"
console := "python3 -I " + source_directory() / "console.py"
backups := env("HOME") / ".local/share/dsplib/pluto-backup"
# ADI's release for the pinned tag: bump both with the submodule (sha256 as GitHub lists it for the asset)
release_tag := "v0.40"
release_sha256 := "b8a4ff9f4a8483e09f205925f75769b9dfea03e50a3e8da2f317539905658bb6"

# Fetch plutosdr-fw at its pinned tag plus ADI hdl; `just pluto init full` also fetches linux/u-boot/br2-external (for `fw`)
init full="":
    git -C {{ root }} submodule update --init third_party/plutosdr-fw
    git -C {{ fw }} submodule update --init --depth 1 hdl {{ if full == "full" { "linux u-boot br2-external" } else { "" } }}

# Download ADI's released firmware for the pinned tag → build/pluto/release-<tag>/: recovery images, and the FSBL now flashed
release:
    #!/usr/bin/env bash
    set -euo pipefail
    out={{ root }}/build/pluto/release-{{ release_tag }} zip=plutosdr-fw-{{ release_tag }}.zip
    mkdir -p $out && cd $out
    [[ -f $zip ]] || { curl -fL -o $zip.part https://github.com/analogdevicesinc/plutosdr-fw/releases/download/{{ release_tag }}/$zip && mv $zip.part $zip; }
    echo "{{ release_sha256 }}  $zip" | sha256sum -c --quiet
    unzip -o -q $zip
    ls -l

# Host tools from the pinned U-Boot, rebuilt when the pin moves: the same mkimage/FIT code as the U-Boot that checks it
[private]
_u-boot-tools:
    #!/usr/bin/env bash
    set -euo pipefail
    [[ -f {{ fw }}/u-boot/Makefile ]] || { echo "U-Boot sources missing: run just pluto init full" >&2; exit 1; }
    rev=$(git -C {{ fw }}/u-boot rev-parse HEAD)
    [[ $(cat {{ tools }}/rev 2>/dev/null) == $rev ]] && exit 0
    src={{ tools }}/src
    rm -rf {{ tools }} && mkdir -p $src
    # build a clean export: an in-tree build left in the submodule would make U-Boot refuse
    git -C {{ fw }}/u-boot archive HEAD | tar -x -C $src
    make -C $src -s tools-only_defconfig
    $src/scripts/config --file $src/.config -d TOOLS_MKEFICAPSULE  # UEFI capsules: unused, and it needs gnutls headers
    make -C $src -s olddefconfig
    make -C $src -s -j$(nproc) tools-only NO_PYTHON=1
    cp $src/tools/{mkimage,mkenvimage,fdt_add_pubkey,fit_check_sign} {{ tools }}/
    rm -rf $src
    echo $rev > {{ tools }}/rev

# One-time: install your SSH public key on the PLUTO (prompts for the password, default `analog`); survives reflashing
ssh-key:
    cat ~/.ssh/id_*.pub | {{ ssh }} 'mkdir -p ~/.ssh && cat >> ~/.ssh/authorized_keys && sort -u -o ~/.ssh/authorized_keys ~/.ssh/authorized_keys && device_persistent_keys'

# Run a command on the PLUTO (quote it to keep `;` and pipes remote), or open a shell with no arguments
[positional-arguments]
ssh *cmd:
    {{ ssh }} "$@"

# Vivado build of boards/pluto/<design>, or apps/<design>/pluto for an app, on the pinned ADI hdl → build/pluto/<design>/system_top.{bit,bit.bin}
build design="base":
    #!/usr/bin/env bash
    set -euo pipefail
    src={{ root }}/boards/pluto/{{ design }} out={{ root }}/build/pluto/{{ design }}
    [[ -d $src ]] || src={{ root }}/apps/{{ design }}/pluto  # a board design wins over an app of the same name
    [[ -f $src/build.tcl || -f $src/system_project.tcl ]] || { echo "no design at boards/pluto/{{ design }} or apps/{{ design }}/pluto" >&2; exit 1; }
    [[ -f {{ fw }}/hdl/projects/pluto/system_bd.tcl ]] || { echo "ADI hdl missing: run just pluto init" >&2; exit 1; }
    mkdir -p $out && cd $out
    if [[ -f $src/build.tcl ]]; then  # RTL project: the script leaves system_top.bit here
        rm -f system_top.bit{,.bin}  # a failed build must not leave the old one to be loaded
        {{ root }}/scripts/with-vivado.sh vivado -mode batch -nojournal -log vivado.log -source $src/build.tcl
    else  # ADI block design
        ln -sfn $src/* $out/  # make and Vivado run in $out, so the design directory only ever holds sources
        ADI_HDL_DIR={{ fw }}/hdl {{ root }}/scripts/with-vivado.sh make
        grep -q 'All user specified timing constraints are met' timing_impl.log || { echo "timing not met: $out/timing_impl.log" >&2; exit 1; }
        cp pluto.sdk/system_top.xsa .
        unzip -o -q system_top.xsa system_top.bit
    fi
    # the Zynq FPGA manager wants a byte-swapped .bin, not a .bit
    echo 'all:{ system_top.bit }' > bit2bin.bif
    {{ root }}/scripts/with-vivado.sh bootgen -image bit2bin.bif -arch zynq -process_bitstream bin -w >/dev/null
    ls -l system_top.*

# Update the resource table in apps/<design>/README.md from its last build
util design:
    @cd {{ root }} && uv run python {{ source_directory() }}/util.py {{ design }}

# Program the running PLUTO's FPGA with build/pluto/<design> (no reboot; a power cycle restores the flashed one)
load design="base": && smoke
    #!/usr/bin/env bash
    set -euo pipefail
    bin={{ root }}/build/pluto/{{ design }}/system_top.bit.bin
    [[ -f $bin ]] || { echo "no $bin: run just pluto build {{ design }}" >&2; exit 1; }
    {{ scp }} $bin root@{{ host }}:/lib/firmware/dsplib.bit.bin
    {{ ssh }} sh -s < {{ source_directory() }}/fpga_load.sh

# Check the PLUTO's FPGA is programmed, its IIO devices probed and the RX DMA path returns live samples
smoke:
    {{ ssh }} sh -s < {{ source_directory() }}/smoke.sh

# Read which design the PLUTO's FPGA is running: its version, Git commit and build time
sysid:
    @{{ ssh }} sh -s < {{ source_directory() }}/sysid.sh

# Firmware image: Yocto OS (boards/pluto/os, in kas-container; first run 1-2 h) + <design>'s bitstream → build/pluto/<design>/fw/pluto.{frm,dfu}
fw design="base": _u-boot-tools
    #!/usr/bin/env bash
    set -euo pipefail
    bit={{ root }}/build/pluto/{{ design }}/system_top.bit out={{ root }}/build/pluto/{{ design }}/fw
    [[ -f $bit ]] || { echo "no $bit: run just pluto build {{ design }}" >&2; exit 1; }
    [[ -f {{ fw }}/linux/Makefile ]] || { echo "kernel/U-Boot sources missing: run just pluto init full" >&2; exit 1; }
    mkdir -p {{ yocto }}
    KAS_WORK_DIR={{ yocto }} kas-container build {{ source_directory() }}/os/kas.yml
    rm -rf $out && mkdir -p $out
    cp -L {{ yocto }}/build/tmp/deploy/images/pluto/{zImage,zynq-pluto-sdr-revc.dtb} $bit {{ source_directory() }}/pluto{,-stock}.its $out/
    cp -L {{ yocto }}/build/tmp/deploy/images/pluto/dsplib-pluto-image-pluto.rootfs.cpio.gz $out/rootfs.cpio.gz
    sign=()
    [[ -f {{ keys }}/dsplib-dev.key ]] && sign=(-k {{ keys }}) || echo "UNSIGNED: no {{ keys }}/dsplib-dev.key (just pluto keys)" >&2
    cd $out
    # a design's own device tree changes, on top of the kernel's
    dt={{ root }}/boards/pluto/{{ design }}/devicetree.dtsi
    [[ -f $dt ]] || dt={{ root }}/apps/{{ design }}/pluto/devicetree.dtsi
    if [[ -f $dt ]]; then
        { dtc -q -I dtb -O dts zynq-pluto-sdr-revc.dtb; cat $dt; } > devicetree.dts
        dtc -q -O dtb -o zynq-pluto-sdr-revc.dtb devicetree.dts
    fi
    # pluto: for the U-Boot `just pluto boot` builds (signed); pluto-stock: for ADI's stock U-Boot
    {{ tools }}/mkimage -f pluto.its "${sign[@]}" pluto.itb >/dev/null
    {{ tools }}/mkimage -f pluto-stock.its pluto-stock.itb >/dev/null
    for i in pluto pluto-stock; do
        size=$(stat -c %s $i.itb)
        (( size <= 0x1E00000 )) || { echo "$i.itb is $size bytes; the qspi-linux partition holds 31457280" >&2; exit 1; }
        # .frm: image + its md5 (update_frm.sh checks it); .dfu: image + DFU suffix
        { cat $i.itb; md5sum $i.itb | cut -d ' ' -f 1; } > $i.frm
        cp $i.itb $i.dfu && dfu-suffix -v 0x0456 -p 0xb673 -a $i.dfu >/dev/null
    done
    ls -l pluto{,-stock}.{frm,dfu}

# One-time: create the dev FIT-signing key pair in KEYS_DIR (default ~/.local/share/dsplib/pluto-keys); never overwrites
keys:
    #!/usr/bin/env bash
    set -euo pipefail
    k={{ keys }}/dsplib-dev
    [[ -e $k.key ]] && { echo "$k.key exists; not overwriting (a PLUTO whose U-Boot holds its public key needs it)"; exit 0; }
    mkdir -p -m 700 {{ keys }}
    (umask 077 && openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out $k.key 2>/dev/null)
    openssl req -batch -new -x509 -days 3650 -key $k.key -subj /CN=dsplib-dev -out $k.crt
    ls -l $k.key $k.crt

# fsbl: empty builds ours; a boot image path (.bin/.dfu, e.g. an ADI release's boot.dfu) reuses that image's FSBL instead
# Boot image: FSBL from boards/pluto/boot/fsbl + Yocto's U-Boot → build/pluto/boot/{boot,uboot-env}.dfu (nothing is flashed)
boot design="base" fsbl="": _u-boot-tools
    #!/usr/bin/env bash
    set -euo pipefail
    xsa={{ root }}/build/pluto/{{ design }}/system_top.xsa out={{ root }}/build/pluto/boot img={{ yocto }}/build/tmp/deploy/images/pluto
    [[ -f $img/u-boot.bin ]] || { echo "no U-Boot in $img: run just pluto fw first" >&2; exit 1; }
    src={{ fsbl }}; [[ -z $src || $src == /* ]] || src={{ invocation_directory() }}/$src
    mkdir -p $out && cd $out
    if [[ -n $src ]]; then
        # Zynq boot header: FSBL offset, length and load address at 0x30/0x34/0x38 (an encrypted FSBL can't be reused)
        u32() { od -An -tu4 -j $1 -N4 $src | tr -d ' '; }
        (( $(od -An -tu4 -j 0x28 -N4 $src) == 0 && $(u32 0x38) == 0 )) || { echo "$src: FSBL encrypted or not at 0x0" >&2; exit 1; }
        tail -c +$(( $(u32 0x30) + 1 )) $src | head -c $(u32 0x34) > fsbl.bin
        # bootgen takes an ELF: relink the raw FSBL at its load address 0
        {{ root }}/scripts/with-vivado.sh arm-none-eabi-ld -b binary --section-start=.data=0 -e 0 -o fsbl.elf fsbl.bin
        echo "FSBL from $src"
    else
        [[ -f $xsa ]] || { echo "no $xsa: run just pluto build {{ design }} (RTL designs have none: use base, whose PS settings they share)" >&2; exit 1; }
        {{ root }}/scripts/with-vivado.sh xsct {{ source_directory() }}/boot/fsbl.tcl $xsa $out/ws {{ source_directory() }}/boot/fsbl > xsct.log 2>&1 \
            || { tail -30 xsct.log >&2; exit 1; }
        cp -L ws/fsbl/Release/fsbl.elf .
    fi
    cp -L $img/u-boot-nodtb.bin $img/u-boot.dtb {{ source_directory() }}/boot/boot.bif .
    if [[ -f {{ keys }}/dsplib-dev.crt ]]; then
        # U-Boot then refuses any FIT whose configuration isn't signed by this key
        {{ tools }}/fdt_add_pubkey -a sha256,rsa2048 -k {{ keys }} -n dsplib-dev -r conf u-boot.dtb
    else
        echo "NO KEY: this U-Boot checks image hashes but no signature (just pluto keys)" >&2
    fi
    cat u-boot-nodtb.bin u-boot.dtb > u-boot.bin
    {{ root }}/scripts/with-vivado.sh bootgen -arch zynq -image boot.bif -o boot.bin -w >/dev/null
    # U-Boot reads an extra env block at 0xFF000 of the same 1 MB partition, so boot.bin must end before it
    (( $(stat -c %s boot.bin) <= 0xFF000 )) || { echo "boot.bin overruns 0xFF000" >&2; exit 1; }
    {{ tools }}/mkenvimage -s 0x20000 -o uboot-env.bin $img/u-boot-adi-initial-env
    for f in boot uboot-env; do cp $f.bin $f.dfu && dfu-suffix -v 0x0456 -p 0xb673 -a $f.dfu >/dev/null; done
    ls -l boot.bin boot.dfu uboot-env.dfu

# Drive it with `just pluto console`. Nothing is flashed, but its first boot resets the U-Boot env (mtd1) to its own
# defaults (env_version), so run `just pluto backup` first.
# Run build/pluto/boot/u-boot.bin from RAM via the running U-Boot's console and DFU, stopping at its prompt
uboot-ram:
    #!/usr/bin/env bash
    set -euo pipefail
    ub={{ root }}/build/pluto/boot/u-boot.bin
    [[ -f $ub ]] || { echo "no $ub: run just pluto boot" >&2; exit 1; }
    {{ ssh }} device_reboot break || true
    {{ console }} --spam --until 'Pluto> ' --timeout 30 >/dev/null
    {{ console }} --send 'setenv dfu_alt_info "u-boot.bin ram 0x4000000 0x100000" && dfu 0 ram 0' --timeout 1 >/dev/null
    for _ in $(seq 20); do lsusb -d 0456:b674 >/dev/null && break; sleep 0.5; done
    dfu-util -d 0456:b673,0456:b674 -a u-boot.bin -D $ub
    dfu-util -d 0456:b673,0456:b674 -a u-boot.bin -e
    # the prompt can return before the console opens (and flushes input): ask for a fresh one
    {{ console }} --send '' --until 'Pluto> ' --timeout 10 >/dev/null
    # caches off so the CPU runs what DFU wrote to RAM; the CRs stop the new U-Boot's autoboot
    {{ console }} --send 'dcache off; icache off; go 0x4000000' --spam --until 'U-Boot 2025\.01-dsplib[^\n]*\n[\s\S]*Pluto> ' --timeout 30

# Writes mtd3 (signed firmware), mtd1 (env) and mtd0 (FSBL + U-Boot) in one DFU session from the U-Boot prompt (needs
# the console), then resets. Only JTAG recovers a boot image that doesn't start, so prove it with uboot-ram first.
# Flash the boot chain from `just pluto boot` with <design>'s signed firmware, then reset into it
[confirm("Write FSBL + U-Boot (mtd0), U-Boot env (mtd1) and signed firmware (mtd3) to the PLUTO? Only JTAG recovers a bad boot image. [y/N]")]
flash-boot design="base": _u-boot-tools && up smoke
    #!/usr/bin/env bash
    set -euo pipefail
    b={{ root }}/build/pluto/boot f={{ root }}/build/pluto/{{ design }}/fw
    for x in $b/boot.dfu $b/uboot-env.dfu $f/pluto.dfu; do [[ -f $x ]] || { echo "no $x: run just pluto boot / fw" >&2; exit 1; }; done
    # never flash a U-Boot that refuses the firmware flashed with it
    {{ tools }}/fit_check_sign -f $f/pluto.itb -k $b/u-boot.dtb -c config-8 2>&1 | grep -q 'Signature check OK' \
        || { echo "$f/pluto.itb doesn't verify against $b/u-boot.dtb: rebuild both with the same key" >&2; exit 1; }
    # DFU straight from the U-Boot prompt, not via the env's dfu_sf script: that script carries on booting the old
    # U-Boot after DFU ends (dfu-util -R doesn't reliably reset this board), and saves its env after firmware.dfu
    {{ ssh }} device_reboot break || true
    {{ console }} --spam --until 'Pluto> ' --timeout 30 >/dev/null
    {{ console }} --send 'sf probe && sf protect unlock 0 100000 && run dfu_sf_info && dfu 0 sf 0:0:40000000:0' --timeout 1 >/dev/null
    for _ in $(seq 20); do lsusb -d 0456:b674 >/dev/null && break; sleep 0.5; done
    d="dfu-util -d 0456:b673,0456:b674"
    $d -a firmware.dfu -D $f/pluto.dfu
    $d -a uboot-env.dfu -D $b/uboot-env.dfu
    $d -a boot.dfu -D $b/boot.dfu
    $d -a boot.dfu -e
    {{ console }} --send '' --until 'Pluto> ' --timeout 10 >/dev/null
    # shortcut: a reset right after the typed line stops the next zero-delay autoboot (a stray console byte, cause not
    # pinned down); the pause avoids it. Revisit if autoboot still stops: `just pluto console --send boot` recovers
    {{ console }} --send 'sleep 1; reset' --timeout 1 >/dev/null

# Talk to the serial console (power micro-USB), e.g. `just pluto console --send printenv --until 'Pluto> '`
[positional-arguments]
console *args:
    @{{ console }} "$@"

# Copy the PLUTO's whole QSPI flash (mtd0-3) and U-Boot env to ~/.local/share/dsplib/pluto-backup/<time>/
backup:
    #!/usr/bin/env bash
    set -euo pipefail
    d={{ backups }}/$(date +%Y%m%d-%H%M%S); mkdir -p $d
    for m in 0 1 2 3; do {{ ssh }} "dd if=/dev/mtd$m bs=64k 2>/dev/null" > $d/mtd$m.bin; done
    {{ ssh }} 'cat /proc/mtd /proc/cmdline; fw_printenv' > $d/info.txt
    ls -l $d

# uboot: dsplib (ours, signed pluto.dfu) or stock (ADI's, pluto-stock.dfu); empty asks the running PLUTO.
# Boot build/pluto/<design>/fw from RAM over DFU (not flashed; a power cycle returns to flash)
ram design="base" uboot="": && up
    #!/usr/bin/env bash
    set -euo pipefail
    u={{ uboot }}
    if [[ -z $u ]]; then
        cmdline=$({{ ssh }} cat /proc/cmdline) || { echo "can't reach the PLUTO to ask which U-Boot it runs: pass it: just pluto ram <design> dsplib|stock" >&2; exit 1; }
        [[ $cmdline == *-dsplib* ]] && u=dsplib || u=stock
    fi
    case $u in dsplib) f=pluto ;; stock) f=pluto-stock ;; *) echo "uboot=$u: use dsplib or stock" >&2; exit 1 ;; esac
    dfu={{ root }}/build/pluto/{{ design }}/fw/$f.dfu
    [[ -f $dfu ]] || { echo "no $dfu: run just pluto fw {{ design }}" >&2; exit 1; }
    echo "$u U-Boot: sending $f.dfu"
    {{ ssh }} device_reboot ram || true
    for _ in $(seq 30); do lsusb -d 0456:b674 >/dev/null && break; sleep 1; done
    dfu-util -d 0456:b673,0456:b674 -a firmware.dfu -D $dfu
    dfu-util -d 0456:b673,0456:b674 -a firmware.dfu -e

# Write a firmware image to the PLUTO's flash and reboot into it, e.g. build/pluto/base/fw/pluto.frm
[no-cd]
flash frm: && up
    #!/usr/bin/env bash
    set -euo pipefail
    {{ scp }} "{{ frm }}" root@{{ host }}:/tmp/pluto.frm
    # update_frm.sh exits 0 even when it fails, so require its "Done"
    {{ ssh }} update_frm.sh /tmp/pluto.frm | tee /dev/stderr | grep -qx Done
    {{ ssh }} device_reboot reset || true

# Wait for the PLUTO to answer SSH, then print its firmware versions
[private]
up:
    #!/usr/bin/env bash
    sleep 5  # let a just-requested reboot take the link down first
    for _ in $(seq 60); do {{ ssh }} true 2>/dev/null && break; sleep 2; done
    {{ ssh }} cat /opt/VERSIONS
