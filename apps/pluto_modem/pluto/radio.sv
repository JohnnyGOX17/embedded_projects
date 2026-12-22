// AD9361 radio with DMA to and from the PS memory, wired like ADI's PLUTO design so their kernel drivers work as is:
//
//   RX: axi_ad9361 -> util_cpack2 -> axi_dmac -> m_rx
//   TX: m_tx -> axi_dmac -> util_upack2 -> axi_ad9361
//
// Left out: the second channel (1R1T only), the x8 FIRs, and axi_ad9361's DC filter, IQ correction and DDS tones.
//
// The sample side of everything runs on l_clk, the AD9361's data clock. axi_tdd can gate the start of both DMAs.
`include "axi_assign.svh"

// The memory side of an axi_dmac. The core drives the direction it doesn't use to idle.
`define DMAC_AXI_PORTS(pfx, bus) \
    .pfx``_aclk(clk), \
    .pfx``_aresetn(!rst), \
    .pfx``_awaddr(bus.awaddr), \
    .pfx``_awlen(bus.awlen[3:0]), \
    .pfx``_awsize(bus.awsize), \
    .pfx``_awburst(bus.awburst), \
    .pfx``_awprot(bus.awprot), \
    .pfx``_awcache(bus.awcache), \
    .pfx``_awvalid(bus.awvalid), \
    .pfx``_awready(bus.awready), \
    .pfx``_wdata(bus.wdata), \
    .pfx``_wstrb(bus.wstrb), \
    .pfx``_wlast(bus.wlast), \
    .pfx``_wvalid(bus.wvalid), \
    .pfx``_wready(bus.wready), \
    .pfx``_bresp(bus.bresp), \
    .pfx``_bvalid(bus.bvalid), \
    .pfx``_bready(bus.bready), \
    .pfx``_araddr(bus.araddr), \
    .pfx``_arlen(bus.arlen[3:0]), \
    .pfx``_arsize(bus.arsize), \
    .pfx``_arburst(bus.arburst), \
    .pfx``_arprot(bus.arprot), \
    .pfx``_arcache(bus.arcache), \
    .pfx``_arvalid(bus.arvalid), \
    .pfx``_arready(bus.arready), \
    .pfx``_rdata(bus.rdata), \
    .pfx``_rresp(bus.rresp), \
    .pfx``_rlast(bus.rlast), \
    .pfx``_rvalid(bus.rvalid), \
    .pfx``_rready(bus.rready)

