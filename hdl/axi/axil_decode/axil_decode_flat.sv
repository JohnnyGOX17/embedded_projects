// axil_decode with flat ports, for tops that cannot have interface ports (simulation, Vivado).
`include "axi_assign.svh"

module axil_decode_flat #(
    parameter int ADDR_W = 32,
    parameter int DATA_W = 32,
    parameter int WINDOW_W = 16,
    parameter logic [31:0] BASE0 = 32'h4000_0000,
    parameter logic [31:0] BASE1 = 32'h7C40_0000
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
    output logic [ADDR_W-1:0] m0_axil_awaddr,
    output logic [2:0] m0_axil_awprot,
    output logic m0_axil_awvalid,
    input logic m0_axil_awready,
    output logic [DATA_W-1:0] m0_axil_wdata,
    output logic [DATA_W/8-1:0] m0_axil_wstrb,
    output logic m0_axil_wvalid,
    input logic m0_axil_wready,
    input logic [1:0] m0_axil_bresp,
    input logic m0_axil_bvalid,
    output logic m0_axil_bready,
    output logic [ADDR_W-1:0] m0_axil_araddr,
    output logic [2:0] m0_axil_arprot,
    output logic m0_axil_arvalid,
    input logic m0_axil_arready,
    input logic [DATA_W-1:0] m0_axil_rdata,
    input logic [1:0] m0_axil_rresp,
    input logic m0_axil_rvalid,
    output logic m0_axil_rready,
    output logic [ADDR_W-1:0] m1_axil_awaddr,
    output logic [2:0] m1_axil_awprot,
    output logic m1_axil_awvalid,
    input logic m1_axil_awready,
    output logic [DATA_W-1:0] m1_axil_wdata,
    output logic [DATA_W/8-1:0] m1_axil_wstrb,
    output logic m1_axil_wvalid,
    input logic m1_axil_wready,
    input logic [1:0] m1_axil_bresp,
    input logic m1_axil_bvalid,
    output logic m1_axil_bready,
    output logic [ADDR_W-1:0] m1_axil_araddr,
    output logic [2:0] m1_axil_arprot,
    output logic m1_axil_arvalid,
    input logic m1_axil_arready,
    input logic [DATA_W-1:0] m1_axil_rdata,
    input logic [1:0] m1_axil_rresp,
    input logic m1_axil_rvalid,
    output logic m1_axil_rready
);

    axil_if #(
        .ADDR_W(ADDR_W),
        .DATA_W(DATA_W)
    ) s ();
    axil_if #(
        .ADDR_W(ADDR_W),
        .DATA_W(DATA_W)
    ) m[2] ();

    `AXIL_ASSIGN(s., s_axil_)
    `AXIL_ASSIGN(m0_axil_, m[0].)
    `AXIL_ASSIGN(m1_axil_, m[1].)

    axil_decode #(
        .N(2),
        .WINDOW_W(WINDOW_W),
        .BASE('{BASE0, BASE1})
    ) u_decode (
        .clk,
        .rst,
        .s_axil(s),
        .m_axil(m)
    );

endmodule
