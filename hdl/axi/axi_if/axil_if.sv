// AXI4-Lite bus.
interface axil_if #(
    parameter int ADDR_W = 32,
    parameter int DATA_W = 32   // 32 or 64
);

    if (DATA_W != 32 && DATA_W != 64) $error("axil_if: DATA_W must be 32 or 64");

    logic [ADDR_W-1:0] awaddr;
    logic [2:0] awprot;
    logic awvalid, awready;

    logic [  DATA_W-1:0] wdata;
    logic [DATA_W/8-1:0] wstrb;
    logic wvalid, wready;

    logic [1:0] bresp;
    logic bvalid, bready;

    logic [ADDR_W-1:0] araddr;
    logic [2:0] arprot;
    logic arvalid, arready;

    logic [DATA_W-1:0] rdata;
    logic [1:0] rresp;
    logic rvalid, rready;

    // manager: issues reads and writes
    modport m(
        output awaddr, awprot, awvalid,
        input awready,
        output wdata, wstrb, wvalid,
        input wready,
        input bresp, bvalid,
        output bready,
        output araddr, arprot, arvalid,
        input arready,
        input rdata, rresp, rvalid,
        output rready
    );

    // subordinate: answers them
    modport s(
        input awaddr, awprot, awvalid,
        output awready,
        input wdata, wstrb, wvalid,
        output wready,
        output bresp, bvalid,
        input bready,
        input araddr, arprot, arvalid,
        output arready,
        output rdata, rresp, rvalid,
        input rready
    );

    // monitor
    modport mon(
        input awaddr, awprot, awvalid, awready,
        input wdata, wstrb, wvalid, wready,
        input bresp, bvalid, bready,
        input araddr, arprot, arvalid, arready,
        input rdata, rresp, rvalid, rready
    );

endinterface
