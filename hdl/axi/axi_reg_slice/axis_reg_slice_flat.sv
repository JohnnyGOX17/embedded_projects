// axis_reg_slice with flat ports, for tops that cannot have interface ports (simulation, Vivado).
`include "axi_assign.svh"

module axis_reg_slice_flat #(
    parameter int DATA_W = 32,
    parameter int ID_W   = 1,
    parameter int DEST_W = 1,
    parameter int USER_W = 1
) (
    input logic clk,
    input logic rst,  // synchronous, active-high
    input logic [DATA_W-1:0] s_axis_tdata,
    input logic [DATA_W/8-1:0] s_axis_tkeep,
    input logic s_axis_tlast,
    input logic [ID_W-1:0] s_axis_tid,
    input logic [DEST_W-1:0] s_axis_tdest,
    input logic [USER_W-1:0] s_axis_tuser,
    input logic s_axis_tvalid,
    output logic s_axis_tready,
    output logic [DATA_W-1:0] m_axis_tdata,
    output logic [DATA_W/8-1:0] m_axis_tkeep,
    output logic m_axis_tlast,
    output logic [ID_W-1:0] m_axis_tid,
    output logic [DEST_W-1:0] m_axis_tdest,
    output logic [USER_W-1:0] m_axis_tuser,
    output logic m_axis_tvalid,
    input logic m_axis_tready
);

    axis_if #(
        .DATA_W(DATA_W),
        .ID_W  (ID_W),
        .DEST_W(DEST_W),
        .USER_W(USER_W)
    ) s ();
    axis_if #(
        .DATA_W(DATA_W),
        .ID_W  (ID_W),
        .DEST_W(DEST_W),
        .USER_W(USER_W)
    ) m ();

    `AXIS_ASSIGN(s., s_axis_)
    `AXIS_ASSIGN(m_axis_, m.)

    axis_reg_slice u_slice (
        .clk,
        .rst,
        .s_axis(s),
        .m_axis(m)
    );

endmodule
