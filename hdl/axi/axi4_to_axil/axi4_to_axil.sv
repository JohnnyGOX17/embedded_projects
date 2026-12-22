// AXI4 (or AXI3) to AXI4-Lite bridge, e.g. from a Zynq PS GP port to a register bus. Bursts of any
// type are split into single beats; one read and one write transaction are in flight at a time. An
// AXI3 manager connects with its 4-bit len zero-extended (AXI3 write interleaving isn't supported).
module axi4_to_axil (
    input logic clk,
    input logic rst,  // synchronous, active-high
    axi4_if.s s_axi,
    axil_if.m m_axil
);

    if ({s_axi.ADDR_W, s_axi.DATA_W} != {m_axil.ADDR_W, m_axil.DATA_W})
        $error("axi4_to_axil: s_axi and m_axil widths differ");

    localparam int ADDR_W = s_axi.ADDR_W;

    typedef struct packed {
        logic [ADDR_W-1:0] addr;
        logic [7:0] len;
        logic [2:0] size;
        logic [1:0] burst;
        logic [2:0] prot;
    } ax_t;

    localparam logic [1:0] FIXED = 2'b00, WRAP = 2'b10;

    function automatic logic [ADDR_W-1:0] next_addr(ax_t ax);
        logic [ADDR_W-1:0] step, wrap_mask;
        step = ADDR_W'(1) << ax.size;
        wrap_mask = ((ADDR_W'(ax.len) + 1'b1) << ax.size) - 1'b1;
        case (ax.burst)
            FIXED:   return ax.addr;
            WRAP:    return (ax.addr & ~wrap_mask) | ((ax.addr + step) & wrap_mask);
            default: return ax.addr + step;
        endcase
    endfunction

    // read: AR, then an AXI4-Lite AR + R per beat
    typedef enum logic [1:0] {
        R_IDLE,
        R_ADDR,
        R_DATA
    } r_state_t;
    r_state_t r_state;
    ax_t ar;
    logic [7:0] r_beat;
    logic [s_axi.ID_W-1:0] arid;

    assign s_axi.arready  = r_state == R_IDLE;
    assign m_axil.arvalid = r_state == R_ADDR;
    assign m_axil.araddr  = ar.addr;
    assign m_axil.arprot  = ar.prot;
    assign s_axi.rvalid   = r_state == R_DATA && m_axil.rvalid;
    assign m_axil.rready  = r_state == R_DATA && s_axi.rready;
    assign s_axi.rid      = arid;
    assign s_axi.rdata    = m_axil.rdata;
    assign s_axi.rresp    = m_axil.rresp;
    assign s_axi.rlast    = r_beat == ar.len;
    assign s_axi.ruser    = '0;

    always_ff @(posedge clk) begin
        case (r_state)
            R_IDLE: begin
                ar <= '{s_axi.araddr, s_axi.arlen, s_axi.arsize, s_axi.arburst, s_axi.arprot};
                arid <= s_axi.arid;
                r_beat <= '0;
                if (s_axi.arvalid) r_state <= R_ADDR;
            end
            R_ADDR:  if (m_axil.arready) r_state <= R_DATA;
            R_DATA:
            if (s_axi.rvalid && s_axi.rready) begin
                r_beat  <= r_beat + 1'b1;
                ar.addr <= next_addr(ar);
                r_state <= s_axi.rlast ? R_IDLE : R_ADDR;
            end
            default: r_state <= R_IDLE;
        endcase
        if (rst) r_state <= R_IDLE;
    end

    // write: AW, then an AXI4-Lite AW + W (offered together) and B per beat, then one B with the
    // first error, if any
    typedef enum logic [1:0] {
        W_IDLE,
        W_BEAT,
        W_RESP,
        W_DONE
    } w_state_t;
    w_state_t w_state;
    ax_t aw;
    logic [7:0] w_beat;
    logic aw_done, w_done;

    assign s_axi.awready  = w_state == W_IDLE;
    assign m_axil.awvalid = w_state == W_BEAT && !aw_done;
    assign m_axil.awaddr  = aw.addr;
    assign m_axil.awprot  = aw.prot;
    assign m_axil.wvalid  = w_state == W_BEAT && !w_done && s_axi.wvalid;
    assign s_axi.wready   = w_state == W_BEAT && !w_done && m_axil.wready;
    assign m_axil.wdata   = s_axi.wdata;
    assign m_axil.wstrb   = s_axi.wstrb;
    assign m_axil.bready  = w_state == W_RESP;
    assign s_axi.bvalid   = w_state == W_DONE;
    assign s_axi.buser    = '0;

    always_ff @(posedge clk) begin
        case (w_state)
            W_IDLE: begin
                aw <= '{s_axi.awaddr, s_axi.awlen, s_axi.awsize, s_axi.awburst, s_axi.awprot};
                s_axi.bid <= s_axi.awid;
                s_axi.bresp <= '0;
                w_beat <= '0;
                aw_done <= 1'b0;
                w_done <= 1'b0;
                if (s_axi.awvalid) w_state <= W_BEAT;
            end
            W_BEAT: begin
                if (m_axil.awready) aw_done <= 1'b1;
                if (m_axil.wvalid && m_axil.wready) w_done <= 1'b1;
                if ((aw_done || m_axil.awready) && (w_done || (m_axil.wvalid && m_axil.wready)))
                    w_state <= W_RESP;
            end
            W_RESP:
            if (m_axil.bvalid) begin
                if (s_axi.bresp == '0) s_axi.bresp <= m_axil.bresp;
                w_beat  <= w_beat + 1'b1;
                aw.addr <= next_addr(aw);
                aw_done <= 1'b0;
                w_done  <= 1'b0;
                w_state <= w_beat == aw.len ? W_DONE : W_BEAT;
            end
            default: if (s_axi.bready) w_state <= W_IDLE;  // W_DONE
        endcase
        if (rst) w_state <= W_IDLE;
    end

endmodule
