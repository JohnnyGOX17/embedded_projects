// AXI4-Stream bus. Tie off the sideband signals a design does not use (tkeep = '1, others 0).
interface axis_if #(
    parameter int DATA_W = 8,  // whole bytes
    parameter int ID_W   = 1,
    parameter int DEST_W = 1,
    parameter int USER_W = 1
);

    if (DATA_W < 8 || DATA_W % 8 != 0) $error("axis_if: DATA_W must be whole bytes");

    logic [DATA_W-1:0] tdata;
    logic [DATA_W/8-1:0] tkeep;
    logic tlast;
    logic [ID_W-1:0] tid;
    logic [DEST_W-1:0] tdest;
    logic [USER_W-1:0] tuser;
    logic tvalid, tready;

    // manager: drives the stream
    modport m(output tdata, tkeep, tlast, tid, tdest, tuser, tvalid, input tready);

    // subordinate: receives the stream
    modport s(input tdata, tkeep, tlast, tid, tdest, tuser, tvalid, output tready);

    // monitor
    modport mon(input tdata, tkeep, tlast, tid, tdest, tuser, tvalid, tready);

endinterface
