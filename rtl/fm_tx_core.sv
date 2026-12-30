`timescale 1ns / 1ps
module fm_tx_core #(
    parameter integer START_LEVEL = 1024,
    parameter integer PREEMPH_US  = 50
) (
    input  wire        axis_clk,
    input  wire        axis_resetn,
    input  wire        clk_60,
    input  wire        tx_resetn,
    input  wire        mute,
    input  wire [35:0] base_num,
    input  wire [31:0] s_axis_tdata,
    input  wire [ 3:0] s_axis_tkeep,
    input  wire        s_axis_tlast,
    input  wire        s_axis_tvalid,
    output wire        s_axis_tready,
    output wire [ 7:0] rf_bits,
    output wire        playing,
    output wire        underrun_sticky,
    output wire        format_error_sticky,
    output wire        dsp_error,
    output wire [31:0] packet_count,
    output wire [31:0] format_error_count,
    output wire [31:0] underrun_events,
    output wire [31:0] silence_frames,
    output wire [31:0] played_frames,
    output wire [31:0] frequency_word,
    output wire        clip_sticky
);
    wire [31:0] clean_data, fifo_data, read_count, write_count;
    wire [3:0] clean_keep, fifo_keep;
    wire clean_last, clean_valid, clean_ready, fifo_last, fifo_valid, fifo_ready;
    axis_pcm_rx receiver (
        .clk                (axis_clk),
        .resetn             (axis_resetn),
        .s_data             (s_axis_tdata),
        .s_keep             (s_axis_tkeep),
        .s_last             (s_axis_tlast),
        .s_valid            (s_axis_tvalid),
        .s_ready            (s_axis_tready),
        .m_data             (clean_data),
        .m_keep             (clean_keep),
        .m_last             (clean_last),
        .m_valid            (clean_valid),
        .m_ready            (clean_ready),
        .format_error_sticky(format_error_sticky),
        .packet_count       (packet_count),
        .format_error_count (format_error_count)
    );
    pcm_async_fifo fifo (
        .s_clk      (axis_clk),
        .s_resetn   (axis_resetn),
        .m_clk      (clk_60),
        .s_data     (clean_data),
        .s_keep     (clean_keep),
        .s_last     (clean_last),
        .s_valid    (clean_valid),
        .s_ready    (clean_ready),
        .m_data     (fifo_data),
        .m_keep     (fifo_keep),
        .m_last     (fifo_last),
        .m_valid    (fifo_valid),
        .m_ready    (fifo_ready),
        .read_count (read_count),
        .write_count(write_count)
    );
    wire signed [23:0] l, r;
    wire sample_valid;
    audio_playout #(
        .START_LEVEL(START_LEVEL)
    ) playout (
        .clk            (clk_60),
        .resetn         (tx_resetn),
        .mute           (mute),
        .s_data         (fifo_data),
        .s_valid        (fifo_valid),
        .s_ready        (fifo_ready),
        .fifo_level     (read_count),
        .left           (l),
        .right          (r),
        .sample_valid   (sample_valid),
        .playing        (playing),
        .underrun_sticky(underrun_sticky),
        .underrun_events(underrun_events),
        .silence_frames (silence_frames),
        .played_frames  (played_frames)
    );
    wire signed [23:0] mpx;
    wire mpx_valid;
    stereo_dsp #(
        .PREEMPH_US(PREEMPH_US)
    ) dsp (
        .clk           (clk_60),
        .resetn        (tx_resetn),
        .left          (l),
        .right         (r),
        .sample_valid  (sample_valid),
        .base_num      (base_num),
        .frequency_word(frequency_word),
        .dsp_error     (dsp_error),
        .mpx_sample    (mpx),
        .mpx_valid     (mpx_valid),
        .clip_sticky   (clip_sticky)
    );
    wire [31:0] phase;
    fm_nco8 nco (
        .clk           (clk_60),
        .resetn        (tx_resetn),
        .frequency_word(frequency_word),
        .bits          (rf_bits),
        .phase         (phase)
    );
endmodule
