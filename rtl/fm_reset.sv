`timescale 1ns / 1ps
module fm_reset (
    input  wire clk_100,
    input  wire clk_60,
    input  wire resetn,
    input  wire locked,
    output wire axis_resetn,
    output wire tx_resetn
);
    wire acquired;
    xpm_cdc_async_rst #(
        .DEST_SYNC_FF   (4),
        .RST_ACTIVE_HIGH(0)
    ) lock_sync (
        .src_arst (resetn && locked),
        .dest_clk (clk_60),
        .dest_arst(acquired)
    );
    reg [5:0] hold_count;
    reg released;
    always @(posedge clk_60 or negedge acquired) begin
        if (!acquired) begin
            hold_count <= 0;
            released   <= 0;
        end else begin
            if (!(&hold_count)) hold_count <= hold_count + 1'b1;
            else released <= 1;
        end
    end
    xpm_cdc_async_rst #(
        .DEST_SYNC_FF   (4),
        .RST_ACTIVE_HIGH(0)
    ) axis_sync (
        .src_arst (released),
        .dest_clk (clk_100),
        .dest_arst(axis_resetn)
    );
    xpm_cdc_async_rst #(
        .DEST_SYNC_FF   (4),
        .RST_ACTIVE_HIGH(0)
    ) tx_sync (
        .src_arst (released),
        .dest_clk (clk_60),
        .dest_arst(tx_resetn)
    );
endmodule
