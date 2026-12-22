// axi4_to_axil with flat ports, for tops that cannot have interface ports (simulation, Vivado).
`include "axi_assign.svh"

module axi4_to_axil_flat #(
    parameter int ADDR_W = 32,
    parameter int DATA_W = 32,
    parameter int ID_W   = 1,
    parameter int USER_W = 1
) (
    input logic clk,
    input logic rst,  // synchronous, active-high
    input logic [ID_W-1:0] s_axi_awid,
    input logic [ADDR_W-1:0] s_axi_awaddr,
    input logic [7:0] s_axi_awlen,
    input logic [2:0] s_axi_awsize,
    input logic [1:0] s_axi_awburst,
    input logic s_axi_awlock,
    input logic [3:0] s_axi_awcache,
    input logic [2:0] s_axi_awprot,
    input logic [3:0] s_axi_awqos,
    input logic [3:0] s_axi_awregion,
    input logic [USER_W-1:0] s_axi_awuser,
    input logic s_axi_awvalid,
    output logic s_axi_awready,
    input logic [DATA_W-1:0] s_axi_wdata,
    input logic [DATA_W/8-1:0] s_axi_wstrb,
    input logic s_axi_wlast,
    input logic [USER_W-1:0] s_axi_wuser,
    input logic s_axi_wvalid,
    output logic s_axi_wready,
    output logic [ID_W-1:0] s_axi_bid,
    output logic [1:0] s_axi_bresp,
    output logic [USER_W-1:0] s_axi_buser,
    output logic s_axi_bvalid,
    input logic s_axi_bready,
    input logic [ID_W-1:0] s_axi_arid,
    input logic [ADDR_W-1:0] s_axi_araddr,
    input logic [7:0] s_axi_arlen,
    input logic [2:0] s_axi_arsize,
    input logic [1:0] s_axi_arburst,
    input logic s_axi_arlock,
    input logic [3:0] s_axi_arcache,
    input logic [2:0] s_axi_arprot,
    input logic [3:0] s_axi_arqos,
    input logic [3:0] s_axi_arregion,
    input logic [USER_W-1:0] s_axi_aruser,
    input logic s_axi_arvalid,
    output logic s_axi_arready,
    output logic [ID_W-1:0] s_axi_rid,
    output logic [DATA_W-1:0] s_axi_rdata,
    output logic [1:0] s_axi_rresp,
    output logic s_axi_rlast,
    output logic [USER_W-1:0] s_axi_ruser,
    output logic s_axi_rvalid,
    input logic s_axi_rready,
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

    axi4_if #(
        .ADDR_W(ADDR_W),
        .DATA_W(DATA_W),
        .ID_W  (ID_W),
        .USER_W(USER_W)
    ) s ();
    axil_if #(
        .ADDR_W(ADDR_W),
        .DATA_W(DATA_W)
    ) m ();

    `AXI4_ASSIGN(s., s_axi_)
    `AXIL_ASSIGN(m_axil_, m.)

    axi4_to_axil u_bridge (
        .clk,
        .rst,
        .s_axi (s),
        .m_axil(m)
    );

endmodule
