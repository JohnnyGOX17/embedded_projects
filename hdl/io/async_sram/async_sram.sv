// Asynchronous 8-bit SRAM as 32-bit memory on a pipelined Wishbone bus, one access at a time: the next strobe may only
// come after the acknowledge. Timed for a 10 ns SRAM at up to 120 MHz: 2 cycles per byte read, 3 per byte written.
// Pin timing needs constraints: see README.md.
module async_sram #(
    parameter int ADDR_W = 19  // SRAM address bits
) (
    input logic clk,
    input logic rst,  // synchronous, active-high
    input logic wb_stb,
    input logic wb_we,
    input logic [ADDR_W-1:0] wb_adr,  // bytes; the low 2 bits are ignored
    input logic [3:0] wb_sel,  // bytes not selected are skipped, and undefined in wb_dat_r
    input logic [31:0] wb_dat_w,
    output logic [31:0] wb_dat_r,
    output logic wb_ack,
    // to the pins; the SRAM's chip enable is always on
    (* IOB = "TRUE" *) output logic [ADDR_W-1:0] sram_a,
    (* IOB = "TRUE" *) output logic [7:0] sram_dq_o,
    output logic sram_dq_oe,  // drive the data pins
    input logic [7:0] sram_dq_i,
    (* IOB = "TRUE" *) output logic sram_oe_n,
    (* IOB = "TRUE" *) output logic sram_we_n
);

    logic [ADDR_W-3:0] word;
    logic [31:0] wdata;
    logic we;
    logic [3:0] todo;  // bytes left
    logic [1:0] lane, phase;  // the byte on the pins, and the cycle within it
    logic busy, byte_end, word_end;

    (* IOB = "TRUE" *) logic [7:0] dq;  // the data pins, sampled
    logic [1:0] rd_vld, rd_last;  // the byte that dq will hold in [0] 2 cycles, [1] 1 cycle
    logic [1:0] rd_lane[2];

    always_comb begin
        lane = 2'd3;
        for (int i = 2; i >= 0; i--) if (todo[i]) lane = 2'(i);
    end
    assign busy = todo != 0;
    assign byte_end = busy && phase == (we ? 2'd2 : 2'd1);
    assign word_end = byte_end && $onehot(todo);

    always_ff @(posedge clk) begin
        dq <= sram_dq_i;

        // write: address and data, then the WE pulse, then a cycle of hold
        sram_dq_oe <= busy && we;
        sram_we_n <= !(busy && we && phase == 1);
        sram_oe_n <= !(busy && !we);
        if (busy) begin
            sram_a <= {word, lane};
            sram_dq_o <= wdata[8*lane+:8];
            phase <= byte_end ? 2'd0 : phase + 1'b1;
            if (byte_end) todo[lane] <= 1'b0;
        end

        // read: dq takes the byte 2 cycles after sram_a changes, and wb_dat_r 1 after that
        rd_vld  <= {rd_vld[0], byte_end && !we};
        rd_last <= {rd_last[0], word_end};
        rd_lane <= '{lane, rd_lane[0]};
        if (rd_vld[1]) wb_dat_r[8*rd_lane[1]+:8] <= dq;

        wb_ack <= (word_end && we) || (rd_vld[1] && rd_last[1]) || (wb_stb && wb_sel == 0);
        if (wb_stb) begin
            word <= wb_adr[ADDR_W-1:2];
            wdata <= wb_dat_w;
            we <= wb_we;
            todo <= wb_sel;
            phase <= '0;
        end

        if (rst) begin
            todo <= '0;
            rd_vld <= '0;
            wb_ack <= 1'b0;
            sram_dq_oe <= 1'b0;
            sram_we_n <= 1'b1;
            sram_oe_n <= 1'b1;
        end
    end

endmodule
