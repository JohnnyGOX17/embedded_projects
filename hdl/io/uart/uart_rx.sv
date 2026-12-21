// UART receiver: synchronizes the line, finds the start bit's falling edge, checks it is still
// low mid-bit (else it was a glitch), then samples each bit at its middle. Each character goes
// out on AXI4-Stream with error flags in tuser. A character that arrives while the previous
// one is still waiting for m_axis_tready is dropped (held data never changes), and the next
// one delivered says so.
// Line model: python/src/dsplib/uart.py
module uart_rx #(
    parameter int CLKS_PER_BIT = 868,  // clk cycles per bit, >= 2
    parameter int DATA_W = 8,
    parameter int PARITY = 0  // 0 none, 1 odd, 2 even
) (
    input  logic              clk,
    input  logic              rst,            // synchronous, active-high
    input  logic              uart_rx,        // asynchronous; idles high
    output logic [DATA_W-1:0] m_axis_tdata,
    output logic [       2:0] m_axis_tuser,   // {overrun, frame_err, parity_err}
    output logic              m_axis_tvalid,
    input  logic              m_axis_tready
);

    // Sampled after the start bit: data, parity, first stop bit (a second one is just idle).
    localparam int NBITS = DATA_W + (PARITY != 0) + 1;
    localparam int CW = $clog2(CLKS_PER_BIT);
    localparam int BW = $clog2(NBITS + 1);

    (* ASYNC_REG = "TRUE" *) logic [1:0] sync;
    logic rx, rx_prev;

    always_ff @(posedge clk) begin
        if (rst) {rx_prev, sync} <= '1;
        else {rx_prev, sync} <= {sync, uart_rx};
    end

    assign rx = sync[1];

    typedef enum logic [1:0] {
        IDLE,
        START,
        BITS
    } state_t;

    state_t             state;
    logic   [   CW-1:0] cnt;  // cycle within the current bit
    logic   [   BW-1:0] bits_left;
    logic   [NBITS-1:0] shreg;  // sampled bits, the latest in the MSB
    logic               done;  // shreg holds a whole frame

    always_ff @(posedge clk) begin
        done <= 1'b0;
        if (rst) begin
            state <= IDLE;
        end else begin
            cnt <= cnt + 1'b1;
            unique case (state)
                IDLE: begin
                    cnt <= '0;
                    if (rx_prev && !rx) state <= START;
                end
                START:
                if (cnt == CW'(CLKS_PER_BIT / 2 - 1)) begin  // middle of the start bit
                    cnt <= '0;
                    bits_left <= BW'(NBITS);
                    state <= rx ? IDLE : BITS;  // high again: a glitch, not a start bit
                end
                BITS:
                if (cnt == CW'(CLKS_PER_BIT - 1)) begin  // middle of the next bit
                    cnt <= '0;
                    shreg <= {rx, shreg[NBITS-1:1]};
                    bits_left <= bits_left - 1'b1;
                    if (bits_left == 1) begin  // that was the stop bit
                        state <= IDLE;
                        done  <= 1'b1;
                    end
                end
                default: state <= IDLE;
            endcase
        end
    end

    logic parity_err, dropped;

    if (PARITY != 0) begin : g_parity
        assign parity_err = ^shreg[DATA_W:0] ^ (PARITY == 1);
    end else begin : g_no_parity
        assign parity_err = 1'b0;
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            m_axis_tvalid <= 1'b0;
            dropped <= 1'b0;
        end else begin
            if (m_axis_tready) m_axis_tvalid <= 1'b0;
            if (done) begin
                if (m_axis_tvalid && !m_axis_tready) begin
                    dropped <= 1'b1;
                end else begin
                    m_axis_tvalid <= 1'b1;
                    m_axis_tdata <= shreg[DATA_W-1:0];
                    m_axis_tuser <= {dropped, !shreg[NBITS-1], parity_err};
                    dropped <= 1'b0;
                end
            end
        end
    end

endmodule
