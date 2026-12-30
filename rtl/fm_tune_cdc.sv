`timescale 1ns / 1ps
// Quasi-static 36-bit bus CDC with toggle handshake (src clk -> dst clk).
// Source writes data_src and flips req_toggle (at most once every few us);
// dst synchronizes the toggle through 2 FFs and captures the (stable) data
// when it observes a change.  Reset value = 87.000 MHz base numerator.
module fm_tune_cdc (
    input  wire        clk_src,
    input  wire        rst_src_n,
    input  wire [35:0] data_src,
    input  wire        req_toggle,
    input  wire        clk_dst,
    input  wire        rst_dst_n,
    output reg  [35:0] data_dst
);
    localparam [35:0] DEFAULT_BASE = 36'd19461570572;

    reg req_d1, req_d2, ack_dst;
    always @(posedge clk_dst or negedge rst_dst_n) begin
        if (!rst_dst_n) begin
            req_d1   <= 1'b0;
            req_d2   <= 1'b0;
            ack_dst  <= 1'b0;
            data_dst <= DEFAULT_BASE;
        end else begin
            req_d1 <= req_toggle;
            req_d2 <= req_d1;
            if (req_d2 != ack_dst) begin
                data_dst <= data_src;
                ack_dst  <= req_d2;
            end
        end
    end
    // clk_src / rst_src_n are kept for interface symmetry; the toggle is
    // registered in the source domain by the AXI-Lite register block.
    wire unused_ok = clk_src & rst_src_n;
endmodule
