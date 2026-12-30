`timescale 1ns / 1ps
module fm_serializer (
    input  wire       clk_240,
    input  wire       clk_60,
    input  wire       resetn,
    input  wire [7:0] bits,
    output wire       rf
);
    OSERDESE2 #(
        .DATA_RATE_OQ  ("DDR"),
        .DATA_RATE_TQ  ("SDR"),
        .DATA_WIDTH    (8),
        .SERDES_MODE   ("MASTER"),
        .TRISTATE_WIDTH(1),
        .INIT_OQ       (0),
        .SRVAL_OQ      (0)
    ) ser (
        .CLK      (clk_240),
        .CLKDIV   (clk_60),
        .RST      (!resetn),
        .OCE      (1'b1),
        .D1       (bits[0]),
        .D2       (bits[1]),
        .D3       (bits[2]),
        .D4       (bits[3]),
        .D5       (bits[4]),
        .D6       (bits[5]),
        .D7       (bits[6]),
        .D8       (bits[7]),
        .OQ       (rf),
        .OFB      (),
        .TQ       (),
        .TFB      (),
        .SHIFTOUT1(),
        .SHIFTOUT2(),
        .SHIFTIN1 (1'b0),
        .SHIFTIN2 (1'b0),
        .T1       (1'b0),
        .T2       (1'b0),
        .T3       (1'b0),
        .T4       (1'b0),
        .TCE      (1'b0),
        .TBYTEIN  (1'b0),
        .TBYTEOUT ()
    );
endmodule
