`timescale 1ns / 1ps
module audio_playout #(
    parameter integer SAMPLE_DIV  = 1250,
    parameter integer START_LEVEL = 1024
) (
    input  wire              clk,
    input  wire              resetn,
    input  wire              mute,
    input  wire       [31:0] s_data,
    input  wire              s_valid,
    output wire              s_ready,
    input  wire       [31:0] fifo_level,
    output reg signed [23:0] left,
    output reg signed [23:0] right,
    output reg               sample_valid,
    output reg               playing,
    output reg               underrun_sticky,
    output reg        [31:0] underrun_events,
    output reg        [31:0] silence_frames,
    output reg        [31:0] played_frames
);
    localparam integer CW = (SAMPLE_DIV > 1) ? $clog2(SAMPLE_DIV) : 1;
    reg [CW-1:0] counter;
    reg [7:0] gain;
    wire tick = (counter == SAMPLE_DIV - 1);
    wire [7:0] next_gain = mute ? ((gain != 0) ? gain-1'b1 : 8'd0) :
                                          ((gain < 128) ? gain+1'b1 : 8'd128);
    wire signed [31:0] left_product = $signed(s_data[15:0]) * $signed({1'b0, next_gain});
    wire signed [31:0] right_product = $signed(s_data[31:16]) * $signed({1'b0, next_gain});
    assign s_ready = resetn && playing && tick;
    always @(posedge clk) begin
        if (!resetn) begin
            counter         <= 0;
            gain            <= 0;
            left            <= 0;
            right           <= 0;
            sample_valid    <= 0;
            playing         <= 0;
            underrun_sticky <= 0;
            underrun_events <= 0;
            silence_frames  <= 0;
            played_frames   <= 0;
        end else begin
            sample_valid <= 0;
            if (!playing && fifo_level >= START_LEVEL) playing <= 1;
            if (tick) begin
                counter      <= 0;
                sample_valid <= 1;
                if (playing && s_valid) begin
                    // PCM /2^15 * gain/128 -> signed Q1.23.
                    left  <= left_product <<< 1;
                    right <= right_product <<< 1;
                    gain  <= next_gain;
                    if (played_frames != 32'hffffffff) played_frames <= played_frames + 1'b1;
                end else begin
                    left  <= 0;
                    right <= 0;
                    gain  <= 0;
                    if (silence_frames != 32'hffffffff) silence_frames <= silence_frames + 1'b1;
                    if (playing) begin
                        playing         <= 0;
                        underrun_sticky <= 1;
                        if (underrun_events != 32'hffffffff)
                            underrun_events <= underrun_events + 1'b1;
                    end
                end
            end else counter <= counter + 1'b1;
        end
    end
endmodule
