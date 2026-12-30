`timescale 1ns / 1ps
module fm_nco8 (
    input  wire        clk,
    input  wire        resetn,
    input  wire [31:0] frequency_word,
    output reg  [ 7:0] bits,
    output reg  [31:0] phase
);
    wire [31:0] next_phase[0:7];
    genvar lane;
    generate
        for (lane = 0; lane < 8; lane = lane + 1) begin : lanes
            assign next_phase[lane] = phase + frequency_word * (lane + 1);
            always @(posedge clk) begin
                if (!resetn) bits[lane] <= 1'b0;
                else bits[lane] <= next_phase[lane][31];
            end
        end
    endgenerate
    always @(posedge clk) begin
        if (!resetn) phase <= 0;
        else phase <= next_phase[7];
    end
endmodule
