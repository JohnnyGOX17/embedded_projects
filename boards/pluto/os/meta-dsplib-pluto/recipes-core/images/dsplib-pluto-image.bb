SUMMARY = "dsp-lib PLUTO initramfs: ADI's PLUTO userland, libiio/iiod, dropbear"
LICENSE = "MIT"

inherit core-image extrausers

IMAGE_INSTALL = "packagegroup-core-boot pluto-userland ${CORE_IMAGE_EXTRA_INSTALL}"
# allow-root-login: without it poky adds dropbear -w, refusing root (the only account, as on ADI's firmware)
IMAGE_FEATURES += "ssh-server-dropbear allow-root-login"
IMAGE_LINGUAS = ""

# Same root password as ADI's stock firmware; `just pluto ssh-key` keys persist in mtd2 and are restored by S21misc
EXTRA_USERS_PARAMS = "usermod -p '\$6\$dsplibpluto\$tpN3jUdTdWHZ14xbx9stMt.nvl9eNA7irgzb9JEfDtKKhajz06B3z/evIttyBL9ix4pUzTrbsTEhN4gjVKvB0/' root;"

ROOTFS_POSTPROCESS_COMMAND += "pluto_rootfs"
pluto_rootfs() {
    # what ADI's post-build.sh adds: persistent mtd2 (keys, settings) and debugfs (device_reboot uses zynq_rst)
    printf 'mtd2\t/mnt/jffs2\tjffs2\trw,noatime\t0\t0\ndebugfs\t/sys/kernel/debug\tdebugfs\tdefaults\t0\t0\n' >> ${IMAGE_ROOTFS}${sysconfdir}/fstab
    # the kernel's firmware loader (FPGA manager bitstreams: `just pluto load`) reads from here
    install -d ${IMAGE_ROOTFS}${nonarch_base_libdir}/firmware
    # ADI's S40network/S41network own usb0 and USB-Ethernet; poky's default would also run DHCP on eth0
    printf 'auto lo\niface lo inet loopback\n' > ${IMAGE_ROOTFS}${sysconfdir}/network/interfaces
    printf 'device-fw dsplib-%s\nyocto %s\n' "${DATETIME}" "${DISTRO_VERSION}" > ${IMAGE_ROOTFS}/opt/VERSIONS
}
pluto_rootfs[vardepsexclude] += "DATETIME"
