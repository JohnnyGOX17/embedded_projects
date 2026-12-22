// AXI4 register slice, fully registered: 1 cycle latency each way, 1 beat per cycle.
// One skid buffer per channel; widths come from the interfaces.
module axi4_reg_slice (
    input logic clk,
    input logic rst,  // synchronous, active-high
    axi4_if.s s_axi,
    axi4_if.m m_axi
);

    if ({s_axi.ADDR_W, s_axi.DATA_W, s_axi.ID_W, s_axi.USER_W} !=
        {m_axi.ADDR_W, m_axi.DATA_W, m_axi.ID_W, m_axi.USER_W})
        $error("axi4_reg_slice: s_axi and m_axi widths differ");

    localparam int AW_W = $bits(
        {
            s_axi.awid,
            s_axi.awaddr,
            s_axi.awlen,
            s_axi.awsize,
            s_axi.awburst,
            s_axi.awlock,
            s_axi.awcache,
            s_axi.awprot,
            s_axi.awqos,
            s_axi.awregion,
            s_axi.awuser
        }
    );

    skid_buffer #(
        .WIDTH(AW_W)
    ) u_aw (
        .clk,
        .rst,
        .s_data({
            s_axi.awid,
            s_axi.awaddr,
            s_axi.awlen,
            s_axi.awsize,
            s_axi.awburst,
            s_axi.awlock,
            s_axi.awcache,
            s_axi.awprot,
            s_axi.awqos,
            s_axi.awregion,
            s_axi.awuser
        }),
        .s_valid(s_axi.awvalid),
        .s_ready(s_axi.awready),
        .m_data({
            m_axi.awid,
            m_axi.awaddr,
            m_axi.awlen,
            m_axi.awsize,
            m_axi.awburst,
            m_axi.awlock,
            m_axi.awcache,
            m_axi.awprot,
            m_axi.awqos,
            m_axi.awregion,
            m_axi.awuser
        }),
        .m_valid(m_axi.awvalid),
        .m_ready(m_axi.awready)
    );

    localparam int W_W = $bits({s_axi.wdata, s_axi.wstrb, s_axi.wlast, s_axi.wuser});

    skid_buffer #(
        .WIDTH(W_W)
    ) u_w (
        .clk,
        .rst,
        .s_data ({s_axi.wdata, s_axi.wstrb, s_axi.wlast, s_axi.wuser}),
        .s_valid(s_axi.wvalid),
        .s_ready(s_axi.wready),
        .m_data ({m_axi.wdata, m_axi.wstrb, m_axi.wlast, m_axi.wuser}),
        .m_valid(m_axi.wvalid),
        .m_ready(m_axi.wready)
    );

    localparam int B_W = $bits({m_axi.bid, m_axi.bresp, m_axi.buser});

    skid_buffer #(
        .WIDTH(B_W)
    ) u_b (
        .clk,
        .rst,
        .s_data ({m_axi.bid, m_axi.bresp, m_axi.buser}),
        .s_valid(m_axi.bvalid),
        .s_ready(m_axi.bready),
        .m_data ({s_axi.bid, s_axi.bresp, s_axi.buser}),
        .m_valid(s_axi.bvalid),
        .m_ready(s_axi.bready)
    );

    localparam int AR_W = $bits(
        {
            s_axi.arid,
            s_axi.araddr,
            s_axi.arlen,
            s_axi.arsize,
            s_axi.arburst,
            s_axi.arlock,
            s_axi.arcache,
            s_axi.arprot,
            s_axi.arqos,
            s_axi.arregion,
            s_axi.aruser
        }
    );

    skid_buffer #(
        .WIDTH(AR_W)
    ) u_ar (
        .clk,
        .rst,
        .s_data({
            s_axi.arid,
            s_axi.araddr,
            s_axi.arlen,
            s_axi.arsize,
            s_axi.arburst,
            s_axi.arlock,
            s_axi.arcache,
            s_axi.arprot,
            s_axi.arqos,
            s_axi.arregion,
            s_axi.aruser
        }),
        .s_valid(s_axi.arvalid),
        .s_ready(s_axi.arready),
        .m_data({
            m_axi.arid,
            m_axi.araddr,
            m_axi.arlen,
            m_axi.arsize,
            m_axi.arburst,
            m_axi.arlock,
            m_axi.arcache,
            m_axi.arprot,
            m_axi.arqos,
            m_axi.arregion,
            m_axi.aruser
        }),
        .m_valid(m_axi.arvalid),
        .m_ready(m_axi.arready)
    );

    localparam int R_W = $bits({m_axi.rid, m_axi.rdata, m_axi.rresp, m_axi.rlast, m_axi.ruser});

    skid_buffer #(
        .WIDTH(R_W)
    ) u_r (
        .clk,
        .rst,
        .s_data ({m_axi.rid, m_axi.rdata, m_axi.rresp, m_axi.rlast, m_axi.ruser}),
        .s_valid(m_axi.rvalid),
        .s_ready(m_axi.rready),
        .m_data ({s_axi.rid, s_axi.rdata, s_axi.rresp, s_axi.rlast, s_axi.ruser}),
        .m_valid(s_axi.rvalid),
        .m_ready(s_axi.rready)
    );

endmodule
