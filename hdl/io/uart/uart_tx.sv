// UART transmitter: AXI4-Stream characters in, one frame each on the line (start bit, data
// LSB first, optional parity, 1 or 2 stop bits). While s_axis_tvalid stays high, frames go out
// back to back: the next character is accepted in the last cycle of the last stop bit.
// Line model: python/src/dsplib/uart.py
module uart_tx #(
    parameter int CLKS_PER_BIT = 868,  // clk cycles per bit, >= 2
    parameter int DATA_W = 8,
    parameter int PARITY = 0,  // 0 none, 1 odd, 2 even
    parameter int STOP_BITS = 1
) (
    input  logic              clk,
    input  logic              rst,            // synchronous, active-high
    input  logic [DATA_W-1:0] s_axis_tdata,
    input  logic              s_axis_tvalid,
    output logic              s_axis_tready,
    output logic              uart_tx         // idles high
);

    localparam int FRAME_W = 1 + DATA_W + (PARITY != 0) + STOP_BITS;
    localparam int CW = $clog2(CLKS_PER_BIT);
    localparam int BW = $clog2(FRAME_W + 1);

    logic [CW-1:0] cnt;  // cycle within the current bit
    logic [BW-1:0] bits_left;
    logic [FRAME_W-1:0] frame, shreg;  // line levels, the one on the line in bit 0
    logic bit_end;

    if (PARITY != 0) begin : g_parity
        // even: data + parity hold an even number of ones; odd: flip it
        assign frame = {{STOP_BITS{1'b1}}, ^s_axis_tdata ^ (PARITY == 1), s_axis_tdata, 1'b0};
    end else begin : g_no_parity
        assign frame = {{STOP_BITS{1'b1}}, s_axis_tdata, 1'b0};
    end

    assign bit_end = cnt == CW'(CLKS_PER_BIT - 1);
    assign s_axis_tready = bits_left == 0 || (bits_left == 1 && bit_end);
    assign uart_tx = shreg[0];

    always_ff @(posedge clk) begin
        if (rst) begin
            cnt <= '0;
            bits_left <= '0;
            shreg <= '1;
        end else if (s_axis_tvalid && s_axis_tready) begin
            cnt <= '0;
            bits_left <= BW'(FRAME_W);
            shreg <= frame;
        end else if (bits_left != 0) begin
            cnt <= bit_end ? '0 : cnt + 1'b1;
            if (bit_end) begin
                bits_left <= bits_left - 1'b1;
                shreg <= {1'b1, shreg[FRAME_W-1:1]};
            end
        end
    end

endmodule
