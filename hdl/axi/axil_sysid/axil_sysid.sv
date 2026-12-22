// System ID: read-only AXI4-Lite registers saying which design is in the FPGA, its version, and the
// source and time it was built from. Dates and times are UTC in BCD, so they read directly in hex:
// 32'h2026_1221 and 32'h0014_3059. The build generates the values (scripts/vivado/build_info.tcl).
//
//   0x00 DESIGN_ID   four ASCII characters     0x10 GIT_DATE    commit date, YYYYMMDD
//   0x04 VERSION     00 major minor patch      0x14 GIT_TIME    commit time, 00HHMMSS
//   0x08 GIT_HASH    first 8 hex digits        0x18 BUILD_DATE  YYYYMMDD
//   0x0C GIT_DIRTY   1: uncommitted changes    0x1C BUILD_TIME  00HHMMSS
//
// Other offsets read 0. Writes are accepted and ignored.
module axil_sysid #(
    parameter logic [31:0] DESIGN_ID = "NONE",
    parameter logic [31:0] VERSION = '0,
    parameter logic [31:0] GIT_HASH = '0,
    parameter logic GIT_DIRTY = 1'b0,
    parameter logic [31:0] GIT_DATE = '0,
    parameter logic [31:0] GIT_TIME = '0,
    parameter logic [31:0] BUILD_DATE = '0,
    parameter logic [31:0] BUILD_TIME = '0,
    parameter int WINDOW_W = 16  // address bits decoded; higher ones are ignored
) (
    input logic clk,
    input logic rst,  // synchronous, active-high
    axil_if.s s_axil
);

    if (s_axil.DATA_W != 32) $error("axil_sysid: DATA_W must be 32");

    localparam logic [31:0] REGS[8] = '{
        DESIGN_ID,
        VERSION,
        GIT_HASH,
        32'(GIT_DIRTY),
        GIT_DATE,
        GIT_TIME,
        BUILD_DATE,
        BUILD_TIME
    };

    logic [WINDOW_W-3:0] word;
    assign word = s_axil.araddr[WINDOW_W-1:2];
    assign s_axil.arready = !s_axil.rvalid;
    assign s_axil.rresp = '0;

    // take AW and W in the same cycle
    logic write;
    assign write = s_axil.awvalid && s_axil.wvalid && !s_axil.bvalid;
    assign s_axil.awready = write;
    assign s_axil.wready = write;
    assign s_axil.bresp = '0;

    always_ff @(posedge clk) begin
        if (s_axil.arready) s_axil.rdata <= word < 8 ? REGS[word[2:0]] : '0;
        if (rst) begin
            s_axil.rvalid <= 1'b0;
            s_axil.bvalid <= 1'b0;
        end else begin
            s_axil.rvalid <= s_axil.rvalid ? !s_axil.rready : s_axil.arvalid;
            s_axil.bvalid <= s_axil.bvalid ? !s_axil.bready : write;
        end
    end

endmodule
