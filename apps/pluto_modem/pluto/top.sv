// ADALM PLUTO (Rev. C/D) top level: Zynq PS, the register bus, the AD9361 radio and the header pins.
//
// NOTE: this is a much simplified shell of ADI's stock v0.40 example (hdl/projects/pluto), to leave room for our DSP. It
// is RTL instead of a block design, and radio.sv leaves out what our modem doesn't use, listed there; for a second
// channel or rates below 2.083 MSPS through FPGA filters, see boards/pluto/base. What is left keeps ADI's register
// addresses and interrupts, so their kernel drivers fit. The system ID is new.
`include "axi_assign.svh"
`include "build_info.svh"  // generated for each build by scripts/vivado/build_info.tcl

// A 64-bit AXI3 HP port. AXI3's WID has no place in axi4_if, so managers must use ID 0 only.
`define PS7_HP_PORTS(n, bus) \
    .S_AXI_HP``n``_ACLK(clk), \
    .S_AXI_HP``n``_AWADDR(bus.awaddr), \
    .S_AXI_HP``n``_AWLEN(bus.awlen[3:0]), \
    .S_AXI_HP``n``_AWSIZE(bus.awsize), \
    .S_AXI_HP``n``_AWBURST(bus.awburst), \
    .S_AXI_HP``n``_AWCACHE(bus.awcache), \
    .S_AXI_HP``n``_AWPROT(bus.awprot), \
    .S_AXI_HP``n``_AWVALID(bus.awvalid), \
    .S_AXI_HP``n``_AWREADY(bus.awready), \
    .S_AXI_HP``n``_WDATA(bus.wdata), \
    .S_AXI_HP``n``_WSTRB(bus.wstrb), \
    .S_AXI_HP``n``_WLAST(bus.wlast), \
    .S_AXI_HP``n``_WVALID(bus.wvalid), \
    .S_AXI_HP``n``_WREADY(bus.wready), \
    .S_AXI_HP``n``_BRESP(bus.bresp), \
    .S_AXI_HP``n``_BVALID(bus.bvalid), \
    .S_AXI_HP``n``_BREADY(bus.bready), \
    .S_AXI_HP``n``_ARADDR(bus.araddr), \
    .S_AXI_HP``n``_ARLEN(bus.arlen[3:0]), \
    .S_AXI_HP``n``_ARSIZE(bus.arsize), \
    .S_AXI_HP``n``_ARBURST(bus.arburst), \
    .S_AXI_HP``n``_ARCACHE(bus.arcache), \
    .S_AXI_HP``n``_ARPROT(bus.arprot), \
    .S_AXI_HP``n``_ARVALID(bus.arvalid), \
    .S_AXI_HP``n``_ARREADY(bus.arready), \
    .S_AXI_HP``n``_RDATA(bus.rdata), \
    .S_AXI_HP``n``_RRESP(bus.rresp), \
    .S_AXI_HP``n``_RLAST(bus.rlast), \
    .S_AXI_HP``n``_RVALID(bus.rvalid), \
    .S_AXI_HP``n``_RREADY(bus.rready), \
    .S_AXI_HP``n``_AWID('0), .S_AXI_HP``n``_WID('0), .S_AXI_HP``n``_ARID('0), \
    .S_AXI_HP``n``_AWLOCK('0), .S_AXI_HP``n``_ARLOCK('0), \
    .S_AXI_HP``n``_AWQOS('0), .S_AXI_HP``n``_ARQOS('0), \
    .S_AXI_HP``n``_RDISSUECAP1_EN(1'b0), .S_AXI_HP``n``_WRISSUECAP1_EN(1'b0)

module top (
    // PS pins, placed by the PS7 IP
    inout wire [31:0] mio,
    inout wire ps_clk, ps_porb, ps_srstb,
    inout wire [14:0] ddr_addr,
    inout wire [2:0] ddr_ba,
    inout wire [15:0] ddr_dq,
    inout wire [1:0] ddr_dm, ddr_dqs_p, ddr_dqs_n,
    inout wire ddr_ck_p, ddr_ck_n, ddr_cke, ddr_cs_n, ddr_ras_n, ddr_cas_n, ddr_we_n, ddr_odt, ddr_reset_n,
    inout wire ddr_vrn, ddr_vrp,

    // AD9361
    input logic rx_clk_in,
    input logic rx_frame_in,
    input logic [11:0] rx_data_in,
    output logic tx_clk_out,
    output logic tx_frame_out,
    output logic [11:0] tx_data_out,
    output logic enable,
    output logic txnrx,
    inout wire gpio_resetb,
    inout wire gpio_en_agc,
    inout wire [3:0] gpio_ctl,
    inout wire [7:0] gpio_status,
    output logic spi_csn,
    output logic spi_clk,
    output logic spi_mosi,
    input logic spi_miso,

    // PL_GPIO header pins: SPI and I2C, or the TDD signals of ADI's Phaser on 0-2
    output logic pl_gpio0,
    input logic pl_gpio1,
    inout wire pl_gpio2,
    inout wire pl_gpio3,
    inout wire pl_gpio4
);

    logic clk, clk_200m, fclk_rstn, rst;

    // Linux pulses FCLK_RESET0_N around an FPGA load; the initial value gives the same reset after a load over JTAG
    (* ASYNC_REG = "TRUE" *) logic [15:0] rst_sr = '1;
    always_ff @(posedge clk or negedge fclk_rstn)
        if (!fclk_rstn) rst_sr <= '1;
        else rst_sr <= {rst_sr[14:0], 1'b0};
    assign rst = rst_sr[15];

    // Register bus: GP0 (AXI3) -> AXI4-Lite -> one 64 KiB window per block
    typedef enum int {
        PL_I2C,
        SYSID,
        AD9361,
        RX_DMA,
        TX_DMA,
        PL_SPI,
        TDD,
        N_REGS
    } reg_t;
    localparam logic [31:0] BASE[N_REGS] = '{
        PL_I2C: 32'h4160_0000,
        SYSID:  32'h4500_0000,
        AD9361: 32'h7902_0000,
        RX_DMA: 32'h7C40_0000,
        TX_DMA: 32'h7C42_0000,
        PL_SPI: 32'h7C43_0000,
        TDD:    32'h7C44_0000
    };

    axi4_if #(.ADDR_W(32), .DATA_W(32), .ID_W(12)) gp0 ();
    axil_if ctrl ();
    axil_if regs[N_REGS] ();
    assign {gp0.awlen[7:4], gp0.arlen[7:4]} = '0;

    axi4_to_axil u_bridge (.clk, .rst, .s_axi(gp0), .m_axil(ctrl));
    axil_decode #(.N(N_REGS), .BASE(BASE)) u_decode (.clk, .rst, .s_axil(ctrl), .m_axil(regs));

    axil_sysid #(
        .DESIGN_ID("MDEM"),
        .VERSION(`BUILD_INFO_VERSION),
        .GIT_HASH(`BUILD_INFO_GIT_HASH),
        .GIT_DIRTY(`BUILD_INFO_GIT_DIRTY),
        .GIT_DATE(`BUILD_INFO_GIT_DATE),
        .GIT_TIME(`BUILD_INFO_GIT_TIME),
        .BUILD_DATE(`BUILD_INFO_BUILD_DATE),
        .BUILD_TIME(`BUILD_INFO_BUILD_TIME)
    ) u_sysid (.clk, .rst, .s_axil(regs[SYSID]));

    // Radio
    axi4_if #(.ADDR_W(29), .DATA_W(64)) hp1 (), hp2 ();
    logic [17:0] gpio_i, gpio_o, gpio_t;
    logic rx_dma_irq, tx_dma_irq, tdd_sync, tdd_out;

    radio u_radio (
        .clk, .rst, .clk_200m,
        .s_ad9361(regs[AD9361]), .s_rx_dma(regs[RX_DMA]), .s_tx_dma(regs[TX_DMA]), .s_tdd(regs[TDD]),
        .m_rx(hp1), .m_tx(hp2), .rx_dma_irq, .tx_dma_irq,
        .rx_clk_in, .rx_frame_in, .rx_data_in, .tx_clk_out, .tx_frame_out, .tx_data_out, .enable, .txnrx,
        .up_enable(gpio_o[15]), .up_txnrx(gpio_o[16]),
        .tdd_sync, .tdd_out
    );

    // Header pins
    logic i2c_irq, sda_i, sda_o, sda_t, scl_i, scl_o, scl_t;
    logic spi_irq, pl_spi_clk, pl_spi_mosi;
    logic phaser;  // PS GPIO: Phaser's signals on pins 0-2 instead of SPI
    assign phaser = gpio_o[14];

    pl_i2c u_pl_i2c (
        .s_axi_aclk(clk), .s_axi_aresetn(!rst), `AXIL_PORTS(s_axi, regs[PL_I2C], 9),
        .iic2intc_irpt(i2c_irq), .gpo(),
        .sda_i, .sda_o, .sda_t, .scl_i, .scl_o, .scl_t
    );
    ad_iobuf #(.DATA_WIDTH(2)) u_i2c_io (
        .dio_t({scl_t, sda_t}), .dio_i({scl_o, sda_o}), .dio_o({scl_i, sda_i}), .dio_p({pl_gpio4, pl_gpio3})
    );

    pl_spi u_pl_spi (
        .s_axi_aclk(clk), .s_axi_aresetn(!rst), `AXIL_PORTS(s_axi, regs[PL_SPI], 7),
        .ext_spi_clk(clk), .ip2intc_irpt(spi_irq),
        .sck_i(1'b0), .sck_o(pl_spi_clk), .sck_t(),
        .ss_i(1'b1), .ss_o(), .ss_t(),
        .io0_i(1'b0), .io0_o(pl_spi_mosi), .io0_t(),
        .io1_i(pl_gpio1 && !phaser), .io1_o(), .io1_t()
    );
    assign pl_gpio0 = phaser ? tdd_out : pl_spi_mosi;
    assign tdd_sync = pl_gpio1 && phaser;
    ad_iobuf #(.DATA_WIDTH(1)) u_gpio2_io (.dio_t(phaser), .dio_i(pl_spi_clk), .dio_o(gpio_i[17]), .dio_p(pl_gpio2));

    // AD9361 control and status on PS GPIO
    ad_iobuf #(.DATA_WIDTH(14)) u_gpio_io (
        .dio_t(gpio_t[13:0]), .dio_i(gpio_o[13:0]), .dio_o(gpio_i[13:0]),
        .dio_p({gpio_resetb, gpio_en_agc, gpio_ctl, gpio_status})
    );
    assign gpio_i[16:14] = gpio_o[16:14];

    sys_ps7 u_ps7 (
        .MIO(mio), .PS_CLK(ps_clk), .PS_PORB(ps_porb), .PS_SRSTB(ps_srstb),
        .DDR_Addr(ddr_addr), .DDR_BankAddr(ddr_ba), .DDR_DQ(ddr_dq), .DDR_DM(ddr_dm),
        .DDR_DQS(ddr_dqs_p), .DDR_DQS_n(ddr_dqs_n), .DDR_Clk(ddr_ck_p), .DDR_Clk_n(ddr_ck_n), .DDR_CKE(ddr_cke),
        .DDR_CS_n(ddr_cs_n), .DDR_RAS_n(ddr_ras_n), .DDR_CAS_n(ddr_cas_n), .DDR_WEB(ddr_we_n), .DDR_ODT(ddr_odt),
        .DDR_DRSTB(ddr_reset_n), .DDR_VRN(ddr_vrn), .DDR_VRP(ddr_vrp),

        .FCLK_CLK0(clk), .FCLK_CLK1(clk_200m), .FCLK_RESET0_N(fclk_rstn),
        .IRQ_F2P({i2c_irq, 1'b0, rx_dma_irq, tx_dma_irq, spi_irq, 11'b0}),
        .GPIO_I(gpio_i), .GPIO_O(gpio_o), .GPIO_T(gpio_t),
        .USB0_VBUS_PWRFAULT(1'b0), .USB0_VBUS_PWRSELECT(), .USB0_PORT_INDCTL(),

        // AD9361 SPI
        .SPI0_SCLK_I(1'b0), .SPI0_SCLK_O(spi_clk), .SPI0_SCLK_T(),
        .SPI0_MOSI_I(1'b0), .SPI0_MOSI_O(spi_mosi), .SPI0_MOSI_T(),
        .SPI0_MISO_I(spi_miso), .SPI0_MISO_O(), .SPI0_MISO_T(),
        .SPI0_SS_I(1'b1), .SPI0_SS_O(spi_csn), .SPI0_SS1_O(), .SPI0_SS2_O(), .SPI0_SS_T(),

        .M_AXI_GP0_ACLK(clk),
        .M_AXI_GP0_AWID(gp0.awid), .M_AXI_GP0_AWADDR(gp0.awaddr), .M_AXI_GP0_AWLEN(gp0.awlen[3:0]),
        .M_AXI_GP0_AWSIZE(gp0.awsize), .M_AXI_GP0_AWBURST(gp0.awburst), .M_AXI_GP0_AWLOCK(),
        .M_AXI_GP0_AWCACHE(gp0.awcache), .M_AXI_GP0_AWPROT(gp0.awprot), .M_AXI_GP0_AWQOS(gp0.awqos),
        .M_AXI_GP0_AWVALID(gp0.awvalid), .M_AXI_GP0_AWREADY(gp0.awready),
        .M_AXI_GP0_WID(), .M_AXI_GP0_WDATA(gp0.wdata), .M_AXI_GP0_WSTRB(gp0.wstrb), .M_AXI_GP0_WLAST(gp0.wlast),
        .M_AXI_GP0_WVALID(gp0.wvalid), .M_AXI_GP0_WREADY(gp0.wready),
        .M_AXI_GP0_BID(gp0.bid), .M_AXI_GP0_BRESP(gp0.bresp), .M_AXI_GP0_BVALID(gp0.bvalid),
        .M_AXI_GP0_BREADY(gp0.bready),
        .M_AXI_GP0_ARID(gp0.arid), .M_AXI_GP0_ARADDR(gp0.araddr), .M_AXI_GP0_ARLEN(gp0.arlen[3:0]),
        .M_AXI_GP0_ARSIZE(gp0.arsize), .M_AXI_GP0_ARBURST(gp0.arburst), .M_AXI_GP0_ARLOCK(),
        .M_AXI_GP0_ARCACHE(gp0.arcache), .M_AXI_GP0_ARPROT(gp0.arprot), .M_AXI_GP0_ARQOS(gp0.arqos),
        .M_AXI_GP0_ARVALID(gp0.arvalid), .M_AXI_GP0_ARREADY(gp0.arready),
        .M_AXI_GP0_RID(gp0.rid), .M_AXI_GP0_RDATA(gp0.rdata), .M_AXI_GP0_RRESP(gp0.rresp),
        .M_AXI_GP0_RLAST(gp0.rlast), .M_AXI_GP0_RVALID(gp0.rvalid), .M_AXI_GP0_RREADY(gp0.rready),

        `PS7_HP_PORTS(1, hp1),
        `PS7_HP_PORTS(2, hp2)
    );

endmodule
