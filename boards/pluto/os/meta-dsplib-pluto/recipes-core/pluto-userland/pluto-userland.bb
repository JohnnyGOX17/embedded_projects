SUMMARY = "ADI's PLUTO init scripts and tools: USB gadget, network/DHCP, DFU reboot, flash update, persistent keys"
LICENSE = "GPL-3.0-only"
LIC_FILES_CHKSUM = "file://LICENSE;md5=1ebbd3e34237af26da5dc08a4e440464"

SRC_URI = "git://${PLUTOSDR_FW}/br2-external;protocol=file;nobranch=1"
SRCREV = "46fb2fa54870cbddd0e5a6a26548c410723b0815"
S = "${WORKDIR}/git"
# scripts only: don't run br2-external's own Makefile
do_configure[noexec] = "1"
do_compile[noexec] = "1"

# Installed the way ADI's board/adi/pluto/post-build.sh does, minus the mass-storage drive (S45msd), web page and WLAN.
# They go in rcS.d (after udev and mountall) so they run before rc5.d's dropbear (S21misc restores its host keys and authorized_keys from mtd2).
RC_SCRIPTS = "S15watchdog S20urandom S21misc S23udc S40network S41network S98autostart"
do_install() {
    b=${S}/board/adi/pluto
    install -d ${D}${sysconfdir}/init.d ${D}${sysconfdir}/rcS.d ${D}${sysconfdir}/dropbear ${D}/sbin ${D}${sbindir} \
        ${D}/mnt/jffs2 ${D}/mnt/msd ${D}/opt
    for s in ${RC_SCRIPTS}; do
        install -m 0755 $b/$s ${D}${sysconfdir}/init.d/
        ln -sf ../init.d/$s ${D}${sysconfdir}/rcS.d/$s
    done
    install -m 0644 $b/device_config $b/fw_env.config $b/rootfs_overlay/etc/udhcpd.conf ${D}${sysconfdir}/
    install -m 0755 $b/update_frm.sh $b/udc_handle_suspend.sh ${D}/sbin/
    install -m 0755 $b/device_reboot $b/device_passwd $b/device_persistent_keys $b/device_format_jffs2 ${D}${sbindir}/
    ln -sf device_reboot ${D}${sbindir}/pluto_reboot
}

FILES:${PN} = "/"
CONFFILES:${PN} = "${sysconfdir}/device_config ${sysconfdir}/fw_env.config ${sysconfdir}/udhcpd.conf"
RDEPENDS:${PN} = "busybox u-boot-adi-fw-utils libiio-iiod libiio-tests dropbear mtd-utils"
