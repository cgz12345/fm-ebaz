`timescale 1ns / 1ps
// Reusable wrapper; all control/status ports use the AXIS clock domain.
module fm_stereo_tx #(
    parameter integer START_LEVEL = 1024,
    PREEMPH_US = 50
) (
    input  wire        s_axis_aclk,
    input  wire        s_axis_aresetn,
    input  wire        tx_clk,
    input  wire        ser_clk,
    input  wire        clk_locked,
    input  wire        tx_enable,
    input  wire        audio_mute,
    input  wire [35:0] base_num,
    input  wire [31:0] s_axis_audio_tdata,
    input  wire [ 3:0] s_axis_audio_tkeep,
    input  wire        s_axis_audio_tlast,
    input  wire        s_axis_audio_tvalid,
    output wire        s_axis_audio_tready,
    output wire        rf_out,
    output wire        tx_locked,
    output wire        playing,
    output wire        underrun_sticky,
    output wire        clip_sticky,
    output wire        format_error_sticky,
    output wire        dsp_error
);
    wire aresetn, tresetn, mute;
    fm_reset reset_control (
        .clk_100    (s_axis_aclk),
        .clk_60     (tx_clk),
        .resetn     (s_axis_aresetn && tx_enable),
        .locked     (clk_locked),
        .axis_resetn(aresetn),
        .tx_resetn  (tresetn)
    );
    xpm_cdc_single #(
        .DEST_SYNC_FF (4),
        .SRC_INPUT_REG(0)
    ) mute_sync (
        .src_clk (s_axis_aclk),
        .src_in  (audio_mute),
        .dest_clk(tx_clk),
        .dest_out(mute)
    );
    wire [7:0] bits;
    wire p, u, c, e;
    fm_tx_core #(
        .START_LEVEL(START_LEVEL),
        .PREEMPH_US (PREEMPH_US)
    ) core (
        .axis_clk           (s_axis_aclk),
        .axis_resetn        (aresetn),
        .clk_60             (tx_clk),
        .tx_resetn          (tresetn),
        .mute               (mute),
        .base_num           (base_num),
        .s_axis_tdata       (s_axis_audio_tdata),
        .s_axis_tkeep       (s_axis_audio_tkeep),
        .s_axis_tlast       (s_axis_audio_tlast),
        .s_axis_tvalid      (s_axis_audio_tvalid),
        .s_axis_tready      (s_axis_audio_tready),
        .rf_bits            (bits),
        .playing            (p),
        .underrun_sticky    (u),
        .clip_sticky        (c),
        .dsp_error          (e),
        .format_error_sticky(format_error_sticky),
        .packet_count       (),
        .format_error_count (),
        .underrun_events    (),
        .silence_frames     (),
        .played_frames      (),
        .frequency_word     ()
    );
    xpm_cdc_single #(
        .DEST_SYNC_FF (4),
        .SRC_INPUT_REG(0)
    ) status_p (
        .src_clk (tx_clk),
        .src_in  (p),
        .dest_clk(s_axis_aclk),
        .dest_out(playing)
    );
    xpm_cdc_single #(
        .DEST_SYNC_FF (4),
        .SRC_INPUT_REG(0)
    ) status_u (
        .src_clk (tx_clk),
        .src_in  (u),
        .dest_clk(s_axis_aclk),
        .dest_out(underrun_sticky)
    );
    xpm_cdc_single #(
        .DEST_SYNC_FF (4),
        .SRC_INPUT_REG(0)
    ) status_c (
        .src_clk (tx_clk),
        .src_in  (c),
        .dest_clk(s_axis_aclk),
        .dest_out(clip_sticky)
    );
    xpm_cdc_single #(
        .DEST_SYNC_FF (4),
        .SRC_INPUT_REG(0)
    ) status_e (
        .src_clk (tx_clk),
        .src_in  (e),
        .dest_clk(s_axis_aclk),
        .dest_out(dsp_error)
    );
    xpm_cdc_single #(
        .DEST_SYNC_FF (4),
        .SRC_INPUT_REG(0)
    ) status_lock (
        .src_clk (tx_clk),
        .src_in  (tresetn),
        .dest_clk(s_axis_aclk),
        .dest_out(tx_locked)
    );
    fm_serializer serializer (
        .clk_240(ser_clk),
        .clk_60 (tx_clk),
        .resetn (tresetn),
        .bits   (bits),
        .rf     (rf_out)
    );
endmodule
