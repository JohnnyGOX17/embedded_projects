SUMMARY = "ADI Linux kernel for the ADALM PLUTO, at the commit plutosdr-fw v0.40 pins"
LICENSE = "GPL-2.0-only"
LIC_FILES_CHKSUM = "file://COPYING;md5=6bc538ed5bd9a7fc9398086aedcd7e46"

inherit kernel

SRC_URI = "git://${PLUTOSDR_FW}/linux;protocol=file;nobranch=1 \
           file://dsplib.cfg"
SRCREV = "bf1d49f17fa9e15bc40be2615ef67cdf023f660a"
LINUX_VERSION = "6.12.77"
PV = "${LINUX_VERSION}+git"
S = "${WORKDIR}/git"
COMPATIBLE_MACHINE = "pluto"

# ADI's defconfig plus our fragments; kernel.bbclass then runs olddefconfig on the result
KBUILD_DEFCONFIG = "zynq_pluto_defconfig"
do_configure:prepend() {
    cp ${S}/arch/${ARCH}/configs/${KBUILD_DEFCONFIG} ${B}/.config
    ${S}/scripts/kconfig/merge_config.sh -m -O ${B} ${B}/.config ${WORKDIR}/*.cfg
}
