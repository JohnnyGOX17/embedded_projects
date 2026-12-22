// AXI4-Lite register slice, fully registered: 1 cycle latency each way, 1 beat per cycle.
// One skid buffer per channel; widths come from the interfaces.
module axil_reg_slice (
    input logic clk,
    input logic rst,  // synchronous, active-high
    axil_if.s s_axil,
    axil_if.m m_axil
);

    if ({s_axil.ADDR_W, s_axil.DATA_W} != {m_axil.ADDR_W, m_axil.DATA_W})
        $error("axil_reg_slice: s_axil and m_axil widths differ");

    localparam int AW_W = $bits({s_axil.awaddr, s_axil.awprot});

    skid_buffer #(
        .WIDTH(AW_W)
    ) u_aw (
        .clk,
        .rst,
        .s_data ({s_axil.awaddr, s_axil.awprot}),
        .s_valid(s_axil.awvalid),
        .s_ready(s_axil.awready),
        .m_data ({m_axil.awaddr, m_axil.awprot}),
        .m_valid(m_axil.awvalid),
        .m_ready(m_axil.awready)
    );

    localparam int W_W = $bits({s_axil.wdata, s_axil.wstrb});

    skid_buffer #(
        .WIDTH(W_W)
    ) u_w (
        .clk,
        .rst,
        .s_data ({s_axil.wdata, s_axil.wstrb}),
        .s_valid(s_axil.wvalid),
        .s_ready(s_axil.wready),
        .m_data ({m_axil.wdata, m_axil.wstrb}),
        .m_valid(m_axil.wvalid),
        .m_ready(m_axil.wready)
    );

    localparam int B_W = $bits({m_axil.bresp});

    skid_buffer #(
        .WIDTH(B_W)
    ) u_b (
        .clk,
        .rst,
        .s_data ({m_axil.bresp}),
        .s_valid(m_axil.bvalid),
        .s_ready(m_axil.bready),
        .m_data ({s_axil.bresp}),
        .m_valid(s_axil.bvalid),
        .m_ready(s_axil.bready)
    );

    localparam int AR_W = $bits({s_axil.araddr, s_axil.arprot});

    skid_buffer #(
        .WIDTH(AR_W)
    ) u_ar (
        .clk,
        .rst,
        .s_data ({s_axil.araddr, s_axil.arprot}),
        .s_valid(s_axil.arvalid),
        .s_ready(s_axil.arready),
        .m_data ({m_axil.araddr, m_axil.arprot}),
        .m_valid(m_axil.arvalid),
        .m_ready(m_axil.arready)
    );

    localparam int R_W = $bits({m_axil.rdata, m_axil.rresp});

    skid_buffer #(
        .WIDTH(R_W)
    ) u_r (
        .clk,
        .rst,
        .s_data ({m_axil.rdata, m_axil.rresp}),
        .s_valid(m_axil.rvalid),
        .s_ready(m_axil.rready),
        .m_data ({s_axil.rdata, s_axil.rresp}),
        .m_valid(s_axil.rvalid),
        .m_ready(s_axil.rready)
    );

endmodule
