// AXI4-Stream register slice, fully registered: 1 cycle latency each way, 1 beat per cycle.
// Widths come from the interfaces.
module axis_reg_slice (
    input logic clk,
    input logic rst,  // synchronous, active-high
    axis_if.s s_axis,
    axis_if.m m_axis
);

    if ({s_axis.DATA_W, s_axis.ID_W, s_axis.DEST_W, s_axis.USER_W} !=
        {m_axis.DATA_W, m_axis.ID_W, m_axis.DEST_W, m_axis.USER_W})
        $error("axis_reg_slice: s_axis and m_axis widths differ");

    localparam int T_W = $bits(
        {s_axis.tdata, s_axis.tkeep, s_axis.tlast, s_axis.tid, s_axis.tdest, s_axis.tuser}
    );

    skid_buffer #(
        .WIDTH(T_W)
    ) u_t (
        .clk,
        .rst,
        .s_data({s_axis.tdata, s_axis.tkeep, s_axis.tlast, s_axis.tid, s_axis.tdest, s_axis.tuser}),
        .s_valid(s_axis.tvalid),
        .s_ready(s_axis.tready),
        .m_data({m_axis.tdata, m_axis.tkeep, m_axis.tlast, m_axis.tid, m_axis.tdest, m_axis.tuser}),
        .m_valid(m_axis.tvalid),
        .m_ready(m_axis.tready)
    );

endmodule
