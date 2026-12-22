// axil_reg_slice with flat ports, for tops that cannot have interface ports (simulation, Vivado).
`include "axi_assign.svh"

module axil_reg_slice_flat #(
    parameter int ADDR_W = 32,
    parameter int DATA_W = 32
) (
    input logic clk,
    input logic rst,  // synchronous, active-high
    input logic [ADDR_W-1:0] s_axil_awaddr,
    input logic [2:0] s_axil_awprot,
    input logic s_axil_awvalid,
    output logic s_axil_awready,
    input logic [DATA_W-1:0] s_axil_wdata,
    input logic [DATA_W/8-1:0] s_axil_wstrb,
    input logic s_axil_wvalid,
    output logic s_axil_wready,
    output logic [1:0] s_axil_bresp,
    output logic s_axil_bvalid,
    input logic s_axil_bready,
    input logic [ADDR_W-1:0] s_axil_araddr,
    input logic [2:0] s_axil_arprot,
    input logic s_axil_arvalid,
    output logic s_axil_arready,
    output logic [DATA_W-1:0] s_axil_rdata,
    output logic [1:0] s_axil_rresp,
    output logic s_axil_rvalid,
    input logic s_axil_rready,
    output logic [ADDR_W-1:0] m_axil_awaddr,
    output logic [2:0] m_axil_awprot,
    output logic m_axil_awvalid,
    input logic m_axil_awready,
    output logic [DATA_W-1:0] m_axil_wdata,
    output logic [DATA_W/8-1:0] m_axil_wstrb,
    output logic m_axil_wvalid,
    input logic m_axil_wready,
    input logic [1:0] m_axil_bresp,
    input logic m_axil_bvalid,
    output logic m_axil_bready,
    output logic [ADDR_W-1:0] m_axil_araddr,
    output logic [2:0] m_axil_arprot,
    output logic m_axil_arvalid,
    input logic m_axil_arready,
    input logic [DATA_W-1:0] m_axil_rdata,
    input logic [1:0] m_axil_rresp,
    input logic m_axil_rvalid,
    output logic m_axil_rready
);

    axil_if #(
        .ADDR_W(ADDR_W),
        .DATA_W(DATA_W)
    ) s ();
    axil_if #(
        .ADDR_W(ADDR_W),
        .DATA_W(DATA_W)
    ) m ();

    `AXIL_ASSIGN(s., s_axil_)
    `AXIL_ASSIGN(m_axil_, m.)

    axil_reg_slice u_slice (
        .clk,
        .rst,
        .s_axil(s),
        .m_axil(m)
    );

endmodule
