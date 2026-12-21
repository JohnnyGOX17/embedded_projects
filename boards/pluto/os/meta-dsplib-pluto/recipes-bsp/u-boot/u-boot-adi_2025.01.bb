SUMMARY = "ADI U-Boot for the ADALM PLUTO, at the commit plutosdr-fw v0.40 pins"
SECTION = "bootloaders"
LICENSE = "GPL-2.0-or-later"
LIC_FILES_CHKSUM = "file://Licenses/README;md5=2ca5f2c35c8cc335f0a19756634782f1"

require recipes-bsp/u-boot/u-boot.inc

SRC_URI = "git://${PLUTOSDR_FW}/u-boot;protocol=file;nobranch=1 \
           file://0001-pluto-fit-verified-boot.patch \
           file://verified-boot.cfg"
SRCREV = "b234cb3ae435f30c7d85ab589193fc9b93c7586d"
PV = "2025.01+git"
S = "${WORKDIR}/git"
B = "${WORKDIR}/build"
do_configure[cleandirs] = "${B}"
PROVIDES += "u-boot"
COMPATIBLE_MACHINE = "pluto"

DEPENDS += "flex-native bison-native bc-native dtc-native python3-setuptools-native python3-pyelftools-native"
inherit pkgconfig

# `just pluto boot` adds the FIT public key to u-boot.dtb, then appends it to u-boot-nodtb.bin
do_deploy:append() {
    install -m 644 ${B}/u-boot-nodtb.bin ${B}/u-boot.dtb ${DEPLOYDIR}/
}

# U-Boot's own fw_printenv/fw_setenv, as on ADI's firmware: unlike libubootenv's, it fails on a missing variable,
# which ADI's init scripts rely on (`fw_printenv -n ipaddr || echo 192.168.2.1`)
do_compile:append() {
    # STRIP=true: Yocto strips it into the -dbg package itself
    oe_runmake -C ${S} O=${B} CC="${CC} ${CFLAGS} ${LDFLAGS}" STRIP=true envtools
}
do_install:append() {
    install -D -m 755 ${B}/tools/env/fw_printenv ${D}${base_sbindir}/fw_printenv
    ln -sf fw_printenv ${D}${base_sbindir}/fw_setenv
}
PACKAGES =+ "${PN}-fw-utils"
FILES:${PN}-fw-utils = "${base_sbindir}/fw_printenv ${base_sbindir}/fw_setenv"
RCONFLICTS:${PN}-fw-utils = "libubootenv-bin"
