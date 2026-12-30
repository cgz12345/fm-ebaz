`timescale 1ns / 1ps
module stereo_dsp #(
    parameter integer PREEMPH_US = 50
) (
    input  wire               clk,
    input  wire               resetn,
    input  wire signed [23:0] left,
    input  wire signed [23:0] right,
    input  wire               sample_valid,
    input  wire        [35:0] base_num,
    output wire        [31:0] frequency_word,
    output reg                dsp_error,
    output reg signed  [23:0] mpx_sample,
    output reg                mpx_valid,
    output wire               clip_sticky
);
    import fm_fixed_pkg::*;
    // Audio-only gain 1/4 (-12.04 dB), +6.02 dB over the original 1/8.
    // Pilot amplitude and the final +/-75 kHz frequency mapping are unchanged.
    localparam integer INPUT_GAIN_SHIFT = 2;
    reg [7:0] audio_count;
    reg [5:0] mpx_count;
    wire audio_tick = audio_count == 249;
    wire mpx_tick = mpx_count == 49;
    wire l_ready, r_ready, l_valid, r_valid;
    wire [47:0] l_data, r_data, interp_data;
    wire audio_take = audio_tick && l_valid && r_valid;
    wire interp_ready, interp_valid;
    reg audio_started, mpx_started;
    reg signed [23:0] l_hold, r_hold;
    reg l_pending, r_pending;
    audio_interp_ip l_fir (
        .aclk              (clk),
        .aresetn           (resetn),
        .s_axis_data_tdata (l_hold),
        .s_axis_data_tvalid(l_pending),
        .s_axis_data_tready(l_ready),
        .m_axis_data_tdata (l_data),
        .m_axis_data_tvalid(l_valid),
        .m_axis_data_tready(audio_take)
    );
    audio_interp_ip r_fir (
        .aclk              (clk),
        .aresetn           (resetn),
        .s_axis_data_tdata (r_hold),
        .s_axis_data_tvalid(r_pending),
        .s_axis_data_tready(r_ready),
        .m_axis_data_tdata (r_data),
        .m_axis_data_tvalid(r_valid),
        .m_axis_data_tready(audio_take)
    );
    wire signed [23:0] encoded;
    wire encoded_valid;
    wire encoder_clip;
    reg fir_clip;
    reg signed [23:0] l_q, r_q;
    reg audio_take_d;
    assign clip_sticky = encoder_clip || fir_clip;
    stereo_encoder #(
        .PREEMPH_US(PREEMPH_US)
    ) encoder (
        .clk         (clk),
        .resetn      (resetn),
        .left        (l_q),
        .right       (r_q),
        .sample_valid(audio_take_d),
        .mpx         (encoded),
        .mpx_valid   (encoded_valid),
        .clip_sticky (encoder_clip)
    );
    reg signed [23:0] encoded_hold;
    reg encoded_pending;
    mpx_interp_ip mpx_fir (
        .aclk              (clk),
        .aresetn           (resetn),
        .s_axis_data_tdata (encoded_hold),
        .s_axis_data_tvalid(encoded_pending),
        .s_axis_data_tready(interp_ready),
        .m_axis_data_tdata (interp_data),
        .m_axis_data_tvalid(interp_valid),
        .m_axis_data_tready(mpx_tick)
    );
    fm_frequency_word mapper (
        .clk           (clk),
        .resetn        (resetn),
        .mpx           (mpx_sample),
        .sample_valid  (mpx_valid),
        .base_num      (base_num),
        .frequency_word(frequency_word)
    );
    always @(posedge clk) begin
        if (!resetn) begin
            audio_count     <= 0;
            mpx_count       <= 0;
            dsp_error       <= 0;
            fir_clip        <= 0;
            audio_started   <= 0;
            mpx_started     <= 0;
            mpx_sample      <= 0;
            mpx_valid       <= 0;
            l_pending       <= 0;
            r_pending       <= 0;
            l_hold          <= 0;
            r_hold          <= 0;
            encoded_pending <= 0;
            encoded_hold    <= 0;
            l_q             <= 0;
            r_q             <= 0;
            audio_take_d    <= 0;
        end else begin
            audio_take_d <= audio_take;
            audio_count <= audio_tick ? 0 : audio_count + 1'b1;
            mpx_count   <= mpx_tick ? 0 : mpx_count + 1'b1;
            if (l_pending && l_ready) l_pending <= 0;
            if (r_pending && r_ready) r_pending <= 0;
            if (sample_valid) begin
                if ((l_pending && !l_ready) || (r_pending && !r_ready)) dsp_error <= 1;
                l_hold    <= q23(left, INPUT_GAIN_SHIFT);
                r_hold    <= q23(right, INPUT_GAIN_SHIFT);
                l_pending <= 1;
                r_pending <= 1;
            end
            if (encoded_pending && interp_ready) encoded_pending <= 0;
            if (encoded_valid) begin
                if (encoded_pending && !interp_ready) dsp_error <= 1;
                encoded_hold    <= encoded;
                encoded_pending <= 1;
            end
            if (audio_take) begin
                audio_started <= 1;
                l_q <= q23($signed(l_data[46:0]), 21);
                r_q <= q23($signed(r_data[46:0]), 21);
                if (clipped($signed(l_data[46:0]), 21) || clipped($signed(r_data[46:0]), 21))
                    fir_clip <= 1;
            end
            if (audio_tick && audio_started && (!l_valid || !r_valid)) dsp_error <= 1;
            mpx_valid <= mpx_tick && interp_valid;
            if (mpx_tick && interp_valid) begin
                mpx_started <= 1;
                mpx_sample  <= q23($signed(interp_data[45:0]), 21);
                if (clipped($signed(interp_data[45:0]), 21)) fir_clip <= 1;
            end
            if (mpx_tick && mpx_started && !interp_valid) dsp_error <= 1;
        end
    end
endmodule
