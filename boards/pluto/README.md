# ADALM PLUTO system builds

Board support for the [ADALM PLUTO](https://wiki.analog.com/university/tools/pluto) (AD9363 + Zynq-7010): base FPGA designs, the boot chain and OS, and the recipes that build, load and test designs on the device. Blocks that don't know about the PLUTO stay in [`hdl/`](../../hdl), where they are simulated and synthesized on their own. A design places them into the PLUTO's data path. End-to-end systems built on the PLUTO (a modem, say) are apps: their design lives in [`apps/<app>/pluto/`](../../apps) and builds with the same recipes.

ADI's firmware tree is the submodule [`third_party/plutosdr-fw`](https://github.com/analogdevicesinc/plutosdr-fw), pinned at **v0.40**. That one pin fixes ADI's `hdl` (hdl_2026_r1), `linux` (6.12), `u-boot` and `br2-external` (their PLUTO userland scripts), and it requires **Vivado 2025.1**. Our designs build *out of tree* against that pinned `hdl`; the OS is our own Yocto build from those same pinned kernel and U-Boot sources. Nothing here edits ADI's repos (changes are patches and config fragments in our layer), so moving to a newer firmware release means bumping one gitlink.

## Layout

```
boards/pluto/
├── pluto.just           # `just pluto <recipe>`: loaded by the root justfile as a module
├── fpga_load.sh         # runs on the PLUTO: unbind PL drivers → program FPGA → rebind
├── smoke.sh             # runs on the PLUTO: FPGA programmed, IIO devices probed, RX DMA live
├── sysid.sh             # runs on the PLUTO: decode the system ID registers
├── console.py           # serial console helper (power micro-USB), used by `uboot-ram` and `console`
├── pluto.its            # FIT layout of pluto.frm: kernel, device tree, rootfs, bitstream; signed configuration
├── pluto-stock.its      # the same image laid out for ADI's stock U-Boot (unsigned)
├── os/                  # Yocto: kas.yml (poky + meta-oe, scarthgap, pinned) + our layer meta-dsplib-pluto/
│   └── meta-dsplib-pluto/   # machine, linux-adi + u-boot-adi (fragments, patches), PLUTO userland, image
├── boot/                # mtd0 boot image
│   ├── fsbl/                # Xilinx Zynq FSBL source (MIT), ours to edit; built against each design's XSA
│   ├── fsbl.tcl             # xsct: BSP from the XSA + our FSBL sources → fsbl.elf
│   └── boot.bif             # bootgen: FSBL + U-Boot (later: encryption/authentication attributes)
└── <design>/            # one FPGA design per directory; base/ is ADI's reference design, a block design
    ├── Makefile             # ADI project Makefile: LIB_DEPS + ADI's project-xilinx.mk
    ├── system_project.tcl   # Vivado project: part, top level, constraints
    └── system_bd.tcl        # block design: ADI's PLUTO design + this design's blocks
    (later) linux/ app/ test_<design>.py   # device tree + driver, userspace, hardware tests
                         # an app's design, apps/<app>/pluto/, has this shape or is an RTL project (below)
```

Build outputs go to `build/pluto/<design>/` (gitignored), where the design's sources are symlinked in and ADI's Makefile and Vivado run. The design directory only ever holds sources.

A design can instead be an **RTL project**, with no block design and no ADI build system: a directory with a `build.tcl`, which `build` runs in Vivado's batch mode and which leaves `system_top.bit` in the build directory. [`apps/pluto_modem`](../../apps/pluto_modem/README.md) is one: a much smaller `base`, with ADI's addresses and interrupts for the blocks it keeps. Start new designs from it.

Everything under `build/` comes back from the recipes on a fresh clone. These live outside git and don't:

- `.env` in the repo root (gitignored): `VIVADO_SETTINGS`, and optionally `PLUTO_HOST`, `PLUTO_CONSOLE` and `KEYS_DIR`.
- `KEYS_DIR` (default `~/.local/share/dsplib/pluto-keys`): the FIT-signing key pair. **Back it up.** A PLUTO running our U-Boot rejects images signed by any other key, so every machine that builds images for it needs this same pair.
- `~/.local/share/dsplib/pluto-backup/`: whole-flash copies made by `just pluto backup`.

## Setup (once per machine)

1. Point `.env` in the repo root at Vivado 2025.1: `VIVADO_SETTINGS=/path/to/Xilinx/2025.1/Vivado/settings64.sh`.
2. `just pluto init` fetches plutosdr-fw and its `hdl` (about 55 MB, shallow). `just pluto init full` also fetches linux/u-boot/br2-external, which `fw` and `boot` need. Host packages (Ubuntu names): `sudo apt install podman dfu-util device-tree-compiler curl unzip usbutils gcc make bison flex libssl-dev`, then `uv tool install kas`.
   - `fw` runs Yocto in a podman container. Its first run needs about 1-2 h and 80 GB under `build/pluto/yocto/`.
   - `fw` and `boot` build U-Boot's host tools (`mkimage`, `fdt_add_pubkey`, `mkenvimage`, `fit_check_sign`) from the pinned U-Boot into `build/pluto/u-boot-tools/`: seconds, once per pin. The distro's `u-boot-tools` lacks `fdt_add_pubkey`, and these match the U-Boot that checks the signatures.
3. Plug in the PLUTO; it shows up as USB network `192.168.2.1`. Set `PLUTO_HOST` in `.env` if yours differs.
4. Let your user reach the PLUTO's DFU mode (needed by `ram` and recovery). `GROUP` matters for SSH/headless sessions, because `uaccess` only covers whoever is at the local display:
   ```
   echo 'SUBSYSTEM=="usb", ATTRS{idVendor}=="0456", ATTRS{idProduct}=="b67[34]", MODE="0660", GROUP="plugdev", TAG+="uaccess"' | sudo tee /etc/udev/rules.d/53-adi-plutosdr-usb.rules
   sudo udevadm control --reload && sudo udevadm trigger -s usb
   ```
5. The power micro-USB carries an FT230X USB-UART: the PLUTO's serial console, `/dev/ttyUSB0` at 115200 (set `PLUTO_CONSOLE` if yours differs; your user needs the `dialout` group). It shows U-Boot and the kernel boot, which SSH can't.
6. `just pluto ssh-key` installs your SSH public key on the device (it asks once for the password, `analog`). The key is kept in the PLUTO's persistent `mtd2` partition, so it survives reflashing, and every other recipe then runs without a password.

## The loop: HDL change → hardware

```
just test-hdl <block>     # simulate the block first (cocotb, bit-exact vs the dsplib model)
just pluto build <design> # Vivado → build/pluto/<design>/system_top.{bit,bit.bin}; fails if timing is not met
just pluto load <design>  # reprogram the running PLUTO's FPGA (seconds; no reboot), then run `smoke`
just pluto sysid          # which design is running: version, Git commit, build time
```

- **`build`** builds `boards/pluto/<design>`, or `apps/<design>/pluto` when `<design>` names an app. For a block design it runs ADI's project flow, whose first run also packages ADI's IP library inside the submodule; after that, only the project rebuilds.
- **`load`** copies the bitstream to the device and runs [`fpga_load.sh`](fpga_load.sh) there.
  - First it unbinds every driver that touches the fabric. That includes `ad9361`, because the PS SPI and reset GPIO that reach the radio are routed through the PL.
  - Then it reprograms the FPGA through the kernel's FPGA manager and rebinds everything. Rebinding resets the AD9361, re-initializes it and retunes its LVDS interface against the new bitstream.
  - Devices that the new design has no block for stay without a driver, which would otherwise take a bus error in the kernel. The script reads each device's first register to find out.
  - The result is lost on power cycle, when the flashed firmware's bitstream comes back.
  - It also resets the XADC, so `xadc`'s `vrefp` and `voltage8` read 0 until the next boot. The other channels keep working.
- **`util`** (`just pluto util <app>`) writes the last build's resource use into the app's README, with [`boards/util.py`](../util.py).
- **`sysid`** reads the [system ID registers](../../hdl/axi/axil_sysid/README.md) at `0x45000000`. ADI's design has none.
- **`smoke`** (also run on its own) checks that the FPGA manager reports `operating`, the AD9361 IIO devices are probed, and a 16k-sample RX capture over DMA returns live samples.

The kernel has no device-tree overlay support, so `load` suits designs that keep ADI's register map, or that reach new registers through `devmem` or UIO. A design that adds kernel drivers needs a firmware image with its device tree: put the changes in `devicetree.dtsi` next to its `build.tcl` or `system_project.tcl` ([example](../../apps/pluto_modem/pluto/devicetree.dtsi)), then use `fw` and `ram`.

## Firmware images

```
just pluto fw <design>    # Yocto OS + <design>'s bitstream → build/pluto/<design>/fw/pluto{,-stock}.{frm,dfu}
just pluto ram <design>   # boot that image from RAM over DFU: not flashed, a power cycle returns to flash
just pluto flash <file>   # write a .frm to the Linux partition (mtd3) and reboot into it
```

The PLUTO keeps its whole OS in one [FIT image](pluto.its) in the 30 MB `qspi-linux` partition (`mtd3`): kernel, device tree, root filesystem (an initramfs) and bitstream. `fw` builds the OS with Yocto (`kas-container build os/kas.yml`, incremental after the first run), then packs it with the design's bitstream outside the container, where the signing key lives. It builds two images:

- `pluto.frm/.dfu`: for the U-Boot that `just pluto boot` builds. Every part is hashed, and the configuration is signed with the dev key when it exists.
- `pluto-stock.frm/.dfu`: the same contents for ADI's stock U-Boot, which looks for `config@8` and edits the device tree in place before checking hashes, so this one has no device-tree hash and no signature.

`ram` asks the running PLUTO which U-Boot booted it (`uboot=` on the kernel command line) and sends the matching image; pass it as the second argument when the device is already in DFU mode (`just pluto ram base stock`, or `dsplib`).

### The OS layer (`os/meta-dsplib-pluto`)

Yocto scarthgap (5.0 LTS) with poky and meta-openembedded, pinned in [`os/kas.yml`](os/kas.yml):

- **Kernel** (`linux-adi`) and **U-Boot** (`u-boot-adi`) build from the submodule's pinned checkouts with ADI's `zynq_pluto_defconfig` plus our `.cfg` fragments and patches in `files/`.
- **Userland**: ADI's PLUTO scripts (USB gadget and networking, `device_reboot`, `update_frm.sh`, persistent SSH keys) installed from the pinned `br2-external` and run by sysvinit, plus libiio/iiod, dropbear and mtd-utils.
  They need what ADI's Buildroot gives them, so the image adds busybox's full-option applets and `sha512sum` (`recipes-core/busybox`), and U-Boot's own `fw_printenv`/`fw_setenv` (built in `u-boot-adi`) instead of libubootenv's, which exits 0 on a missing variable and breaks the scripts' `fw_printenv -n X || default`.
  Not ported yet: ADI's web page (`/www`, busybox `httpd`) and USB mass-storage drive (`S45msd`, `config.txt`); S41network reports `FAIL` for the missing `httpd`.
- **Add a package**: append it to `IMAGE_INSTALL` in `recipes-core/images/dsplib-pluto-image.bb` (or, for a quick try, `CORE_IMAGE_EXTRA_INSTALL` in `os/kas.yml`'s `local_conf_header`).
- **Add a layer**: add a repo entry under `repos:` in `os/kas.yml` (pinned to a commit). A design- or app-specific layer can live in its design directory and be added the same way.
- **Kernel options**: a `.cfg` fragment in `recipes-kernel/linux/files/`, added to `SRC_URI` in `linux-adi_6.12.bb`. `dsplib.cfg` already adds dma-buf heaps and udmabuf for custom DMA next to ADI's UIO and 256 MB CMA.
- To work on a recipe interactively: `KAS_WORK_DIR=build/pluto/yocto kas-container shell boards/pluto/os/kas.yml`.

## Boot chain and verified boot

```
just pluto keys           # once: dev RSA key pair in ~/.local/share/dsplib/pluto-keys (KEYS_DIR), never overwritten
just pluto release        # ADI's v0.40 release, sha256-checked → build/pluto/release-v0.40/ (its FSBL; recovery images)
just pluto boot <design> [fsbl]  # FSBL (ours from boot/fsbl, or one taken from a boot image) + U-Boot with the public key → build/pluto/boot/
just pluto backup         # copy the whole QSPI flash and U-Boot env to ~/.local/share/dsplib/pluto-backup/<time>/
just pluto uboot-ram      # run that U-Boot from RAM, stopped at its prompt; drive it with `just pluto console`
just pluto flash-boot <design>  # write mtd0 (boot), mtd1 (env), mtd3 (signed firmware) and reset into them
```

The Zynq BootROM loads the FSBL from `mtd0`; the FSBL sets up the PS and DDR and starts U-Boot; U-Boot loads the FIT image from `mtd3`, checks it and boots Linux. Our U-Boot (ADI's at the same pin, plus [`verified-boot.cfg`](os/meta-dsplib-pluto/recipes-bsp/u-boot/files/verified-boot.cfg) and [one patch](os/meta-dsplib-pluto/recipes-bsp/u-boot/files/0001-pluto-fit-verified-boot.patch)):

- checks the FIT configuration's RSA-2048/SHA-256 signature against the public key `boot` writes into its device tree, and refuses any image that isn't signed by it (ADI's official images included);
- applies ADI's per-board device-tree fixups (AD936x reference clock, 1r1t/2r2t mode) after that check, on bootm's copy of the device tree;
- by default starts both CPU cores (`maxcpus=2`; `max_cpus` does nothing) and runs the AD9363 as an AD9364 (`attr_name=compatible`, `attr_val=ad9364`), which lifts the driver's 20 MHz `rf_bandwidth` limit. A PLUTO whose U-Boot was built before 2026-12-23 needs these set with `fw_setenv`;
- uses its own env version, so on first boot it replaces any saved ADI env with its own defaults (writes `mtd1`), as `flash-boot` does every time.
  Settings saved in that env are lost with it: set them again with `fw_setenv`. Ours is `usb_ethernet_mode=ncm` (the default is RNDIS).

The FSBL is Xilinx's Zynq FSBL from Vitis 2025.1, copied into `boot/fsbl/` to edit freely. `boot` builds it with `FSBL_DEBUG_INFO`, so it reports each boot stage on the console. The first run generates the BSP from the design's XSA (about a minute); after that an FSBL edit rebuilds in about 30 s. Delete `build/pluto/boot/ws` after changing the PS configuration.

Test the boot chain before flashing it: `uboot-ram` stops the running U-Boot at its prompt (`device_reboot break`), loads ours into RAM over DFU and starts it, so `just pluto console --send 'run ramboot_verbose' --until ...` and `just pluto ram` exercise it with nothing flashed except the env.

Our FSBL hasn't run on hardware yet (that needs JTAG), so the boot image flashed so far uses the FSBL from ADI's release: `just pluto release && just pluto boot base build/pluto/release-v0.40/boot.dfu`. That rebuild is byte-identical to the flashed `mtd0`.

Keys: the private key never enters the repo, `build/` or the Yocto container. Losing it means the next boot image has to go in over DFU from the old U-Boot (still possible: verified boot covers the Linux image, not DFU), or over JTAG.

This proves the signed chain works; it doesn't lock the device yet. Anyone with USB (DFU), the console (U-Boot prompt) or a root shell (`fw_setenv`) can still replace the boot image or change how U-Boot boots. Closing those (env allowlist, no console interrupt, signed updates) comes next, followed by AES-encrypted boot and bitstream with a BBRAM key, and eFUSE-based BootROM authentication.

## Recovery

`flash` only writes the Linux partition (`mtd3`); U-Boot (`mtd0`) is never touched. If an image doesn't boot (or isn't signed by the key our U-Boot holds), U-Boot falls back to DFU mode by itself. You can also force DFU mode: hold the button while plugging in USB. Then restore a known-good image (`pluto.dfu` for our U-Boot, an ADI release's for stock):

```
dfu-util -d 0456:b673,0456:b674 -a firmware.dfu -D pluto.dfu && dfu-util -d 0456:b673,0456:b674 -a firmware.dfu -e
```

To go back to ADI's boot chain, write the release's (`just pluto release`) `boot.dfu` and `uboot-env.dfu` the same way (`-a boot.dfu`, `-a uboot-env.dfu`), then its `pluto.dfu`.

A wedged runtime `load` (device stops answering SSH) needs only a power cycle, because nothing was written to flash.

**A boot image that doesn't start** (bad FSBL or U-Boot in `mtd0`) leaves no DFU: the only way back is JTAG. The PLUTO's JTAG header P1 is not fitted (Samtec FTSH-105-01, 1.27 mm 2x5); its pinout, from ADI's [Rev D schematic](./plutosdr_schematic_revd_0.1.pdf):

| Pin | Signal | Pin | Signal |
|---|---|---|---|
| 1 | UART RX (into the Zynq) | 2 | TMS |
| 3 | UART TX | 4 | TCK |
| 5 | MIO5: short to pin 7 for JTAG boot | 6 | TDO |
| 7 | GND | 8 | TDI |
| 9 | GND | 10 | 1.8 V (reference) |

All of these are **1.8 V**: the adapter's I/O must run at 1.8 V (or follow pin 10). A 3.3 V adapter can damage the Zynq. Pins 1/3 are the same UART as the power-port console, so leave them unconnected when that's in use.
