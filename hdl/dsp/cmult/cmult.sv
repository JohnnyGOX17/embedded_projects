// Complex multiplier with convergent rounding, one sample per clock, mapped onto DSP48s.
//   p = round(a * b / 2**SHIFT), or round(a * conj(b) / 2**SHIFT) with CONJ_B=1
// Ties round to even, so rounding adds no DC bias. It happens inside the DSP48s: the half-LSB
// constant enters the first adder of each sum and the pattern detector flags ties, leaving one
// LUT per output to clear a tie's LSB. Conjugation only swaps DSP48 adds and subtracts.
//   NUM_MULT=4: two cascaded DSP48 pairs, 4 cycles
//   NUM_MULT=3: one DSP48 fewer, more FFs, 6 cycles; bit-identical results
// Bit-exact model: python/src/dsplib/cmult.py
module cmult #(
    parameter int A_W = 16,  // one DSP48E1 per multiply up to 25 (NUM_MULT=4) or 18 (3) bits
    parameter int B_W = 16,  // one DSP48E1 per multiply up to 18 bits
    parameter int SHIFT = 15,  // product LSBs to round off
    parameter int OUT_W = A_W + B_W + 1 - SHIFT,  // the default holds any product; less can wrap
    parameter int NUM_MULT = 4,  // 4 or 3; REAL_ONLY always takes 2
    parameter bit CONJ_B = 1'b0,  // multiply by conj(b)
    parameter bit REAL_ONLY = 1'b0  // compute p_i only; p_q is 0
) (
    input  logic                    clk,
    input  logic                    rst,    // synchronous, active-high; clears valid only
    input  logic                    en,     // a sample is on the inputs
    input  logic signed [  A_W-1:0] a_i,
    input  logic signed [  A_W-1:0] a_q,
    input  logic signed [  B_W-1:0] b_i,
    input  logic signed [  B_W-1:0] b_q,
    output logic                    valid,  // LATENCY cycles after en
    output logic signed [OUT_W-1:0] p_i,
    output logic signed [OUT_W-1:0] p_q
);

    localparam bit THREE = NUM_MULT == 3 && !REAL_ONLY;
    localparam int LATENCY = THREE ? 6 : 4;  // keep in sync with test_cmult.py
    localparam int PW = A_W + B_W + 1;  // full-precision product width
    localparam logic signed [PW-1:0] HALF = (PW'(1) <<< SHIFT) >>> 1;
    localparam logic [PW-1:0] FRAC = (PW'(1) << SHIFT) - PW'(1);  // mask of the bits rounded off

    if (NUM_MULT != 3 && NUM_MULT != 4) begin : g_bad_num_mult
        $error("NUM_MULT must be 3 or 4");
    end
    if (SHIFT < 0 || SHIFT >= A_W + B_W) begin : g_bad_shift
        $error("need 0 <= SHIFT < A_W + B_W");
    end

    logic signed [PW-1:0] sum[2];  // {Re, Im} of the product, plus HALF

    if (THREE) begin : g_mult3
        // Re = a_i * (b_i - b_q) + k and Im = a_q * (b_i + b_q) + k, sharing k = (a_i - a_q) * b_q.
        // conj(b) flips the sign of every b_q.
        logic signed [A_W-1:0] ai[4], aq[4];
        logic signed [B_W-1:0] bi[3], bq[3];
        logic signed [A_W:0] a_diff;
        logic signed [PW-1:0] k_m, k_p;

        always_ff @(posedge clk) begin
            ai     <= '{a_i, ai[0], ai[1], ai[2]};
            aq     <= '{a_q, aq[0], aq[1], aq[2]};
            bi     <= '{b_i, bi[0], bi[1]};
            bq     <= '{b_q, bq[0], bq[1]};
            a_diff <= ai[0] - aq[0];
            k_m    <= PW'(a_diff) * PW'(bq[1]);
            k_p    <= CONJ_B ? HALF - k_m : HALF + k_m;
        end

        for (genvar n = 0; n < 2; n++) begin : g_out
            logic signed [B_W:0] b_sum;
            logic signed [PW-1:0] m, k_c;

            always_ff @(posedge clk) begin
                b_sum <= (n == 0) ^ CONJ_B ? bi[2] - bq[2] : bi[2] + bq[2];
                m     <= PW'(b_sum) * PW'(n == 0 ? ai[3] : aq[3]);
                k_c   <= k_p;
            end
            assign sum[n] = m + k_c;
        end
    end else begin : g_mult4
        // Re = a_i * b_i - a_q * b_q and Im = a_q * b_i + a_i * b_q; conj(b) swaps the - and +
        logic signed [A_W-1:0] ai[2], aq[2];
        logic signed [B_W-1:0] bi, bq[2];

        always_ff @(posedge clk) begin
            ai <= '{a_i, ai[0]};
            aq <= '{a_q, aq[0]};
            bi <= b_i;
            bq <= '{b_q, bq[0]};
        end

        for (genvar n = 0; n < (REAL_ONLY ? 1 : 2); n++) begin : g_out
            logic signed [PW-1:0] m0, m1, p0;

            always_ff @(posedge clk) begin
                m0 <= PW'(n == 0 ? ai[0] : aq[0]) * PW'(bi);
                p0 <= m0 + HALF;
                m1 <= PW'(n == 0 ? aq[1] : ai[1]) * PW'(bq[1]);
            end
            assign sum[n] = (n == 0) ^ CONJ_B ? p0 - m1 : p0 + m1;
        end
        if (REAL_ONLY) begin : g_no_im
            assign sum[1] = '0;
        end
    end

    // Adding HALF and dropping SHIFT bits rounds ties up; a tie leaves those bits all 0, and
    // clearing the LSB then makes it even. p and tie are the DSP48's PREG and PATTERNDETECT.
    logic signed [PW-1:0] p[2];
    logic tie[2];

    always_ff @(posedge clk) begin
        for (int n = 0; n < 2; n++) begin
            p[n]   <= sum[n];
            tie[n] <= SHIFT > 0 && (sum[n] & FRAC) == '0;
        end
    end

    assign p_i = OUT_W'(p[0] >>> SHIFT) & ~OUT_W'(tie[0]);
    assign p_q = OUT_W'(p[1] >>> SHIFT) & ~OUT_W'(tie[1]);

    logic [LATENCY-1:0] valid_sr;

    always_ff @(posedge clk) begin
        if (rst) valid_sr <= '0;
        else valid_sr <= {valid_sr[LATENCY-2:0], en};
    end

    assign valid = valid_sr[LATENCY-1];

endmodule
