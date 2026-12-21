// Pipelined CORDIC with gain compensation, one sample per clock.
//   VECTORING=0 (rotation):  (x_out, y_out) = (x_in, y_in) rotated by z_in;   z_out -> 0
//   VECTORING=1 (vectoring): x_out = |(x_in, y_in)|, y_out -> 0, z_out = z_in + atan2(y_in, x_in)
// Angles are unsigned PHASE_W-bit fractions of a turn (2**PHASE_W = 360 deg), as for the NCO.
// Outputs are one bit wider than the inputs, so no input vector can overflow them.
// Bit-exact model: python/src/dsplib/cordic.py
module cordic #(
    parameter int W = 16,  // x_in/y_in width; x_out/y_out are W+1 bits
    parameter int PHASE_W = 32,  // angle width
    parameter int ITERATIONS = W + 2,  // micro-rotations; W+2 keeps errors under ~1 LSB
    parameter bit VECTORING = 1'b0
) (
    input  logic                      clk,
    input  logic                      rst,    // synchronous, active-high; clears valid only
    input  logic                      en,     // a sample is on the inputs
    input  logic signed [      W-1:0] x_in,
    input  logic signed [      W-1:0] y_in,
    input  logic        [PHASE_W-1:0] z_in,
    output logic                      valid,  // ITERATIONS + 4 cycles after en
    output logic signed [        W:0] x_out,
    output logic signed [        W:0] y_out,
    output logic        [PHASE_W-1:0] z_out
);

    localparam int N = ITERATIONS;
    localparam int G = $clog2(N) + 2;  // fractional guard bits
    localparam int XW = W + 2 + G;  // 2 integer guard bits: K * sqrt(2) < 2.33
    localparam int CS = W + 1;  // gain-compensation constant's fraction bits
    localparam int PW = XW + CS + 1;  // product width
    localparam int LATENCY = N + 4;  // keep in sync with test_cordic.py
    localparam real PI = 3.141592653589793;

    if (N < 1 || N >= PHASE_W || W < 2) begin : g_bad_params
        $error("need 1 <= ITERATIONS < PHASE_W and W >= 2");
    end

    // round(atan(2**-i) / (2*pi) * 2**PHASE_W): stage i's angle step
    function automatic logic [PHASE_W-1:0] atan_step(int i);
        return PHASE_W'(longint'($floor($atan(2.0 ** (-i)) / (2 * PI) * 2.0 ** PHASE_W + 0.5)));
    endfunction

    // round(2**CS / K), K = prod(sqrt(1 + 2**-2i)): cancels the micro-rotations' gain
    function automatic logic signed [CS:0] comp_const();
        real k = 1.0;
        for (int i = 0; i < N; i++) k = k * $sqrt(1.0 + 2.0 ** (-2 * i));
        return (CS + 1)'(longint'($floor(2.0 ** CS / k + 0.5)));
    endfunction

    localparam logic signed [CS:0] C = comp_const();

    logic signed [XW-1:0] x[N+1], y[N+1];  // G fractional bits
    logic [PHASE_W-1:0] z[N+1];

    // Stage 0: the micro-rotations reach +-99.9 deg, so negate x, y and add 180 deg to z when
    // the vector (vectoring) or the angle (rotation) lies outside +-90 deg.
    logic flip;
    logic signed [XW-1:0] x_in_g, y_in_g;
    assign flip   = VECTORING ? x_in[W-1] : z_in[PHASE_W-1] ^ z_in[PHASE_W-2];
    assign x_in_g = XW'(x_in) <<< G;
    assign y_in_g = XW'(y_in) <<< G;

    always_ff @(posedge clk) begin
        x[0] <= flip ? -x_in_g : x_in_g;
        y[0] <= flip ? -y_in_g : y_in_g;
        z[0] <= {z_in[PHASE_W-1] ^ flip, z_in[PHASE_W-2:0]};
    end

    // Stages 1..N: micro-rotation i by +-atan(2**-i), toward z = 0 (rotation) or y = 0 (vectoring)
    for (genvar i = 0; i < N; i++) begin : g_stage
        localparam logic [PHASE_W-1:0] ATAN = atan_step(i);
        logic ccw;  // rotate counter-clockwise
        assign ccw = VECTORING ? y[i][XW-1] : !z[i][PHASE_W-1];

        always_ff @(posedge clk) begin
            x[i+1] <= ccw ? x[i] - (y[i] >>> i) : x[i] + (y[i] >>> i);
            y[i+1] <= ccw ? y[i] + (x[i] >>> i) : y[i] - (x[i] >>> i);
            z[i+1] <= ccw ? z[i] - ATAN : z[i] + ATAN;
        end
    end

    // Stages N+1..N+3: multiply by 1/K and round to W+1 bits, one DSP48 each for x and y with
    // AREG, MREG and PREG. x_a/y_a keep Vivado from pulling the last micro-rotation into the
    // DSP's pre-adder, which leaves its A input unregistered and misses 250 MHz.
    localparam logic signed [PW-1:0] ROUND = PW'(1) <<< (G + CS - 1);
    logic signed [XW-1:0] x_a, y_a;
    logic signed [PW-1:0] x_m, y_m, x_p, y_p;
    logic [PHASE_W-1:0] z_d[2];

    always_ff @(posedge clk) begin
        x_a   <= x[N];
        y_a   <= y[N];
        x_m   <= PW'(x_a) * PW'(C);
        y_m   <= PW'(y_a) * PW'(C);
        x_p   <= x_m + ROUND;
        y_p   <= y_m + ROUND;
        z_d   <= '{z[N], z_d[0]};
        z_out <= z_d[1];
    end

    assign x_out = x_p[G+CS+:W+1];
    assign y_out = y_p[G+CS+:W+1];

    logic [LATENCY-1:0] valid_sr;

    always_ff @(posedge clk) begin
        if (rst) valid_sr <= '0;
        else valid_sr <= {valid_sr[LATENCY-2:0], en};
    end

    assign valid = valid_sr[LATENCY-1];

endmodule
