// Complex mixer: shifts I/Q samples in frequency with an NCO tone, one sample per clock.
//   DOWN=1: out = in * conj(nco), shifting the spectrum by -f (as in a DDC)
//   DOWN=0: out = in * nco,       shifting the spectrum by +f (as in a DUC)
//   f = phase_inc / 2**PHASE_W cycles per sample; phase_inc may be negative (two's complement)
// Unity gain with one bit of headroom, so no input can overflow. No filtering or rate change.
// Bit-exact model: python/src/dsplib/mixer.py
module mixer #(
    parameter bit DOWN = 1'b1,  // 1: down-convert, 0: up-convert
    parameter bit REAL_ONLY = 1'b0,  // compute i_out only (e.g. for a real DAC); q_out is 0
    parameter int NUM_MULT = 4,  // 4 or 3 DSP48s per complex multiply; REAL_ONLY takes 2
    parameter int IN_W = 16,  // i_in/q_in width
    parameter int OUT_W = IN_W + 1,  // i_out/q_out width; input full scale is 2**(OUT_W-2)
    parameter int NCO_W = 16,  // NCO sample width
    parameter int PHASE_W = 32,  // NCO phase accumulator width
    parameter int ADDR_W = 10,  // NCO quarter-wave ROM address width
    parameter bit DITHER = 1'b0  // NCO phase dither
) (
    input  logic                      clk,
    input  logic                      rst,        // synchronous, active-high; phase returns to 0
    input  logic                      en,         // a sample is on the inputs
    input  logic signed [   IN_W-1:0] i_in,
    input  logic signed [   IN_W-1:0] q_in,
    input  logic        [PHASE_W-1:0] phase_inc,  // frequency tuning word
    output logic                      valid,      // 9 cycles after en, or 11 with NUM_MULT=3
    output logic signed [  OUT_W-1:0] i_out,
    output logic signed [  OUT_W-1:0] q_out
);

    localparam int NCO_LATENCY = 5;  // nco.sv LATENCY

    logic nco_valid;
    logic signed [NCO_W-1:0] nco_cos, nco_sin;

    nco #(
        .PHASE_W(PHASE_W),
        .ADDR_W (ADDR_W),
        .OUT_W  (NCO_W),
        .DITHER (DITHER)
    ) u_nco (
        .clk,
        .rst,
        .en,
        .phase_inc,
        .valid  (nco_valid),
        .cos_out(nco_cos),
        .sin_out(nco_sin)
    );

    // Line each sample up with its own NCO sample
    logic signed [IN_W-1:0] i_d[NCO_LATENCY], q_d[NCO_LATENCY];

    always_ff @(posedge clk) begin
        i_d <= '{i_in, i_d[0], i_d[1], i_d[2], i_d[3]};
        q_d <= '{q_in, q_d[0], q_d[1], q_d[2], q_d[3]};
    end

    cmult #(
        .A_W      (IN_W),
        .B_W      (NCO_W),
        .SHIFT    (IN_W + NCO_W - OUT_W),
        .OUT_W    (OUT_W),
        .NUM_MULT (NUM_MULT),
        .CONJ_B   (DOWN),
        .REAL_ONLY(REAL_ONLY)
    ) u_mix (
        .clk,
        .rst,
        .en (nco_valid),
        .a_i(i_d[NCO_LATENCY-1]),
        .a_q(q_d[NCO_LATENCY-1]),
        .b_i(nco_cos),
        .b_q(nco_sin),
        .valid,
        .p_i(i_out),
        .p_q(q_out)
    );

endmodule
