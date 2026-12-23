// Folded polyphase FIR for I/Q samples: N_MAC multipliers per rail share an arm's taps over
// CLKS = ceil(TAPS / N_MAC) clocks, for clocks faster than the sample rate. Symmetric arms take
// half the multiplies: SYM adds the two samples that share a coefficient first, in the DSP48.
//   y = round(sum over k of h[arm][k] * x[newest - k] / 2**SHIFT), ties to even
// Pushing a sample and starting an output on a chosen arm are separate, so the same block is a
// plain FIR, an interpolator, a decimator, a resampler or a timing-recovery matched filter.
// Each multiplier accumulates its own CLKS taps, then the next one, starting that very clock,
// takes the sum over the DSP48 cascade: no DSP48 is spent on adding the parts up.
// Bit-exact model: python/src/dsplib/fir.py, whose `folded` picks TAPS, N_MAC, SYM and ODD_SHORT
module fir_mac #(
    parameter int TAPS = 18,  // per arm
    parameter int ARMS = 32,
    parameter int N_MAC = 2,  // DSP48s per rail
    // 1: every arm is symmetric; -1: antisymmetric; 0: neither, or not worth it
    parameter int SYM = 0,
    // With SYM, odd arms have TAPS - 1 taps: an odd-length symmetric filter as 2 arms
    parameter bit ODD_SHORT = 1'b0,
    parameter int DATA_W = 16,  // up to 25 bits in one DSP48E1 per multiply, 24 with SYM
    parameter int COEF_W = 16,  // up to 18
    parameter int SHIFT = 15,  // LSBs to round off: the coefficients' fraction bits keep the gain
    parameter int OUT_W = DATA_W + COEF_W + $clog2(TAPS) - SHIFT,  // default fits; less can wrap
    // Samples kept. The default allows a push every clock; TAPS plus the most samples pushed in
    // any LATENCY clocks is enough, and 32 rather than 64 saves LUTs.
    parameter int DEPTH = 2 ** $clog2(2 * TAPS + 1),
    localparam int MULS = SYM != 0 ? (TAPS + 1) / 2 : TAPS,  // multiplies per output
    localparam int CLKS = (MULS + N_MAC - 1) / N_MAC,
    localparam int ARM_W = ARMS > 1 ? $clog2(ARMS) : 1,
    localparam int MAC_W = N_MAC > 1 ? $clog2(N_MAC) : 1,
    localparam int K_W = CLKS > 1 ? $clog2(CLKS) : 1,
    // Coefficients at power-up, h_addr 0 in the low bits. RELOAD=0 fixes them, which saves LUTs.
    parameter logic [(ARMS<<(MAC_W+K_W))*COEF_W-1:0] COEFS = 0,
    parameter bit RELOAD = 1'b1
) (
    input logic clk,
    input logic rst,  // synchronous, active-high; drops outputs in progress, keeps samples
    input logic push,  // a sample is on x_i, x_q
    input logic signed [DATA_W-1:0] x_i,
    input logic signed [DATA_W-1:0] x_q,
    input logic start,  // compute an output; at least CLKS clocks apart
    input logic [ARM_W-1:0] arm,  // with start; a sample pushed with it counts
    output logic valid,  // LATENCY cycles after start
    output logic signed [OUT_W-1:0] y_i,
    output logic signed [OUT_W-1:0] y_q,
    // Coefficient writes: tap mac * CLKS + k of an arm; tap 0 meets the newest sample. Write 0
    // past the last tap, or with SYM past the first half (and the middle tap, if there is one).
    input logic h_we,
    input logic [ARM_W+MAC_W+K_W-1:0] h_addr,  // {arm, mac, k}
    input logic signed [COEF_W-1:0] h_data
);

    localparam int LATENCY = N_MAC * CLKS + 6;  // keep in sync with test_fir_mac.py
    localparam int PTR_W = $clog2(DEPTH);
    localparam int H_W = $clog2(ARMS << K_W);
    localparam int PRE_W = DATA_W + (SYM != 0 ? 1 : 0);  // the pre-adder's bit
    localparam int PW = DATA_W + COEF_W + $clog2(TAPS) + 1;  // full-precision sum plus HALF
    localparam logic signed [PW-1:0] HALF = (PW'(1) <<< SHIFT) >>> 1;
    localparam logic [PW-1:0] FRAC = (PW'(1) << SHIFT) - PW'(1);  // mask of the bits rounded off

    if (SHIFT < 0 || SHIFT >= DATA_W + COEF_W) begin : g_bad_shift
        $error("need 0 <= SHIFT < DATA_W + COEF_W");
    end
    if (DEPTH != 2 ** PTR_W || DEPTH < TAPS) begin : g_bad_depth
        $error("DEPTH must be a power of two that holds TAPS samples");
    end

    // Circular sample buffer: head is the newest sample, counting one pushed right now
    logic [PTR_W-1:0] head, newest = '1, newest_d, oldest_d;
    assign head = newest + PTR_W'(push);

    always_ff @(posedge clk) begin
        newest   <= head;
        newest_d <= newest;
        // the other end of the arm, for SYM
        oldest_d <= newest - PTR_W'(TAPS - 1) + PTR_W'(ODD_SHORT && arm_n[1][0]);
    end

    // Index n is what multiplier n takes over from the one before: its start, arm, first sample
    // and the sum so far. The first starts from the inputs and HALF; the last leaves the output.
    logic go[N_MAC+1];
    logic [ARM_W-1:0] arm_n[N_MAC+1];
    logic [PTR_W-1:0] x_next[N_MAC+1], o_next[N_MAC+1];
    logic signed [PW-1:0] p_i[N_MAC+1], p_q[N_MAC+1];

    assign go[0]     = start;
    assign arm_n[0]  = arm;
    assign x_next[0] = newest_d;  // read two clocks after start: includes a sample pushed with it
    assign o_next[0] = oldest_d;
    assign p_i[0]    = HALF;
    assign p_q[0]    = HALF;

    for (genvar n = 0; n < N_MAC; n++) begin : g_mac
        // Up through the taps, and two clocks later back through the samples, whose RAM is two
        // registers faster. Idle, both run on; only go sets off a real pass.
        logic run;
        logic [4:0] first;  // the first tap, on its way to P: first[4] takes over the sum so far
        logic [K_W-1:0] k;
        logic [PTR_W-1:0] x_addr;

        always_ff @(posedge clk) begin
            if (rst) run <= 1'b0;
            else run <= go[n] || (run && !go[n+1]);
            k <= go[n] ? '0 : k + 1'b1;
            if (go[n]) arm_n[n+1] <= arm_n[n];
            x_addr <= first[0] ? x_next[n] : x_next[n+1];
        end

        assign go[n+1]     = run && k == K_W'(CLKS - 1);
        assign x_next[n+1] = x_addr - 1'b1;

        logic [2*DATA_W-1:0] x_mem[DEPTH] = '{default: '0};
        logic signed [COEF_W-1:0] h_mem[ARMS<<K_W];

        initial begin
            for (int a = 0; a < ARMS; a++) begin
                for (int j = 0; j < 2 ** K_W; j++) begin
                    h_mem[(a<<K_W)+j] = COEFS[((((a<<MAC_W)+n)<<K_W)+j)*COEF_W+:COEF_W];
                end
            end
        end

        always_ff @(posedge clk) begin
            if (push) x_mem[head] <= {x_q, x_i};
            if (RELOAD && h_we && h_addr[K_W+:MAC_W] == MAC_W'(n)) begin
                h_mem[H_W'({h_addr[K_W+MAC_W+:ARM_W], h_addr[K_W-1:0]})] <= h_data;
            end
        end

        // The DSP48's registers, two on each input, M and P, after the block RAM's own h[0] and h[1]
        logic signed [DATA_W-1:0] xi, xq;
        logic signed [PRE_W-1:0] pre_i, pre_q;
        logic signed [COEF_W-1:0] h[4];
        logic signed [PRE_W+COEF_W-1:0] m_i, m_q;

        if (SYM != 0) begin : g_sym
            // Walk up from the oldest sample too, and add it to (or subtract it from) the newer one
            // that shares its coefficient. Where the two meet, the middle tap takes one sample.
            logic [PTR_W-1:0] o_addr;
            logic signed [DATA_W-1:0] oi, oq;

            always_ff @(posedge clk) begin
                o_addr <= first[0] ? o_next[n] : o_next[n+1];
                if (o_addr == x_addr) {oq, oi} <= '0;
                else {oq, oi} <= x_mem[o_addr];
                pre_i <= SYM < 0 ? xi - oi : xi + oi;
                pre_q <= SYM < 0 ? xq - oq : xq + oq;
            end

            assign o_next[n+1] = o_addr + 1'b1;
        end else begin : g_no_sym
            always_ff @(posedge clk) begin
                pre_i <= xi;
                pre_q <= xq;
            end

            assign o_next[n+1] = '0;
        end

        always_ff @(posedge clk) begin
            h        <= '{h_mem[H_W'({arm_n[n+1], k})], h[0], h[1], h[2]};
            {xq, xi} <= x_mem[x_addr];
            m_i      <= pre_i * h[3];
            m_q      <= pre_q * h[3];
            first    <= {first[3:0], k == '0};
            p_i[n+1] <= (first[4] ? p_i[n] : p_i[n+1]) + PW'(m_i);
            p_q[n+1] <= (first[4] ? p_q[n] : p_q[n+1]) + PW'(m_q);
        end
    end

    // Adding HALF rounds ties up, leaving the dropped bits all 0; clearing the LSB then makes the
    // result even. In LUTs: the DSP48's pattern detector would cost the accumulator its P feedback.
    assign y_i = OUT_W'(p_i[N_MAC] >>> SHIFT) & ~OUT_W'(SHIFT > 0 && (p_i[N_MAC] & FRAC) == '0);
    assign y_q = OUT_W'(p_q[N_MAC] >>> SHIFT) & ~OUT_W'(SHIFT > 0 && (p_q[N_MAC] & FRAC) == '0);

    always_ff @(posedge clk) begin
        assert (rst || !start || !g_mac[0].run || go[1])
        else $error("start came less than CLKS clocks after the last one");
    end

    logic [5:0] valid_sr;

    always_ff @(posedge clk) begin
        if (rst) valid_sr <= '0;
        else valid_sr <= {valid_sr[4:0], go[N_MAC]};
    end

    assign valid = valid_sr[5];

endmodule