module radio (
    input logic clk,       // register and memory buses, 100 MHz
    input logic rst,       // synchronous to clk, active-high
    input logic clk_200m,  // IDELAY reference

    axil_if.s s_ad9361,
    axil_if.s s_rx_dma,
    axil_if.s s_tx_dma,
    axil_if.s s_tdd,

    // PS memory: AXI3 (4-bit len), ID 0 only
    axi4_if.m m_rx,
    axi4_if.m m_tx,
    output logic rx_dma_irq,
    output logic tx_dma_irq,

    // AD9361 pins
    input logic rx_clk_in,
    input logic rx_frame_in,
    input logic [11:0] rx_data_in,
    output logic tx_clk_out,
    output logic tx_frame_out,
    output logic [11:0] tx_data_out,
    output logic enable,
    output logic txnrx,

    // AD9361 state control from PS GPIO, used while the core's own TDD control is off
    input logic up_enable,
    input logic up_txnrx,

    // axi_tdd: external frame trigger, and channel 0 out
    input logic tdd_sync,
    output logic tdd_out
);

    // l_clk domain. 0 = I, 1 = Q.
    logic l_clk, l_rst;
    logic [1:0] adc_enable, adc_valid, dac_enable, dac_valid;
    logic [15:0] adc_data[2], dac_data[2];
    logic adc_overflow, dac_underflow;
    logic [2:0] tdd_channel;
    assign tdd_out = tdd_channel[0];

    axi_ad9361 #(
        .FPGA_TECHNOLOGY(1),  // these four: 7 series, Zynq, speed grade -1, CLG package (adi_xilinx_device_info_enc.tcl)
        .FPGA_FAMILY(4),
        .SPEED_GRADE(10),
        .DEV_PACKAGE(14),
        .CMOS_OR_LVDS_N(1),
        .ADC_INIT_DELAY(21),
        .MODE_1R1T(1),
        .ADC_DCFILTER_DISABLE(1),  // the AD9361 corrects DC offset and quadrature itself
        .ADC_IQCORRECTION_DISABLE(1),
        .DAC_IQCORRECTION_DISABLE(1),
        .DAC_DDS_DISABLE(1)
    ) u_ad9361 (
        .rx_clk_in, .rx_frame_in, .rx_data_in,
        .tx_clk_out, .tx_frame_out, .tx_data_out,
        .enable, .txnrx, .up_enable, .up_txnrx,
        .delay_clk(clk_200m),
        .dac_sync_in(1'b0), .tdd_sync(1'b0), .gps_pps(1'b0),
        .l_clk, .clk(l_clk), .rst(l_rst),
        .adc_enable_i0(adc_enable[0]), .adc_valid_i0(adc_valid[0]), .adc_data_i0(adc_data[0]),
        .adc_enable_q0(adc_enable[1]), .adc_valid_q0(adc_valid[1]), .adc_data_q0(adc_data[1]),
        .adc_enable_i1(), .adc_valid_i1(), .adc_data_i1(),
        .adc_enable_q1(), .adc_valid_q1(), .adc_data_q1(),
        .adc_dovf(adc_overflow),
        .dac_enable_i0(dac_enable[0]), .dac_valid_i0(dac_valid[0]), .dac_data_i0(dac_data[0]),
        .dac_enable_q0(dac_enable[1]), .dac_valid_q0(dac_valid[1]), .dac_data_q0(dac_data[1]),
        .dac_enable_i1(), .dac_valid_i1(), .dac_data_i1('0),
        .dac_enable_q1(), .dac_valid_q1(), .dac_data_q1('0),
        .dac_dunf(dac_underflow),
        .up_adc_gpio_in('0), .up_adc_gpio_out(),
        .up_dac_gpio_in('0), .up_dac_gpio_out(),
        .s_axi_aclk(clk), .s_axi_aresetn(!rst), `AXIL_PORTS(s_axi, s_ad9361, 16)
    );

    axi_tdd #(
        .CHANNEL_COUNT(3),
        .DEFAULT_POLARITY(8'b110),  // idle high on the DMA sync channels, so they run freely with TDD off
        .SYNC_INTERNAL(0),
        .SYNC_EXTERNAL(1),
        .SYNC_EXTERNAL_CDC(1),
        .SYNC_COUNT_WIDTH(0)
    ) u_tdd (
        .clk(l_clk), .resetn(!l_rst), .sync_in(tdd_sync), .sync_out(), .tdd_channel,
        .s_axi_aclk(clk), .s_axi_aresetn(!rst), `AXIL_PORTS(s_axi, s_tdd, 10)
    );

    // RX
    logic rx_packed_valid, rx_packed_overflow;
    logic [31:0] rx_packed;

    util_cpack2 #(.NUM_OF_CHANNELS(2)) u_cpack (
        .clk(l_clk), .reset(l_rst),
        .enable_0(adc_enable[0]), .enable_1(adc_enable[1]),
        .fifo_wr_en(adc_valid[0]), .fifo_wr_overflow(adc_overflow),
        .fifo_wr_data_0(adc_data[0]), .fifo_wr_data_1(adc_data[1]),
        .packed_fifo_wr_en(rx_packed_valid), .packed_fifo_wr_data(rx_packed),
        .packed_fifo_wr_overflow(rx_packed_overflow)
    );

    axi_dmac #(
        .DMA_TYPE_SRC(2),  // sample FIFO -> AXI
        .DMA_DATA_WIDTH_SRC(32),
        .DMA_TYPE_DEST(0),
        .CYCLIC(0),
        .SYNC_TRANSFER_START(1),
        .ASYNC_CLK_DEST_REQ(0),  // memory and register sides share clk
        .DMA_AXI_PROTOCOL_DEST(1),  // AXI3
        .DMA_AXI_ADDR_WIDTH(29),
        .ALLOW_ASYM_MEM(1)
    ) u_rx_dma (
        .fifo_wr_clk(l_clk), .fifo_wr_en(rx_packed_valid), .fifo_wr_din(rx_packed),
        .fifo_wr_overflow(rx_packed_overflow), .sync(tdd_channel[1]), .irq(rx_dma_irq),
        `DMAC_AXI_PORTS(m_dest_axi, m_rx),
        .s_axi_aclk(clk), .s_axi_aresetn(!rst), `AXIL_PORTS(s_axi, s_rx_dma, 11)
    );
    assign {m_rx.awlen[7:4], m_rx.arlen[7:4]} = '0;

    // TX
    logic tx_packed_valid, tx_packed_ready;
    logic [31:0] tx_packed;

    axi_dmac #(
        .DMA_TYPE_SRC(0),  // AXI -> AXI-Stream
        .DMA_TYPE_DEST(1),
        .DMA_DATA_WIDTH_DEST(32),
        .CYCLIC(1),
        .SYNC_TRANSFER_START(1),
        .ASYNC_CLK_REQ_SRC(0),  // memory and register sides share clk
        .DMA_AXI_PROTOCOL_SRC(1),  // AXI3
        .DMA_AXI_ADDR_WIDTH(29),
        .ALLOW_ASYM_MEM(1)
    ) u_tx_dma (
        .m_axis_aclk(l_clk), .m_axis_valid(tx_packed_valid), .m_axis_ready(tx_packed_ready),
        .m_axis_data(tx_packed), .sync(tdd_channel[2]), .irq(tx_dma_irq),
        `DMAC_AXI_PORTS(m_src_axi, m_tx),
        .s_axi_aclk(clk), .s_axi_aresetn(!rst), `AXIL_PORTS(s_axi, s_tx_dma, 11)
    );
    assign {m_tx.awlen[7:4], m_tx.arlen[7:4]} = '0;

    util_upack2 #(.NUM_OF_CHANNELS(2)) u_upack (
        .clk(l_clk), .reset(l_rst),
        .enable_0(dac_enable[0]), .enable_1(dac_enable[1]),
        .s_axis_valid(tx_packed_valid), .s_axis_ready(tx_packed_ready), .s_axis_data(tx_packed),
        .fifo_rd_en(dac_valid[0]), .fifo_rd_underflow(dac_underflow),
        .fifo_rd_data_0(dac_data[0]), .fifo_rd_data_1(dac_data[1])
    );

endmodule
