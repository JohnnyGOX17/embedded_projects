# AMD IP with no RTL source: the Zynq PS and the header-pin I2C/SPI controllers. Settings match ADI's v0.40 design
# (hdl/projects/pluto/system_bd.tcl), so the kernel and FSBL built for it work unchanged. Sourced by build.tcl.

proc ip {type name config} {
    create_ip -vendor xilinx.com -library ip -name $type -module_name $name
    set props {}
    foreach {k v} $config { lappend props CONFIG.$k $v }
    set_property -dict $props [get_ips $name]
}

ip processing_system7 sys_ps7 {
    PCW_PACKAGE_NAME                 clg225
    PCW_PRESET_BANK0_VOLTAGE         {LVCMOS 1.8V}
    PCW_PRESET_BANK1_VOLTAGE         {LVCMOS 1.8V}

    PCW_USE_M_AXI_GP0                1
    PCW_M_AXI_GP0_FREQMHZ            100
    PCW_USE_S_AXI_HP1                1
    PCW_S_AXI_HP1_FREQMHZ            100
    PCW_USE_S_AXI_HP2                1
    PCW_S_AXI_HP2_FREQMHZ            100
    PCW_FPGA0_PERIPHERAL_FREQMHZ     100.0
    PCW_FPGA1_PERIPHERAL_FREQMHZ     200.0
    PCW_EN_CLK1_PORT                 1
    PCW_USE_FABRIC_INTERRUPT         1
    PCW_IRQ_F2P_INTR                 1
    PCW_IRQ_F2P_MODE                 REVERSE
    PCW_NUM_F2P_INTR_INPUTS          16

    PCW_GPIO_MIO_GPIO_ENABLE         1
    PCW_GPIO_MIO_GPIO_IO             MIO
    PCW_GPIO_EMIO_GPIO_ENABLE        1
    PCW_GPIO_EMIO_GPIO_IO            18
    PCW_SPI0_PERIPHERAL_ENABLE       1
    PCW_SPI0_SPI0_IO                 EMIO
    PCW_UART1_PERIPHERAL_ENABLE      1
    PCW_UART1_UART1_IO               {MIO 12 .. 13}
    PCW_QSPI_PERIPHERAL_ENABLE       1
    PCW_QSPI_GRP_SINGLE_SS_ENABLE    1
    PCW_USB0_PERIPHERAL_ENABLE       1
    PCW_USB0_RESET_ENABLE            1
    PCW_USB0_RESET_IO                {MIO 52}
    PCW_SD0_PERIPHERAL_ENABLE        0
    PCW_TTC0_PERIPHERAL_ENABLE       0
    PCW_MIO_0_PULLUP                 enabled
    PCW_MIO_9_PULLUP                 enabled
    PCW_MIO_10_PULLUP                enabled
    PCW_MIO_11_PULLUP                enabled
    PCW_MIO_48_PULLUP                enabled
    PCW_MIO_49_PULLUP                disabled
    PCW_MIO_53_PULLUP                enabled

    PCW_UIPARAM_DDR_PARTNO           {MT41K256M16 RE-125}
    PCW_UIPARAM_DDR_BUS_WIDTH        {16 Bit}
    PCW_UIPARAM_DDR_USE_INTERNAL_VREF 0
    PCW_UIPARAM_DDR_TRAIN_WRITE_LEVEL 1
    PCW_UIPARAM_DDR_TRAIN_READ_GATE  1
    PCW_UIPARAM_DDR_TRAIN_DATA_EYE   1
    PCW_UIPARAM_DDR_DQS_TO_CLK_DELAY_0 0.048
    PCW_UIPARAM_DDR_DQS_TO_CLK_DELAY_1 0.050
    PCW_UIPARAM_DDR_BOARD_DELAY0     0.241
    PCW_UIPARAM_DDR_BOARD_DELAY1     0.240
}
# Synthesize it with the design: that takes no longer, and synthesis then sees the PS clocks
set_property generate_synth_checkpoint false [get_files sys_ps7.xci]

# On the PL_GPIO header pins
ip axi_iic      pl_i2c {AXI_ACLK_FREQ_MHZ 100.0}
ip axi_quad_spi pl_spi {C_USE_STARTUP 0 C_NUM_SS_BITS 1 C_SCK_RATIO 8}
