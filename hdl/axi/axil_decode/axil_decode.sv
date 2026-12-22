// AXI4-Lite address decoder: one manager to N subordinates, each in its own 2**WINDOW_W byte window
// at BASE[i]. Addresses pass through whole. An address in no window gets DECERR, so software sees a
// bus error instead of a hang. One read and one write are in flight at a time.
module axil_decode #(
    parameter int N = 2,
    parameter int WINDOW_W = 16,
    parameter logic [31:0] BASE[N] = '{default: '0}
) (
    input logic clk,
    input logic rst,  // synchronous, active-high
    axil_if.s s_axil,
    axil_if.m m_axil[N]
);

    localparam int ADDR_W = s_axil.ADDR_W;
    localparam int DATA_W = s_axil.DATA_W;
    localparam logic [1:0] DECERR = 2'b11;

    function automatic logic [N-1:0] decode(logic [ADDR_W-1:0] addr);
        for (int i = 0; i < N; i++) decode[i] = (addr >> WINDOW_W) == ADDR_W'(BASE[i] >> WINDOW_W);
    endfunction

    // arrays of interfaces only take constant indices, so collect the N sides into vectors
    logic [N-1:0] m_awready, m_wready, m_bvalid, m_arready, m_rvalid;
    logic [1:0] m_bresp[N], m_rresp[N];
    logic [DATA_W-1:0] m_rdata[N];

    typedef enum logic [1:0] {
        IDLE,
        REQ,
        RESP
    } state_t;

    state_t r_state, w_state;
    logic [N-1:0] r_sel, w_sel;  // one-hot, or 0 when no window matches
    logic [ADDR_W-1:0] araddr, awaddr;
    logic [2:0] arprot, awprot;
    logic aw_done, w_done;

    for (genvar i = 0; i < N; i++) begin : g_m
        assign m_axil[i].araddr = araddr;
        assign m_axil[i].arprot = arprot;
        assign m_axil[i].arvalid = r_state == REQ && r_sel[i];
        assign m_axil[i].rready = r_state == RESP && r_sel[i] && s_axil.rready;
        assign m_arready[i] = m_axil[i].arready;
        assign m_rvalid[i] = m_axil[i].rvalid;
        assign m_rdata[i] = m_axil[i].rdata;
        assign m_rresp[i] = m_axil[i].rresp;

        assign m_axil[i].awaddr = awaddr;
        assign m_axil[i].awprot = awprot;
        assign m_axil[i].awvalid = w_state == REQ && w_sel[i] && !aw_done;
        assign m_axil[i].wdata = s_axil.wdata;
        assign m_axil[i].wstrb = s_axil.wstrb;
        assign m_axil[i].wvalid = w_state == REQ && w_sel[i] && !w_done && s_axil.wvalid;
        assign m_axil[i].bready = w_state == RESP && w_sel[i] && s_axil.bready;
        assign m_awready[i] = m_axil[i].awready;
        assign m_wready[i] = m_axil[i].wready;
        assign m_bvalid[i] = m_axil[i].bvalid;
        assign m_bresp[i] = m_axil[i].bresp;
    end

    // read
    assign s_axil.arready = r_state == IDLE;
    assign s_axil.rvalid  = r_state == RESP && (r_sel == '0 || |(r_sel & m_rvalid));

    always_comb begin
        s_axil.rdata = '0;
        s_axil.rresp = r_sel == '0 ? DECERR : '0;
        for (int i = 0; i < N; i++) begin
            if (r_sel[i]) begin
                s_axil.rdata |= m_rdata[i];
                s_axil.rresp |= m_rresp[i];
            end
        end
    end

    always_ff @(posedge clk) begin
        case (r_state)
            IDLE: begin
                araddr <= s_axil.araddr;
                arprot <= s_axil.arprot;
                r_sel  <= decode(s_axil.araddr);
                if (s_axil.arvalid) r_state <= REQ;
            end
            REQ: if (r_sel == '0 || |(r_sel & m_arready)) r_state <= RESP;
            RESP: if (s_axil.rvalid && s_axil.rready) r_state <= IDLE;
            default: r_state <= IDLE;
        endcase
        if (rst) r_state <= IDLE;
    end

    // write: AW and W are offered together, since a subordinate may wait for both
    logic aw_ok, w_ok;
    assign aw_ok = aw_done || w_sel == '0 || |(w_sel & m_awready);
    assign w_ok = w_done || (s_axil.wvalid && s_axil.wready);
    assign s_axil.awready = w_state == IDLE;
    assign s_axil.wready = w_state == REQ && !w_done && (w_sel == '0 || |(w_sel & m_wready));
    assign s_axil.bvalid = w_state == RESP && (w_sel == '0 || |(w_sel & m_bvalid));

    always_comb begin
        s_axil.bresp = w_sel == '0 ? DECERR : '0;
        for (int i = 0; i < N; i++) if (w_sel[i]) s_axil.bresp |= m_bresp[i];
    end

    always_ff @(posedge clk) begin
        case (w_state)
            IDLE: begin
                awaddr  <= s_axil.awaddr;
                awprot  <= s_axil.awprot;
                w_sel   <= decode(s_axil.awaddr);
                aw_done <= 1'b0;
                w_done  <= 1'b0;
                if (s_axil.awvalid) w_state <= REQ;
            end
            REQ: begin
                aw_done <= aw_ok;
                w_done  <= w_ok;
                if (aw_ok && w_ok) w_state <= RESP;
            end
            RESP: if (s_axil.bvalid && s_axil.bready) w_state <= IDLE;
            default: w_state <= IDLE;
        endcase
        if (rst) w_state <= IDLE;
    end

endmodule
