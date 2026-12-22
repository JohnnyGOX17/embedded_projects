// axil_sysid with flat ports, for tops that cannot have interface ports (simulation, Vivado).
`include "axi_assign.svh"

module axil_sysid_flat #(
    parameter int ADDR_W = 32,
    parameter int DATA_W = 32,
    parameter logic [31:0] DESIGN_ID = 32'h0,
    parameter logic [31:0] VERSION = 32'h0,
    parameter logic [31:0] GIT_HASH = 32'h0,
    parameter logic GIT_DIRTY = 1'b0,
    parameter logic [31:0] GIT_DATE = 32'h0,
    parameter logic [31:0] GIT_TIME = 32'h0,
    parameter logic [31:0] BUILD_DATE = 32'h0,
    parameter logic [31:0] BUILD_TIME = 32'h0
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
    input logic s_axil_rready
);

    axil_if #(
        .ADDR_W(ADDR_W),
        .DATA_W(DATA_W)
    ) s ();
    `AXIL_ASSIGN(s., s_axil_)

    axil_sysid #(
        .DESIGN_ID(DESIGN_ID),
        .VERSION(VERSION),
        .GIT_HASH(GIT_HASH),
        .GIT_DIRTY(GIT_DIRTY),
        .GIT_DATE(GIT_DATE),
        .GIT_TIME(GIT_TIME),
        .BUILD_DATE(BUILD_DATE),
        .BUILD_TIME(BUILD_TIME)
    ) u_sysid (
        .clk,
        .rst,
        .s_axil(s)
    );

endmodule
