// CMOD A7 base design: the NCO at 1 Hz "breathes" led[0] (sin) and led[1] (cos) through
// first-order delta-sigma modulators, so the two LEDs fade a quarter period apart.
module top (
    input  logic       sysclk,  // 12 MHz
    output logic [1:0] led,
    output logic       led0_r,
    output logic       led0_g,
    output logic       led0_b
);

    logic signed [15:0] cos_out, sin_out;
    logic [15:0] sin_acc = '0, cos_acc = '0;

    nco u_nco (
        .clk      (sysclk),
        .rst      (1'b0),
        .en       (1'b1),
        .phase_inc(32'd358),  // 1 Hz: 2**32 / 12e6
        .valid    (),
        .cos_out,
        .sin_out
    );

    // offset binary (x + 2**15) into the accumulator; the carry out is the LED's pulse density
    always_ff @(posedge sysclk) begin
        {led[0], sin_acc} <= sin_acc + {~sin_out[15], sin_out[14:0]};
        {led[1], cos_acc} <= cos_acc + {~cos_out[15], cos_out[14:0]};
    end

    assign {led0_r, led0_g, led0_b} = '1;  // RGB off

endmodule
