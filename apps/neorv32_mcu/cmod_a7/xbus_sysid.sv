// The system ID registers (hdl/axi/axil_sysid) on NEORV32's external bus, with this build's values.
// SystemVerilog, to include the header that build.tcl generates.
`include "build_info.svh"

module xbus_sysid (
    input logic clk,
    input logic rst,  // synchronous, active-high
    input logic stb,
    input logic we,
    input logic [31:0] adr,
    output logic [31:0] dat_r,
    output logic ack
);

    // axil_sysid is ready whenever no response is pending, and the CPU waits for each one: a one-cycle strobe will do
    axil_if bus ();
    assign bus.araddr = adr;
    assign bus.arprot = '0;
    assign bus.arvalid = stb && !we;
    assign bus.rready = 1'b1;
    assign bus.awaddr = adr;
    assign bus.awprot = '0;
    assign bus.awvalid = stb && we;
    assign bus.wdata = '0;
    assign bus.wstrb = '0;
    assign bus.wvalid = stb && we;
    assign bus.bready = 1'b1;
    assign dat_r = bus.rdata;
    assign ack = bus.rvalid || bus.bvalid;

    axil_sysid #(
        .DESIGN_ID("NMCU"),
        .VERSION(`BUILD_INFO_VERSION),
        .GIT_HASH(`BUILD_INFO_GIT_HASH),
        .GIT_DIRTY(`BUILD_INFO_GIT_DIRTY),
        .GIT_DATE(`BUILD_INFO_GIT_DATE),
        .GIT_TIME(`BUILD_INFO_GIT_TIME),
        .BUILD_DATE(`BUILD_INFO_BUILD_DATE),
        .BUILD_TIME(`BUILD_INFO_BUILD_TIME)
    ) u_sysid (
        .clk,
        .rst,
        .s_axil(bus)
    );

endmodule
