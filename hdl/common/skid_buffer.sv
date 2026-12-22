// Fully-registered valid/ready pipeline stage: every output comes from a flop, 1 cycle latency,
// 1 beat per cycle with no bubbles. s_ready lags m_ready by a cycle, so the beat that arrives in
// the cycle the output stalls is caught in a second (skid) register.
module skid_buffer #(
    parameter int WIDTH = 8
) (
    input logic clk,
    input logic rst,  // synchronous, active-high; both handshakes low, drops held beats
    input logic [WIDTH-1:0] s_data,
    input logic s_valid,
    output logic s_ready,
    output logic [WIDTH-1:0] m_data,
    output logic m_valid,
    input logic m_ready
);

    logic [WIDTH-1:0] skid;  // holds a beat when !s_ready && m_valid

    always_ff @(posedge clk) begin
        if (rst) begin
            s_ready <= 1'b0;
            m_valid <= 1'b0;
        end else if (m_ready || !m_valid) begin
            s_ready <= 1'b1;
            // !s_ready: keep m_valid, which is 1 when draining skid and 0 just out of reset
            if (s_ready) m_valid <= s_valid;
        end else if (s_valid) begin
            s_ready <= 1'b0;
        end

        if (s_ready) skid <= s_data;
        if (m_ready || !m_valid) m_data <= s_ready ? s_data : skid;
    end

endmodule
