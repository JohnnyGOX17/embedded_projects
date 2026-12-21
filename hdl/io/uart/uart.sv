// UART: a transmitter and a receiver sharing one baud rate and frame format, each with an
// AXI4-Stream side. CLKS_PER_BIT = round(CLK_FREQ_HZ / BAUD); rounding must stay within 2%.
// Line model: python/src/dsplib/uart.py
module uart #(
    parameter int CLK_FREQ_HZ = 100_000_000,
    parameter int BAUD = 115_200,
    parameter int DATA_W = 8,  // 5 to 8
    parameter int PARITY = 0,  // 0 none, 1 odd, 2 even
    parameter int STOP_BITS = 1  // 1 or 2
) (
    input  logic              clk,
    input  logic              rst,            // synchronous, active-high
    // characters to send
    input  logic [DATA_W-1:0] s_axis_tdata,
    input  logic              s_axis_tvalid,
    output logic              s_axis_tready,
    // characters received
    output logic [DATA_W-1:0] m_axis_tdata,
    output logic [       2:0] m_axis_tuser,   // {overrun, frame_err, parity_err}
    output logic              m_axis_tvalid,
    input  logic              m_axis_tready,
    // line
    input  logic              uart_rx,        // asynchronous
    output logic              uart_tx
);

    localparam int CLKS_PER_BIT = (CLK_FREQ_HZ + BAUD / 2) / BAUD;
    localparam longint BAUD_ERR = longint'(CLKS_PER_BIT) * BAUD - longint'(CLK_FREQ_HZ);

    if (DATA_W < 5 || DATA_W > 8 || PARITY < 0 || PARITY > 2 || STOP_BITS < 1 || STOP_BITS > 2)
    begin : g_bad_format
        $error("need DATA_W 5..8, PARITY 0..2 and STOP_BITS 1..2");
    end
    if (CLKS_PER_BIT < 8 || 50 * (BAUD_ERR < 0 ? -BAUD_ERR : BAUD_ERR) > longint'(CLK_FREQ_HZ))
    begin : g_bad_baud
        $error("BAUD needs CLK_FREQ_HZ / BAUD >= 8 and rounding to it within 2%");
    end

    uart_tx #(
        .CLKS_PER_BIT(CLKS_PER_BIT),
        .DATA_W      (DATA_W),
        .PARITY      (PARITY),
        .STOP_BITS   (STOP_BITS)
    ) u_tx (
        .clk,
        .rst,
        .s_axis_tdata,
        .s_axis_tvalid,
        .s_axis_tready,
        .uart_tx
    );

    uart_rx #(
        .CLKS_PER_BIT(CLKS_PER_BIT),
        .DATA_W      (DATA_W),
        .PARITY      (PARITY)
    ) u_rx (
        .clk,
        .rst,
        .uart_rx,
        .m_axis_tdata,
        .m_axis_tuser,
        .m_axis_tvalid,
        .m_axis_tready
    );

endmodule
