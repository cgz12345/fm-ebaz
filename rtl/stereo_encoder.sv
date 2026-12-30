`timescale 1ns / 1ps
module stereo_encoder #(
    // 0=bypass, 50 or 75 us. Input/output are Q1.23 at 240 ksample/s.
    parameter integer PREEMPH_US = 50
) (
    input  wire               clk,
    input  wire               resetn,
    input  wire               sample_valid,
    input  wire signed [23:0] left,
    input  wire signed [23:0] right,
    output reg signed  [23:0] mpx,
    output reg                mpx_valid,
    output reg                clip_sticky
);
    import fm_fixed_pkg::*;
    localparam signed [31:0] A = (PREEMPH_US == 75) ? 32'sd310456164 : 32'sd209831695;
    reg signed [23:0] prev_l, prev_r, emph_l, emph_r;
    reg signed [55:0] current_l_product, current_r_product, previous_l_product, previous_r_product;
    reg signed [55:0] emph_now_l, emph_now_r;
    reg signed [23:0] bypass_l, bypass_r, bypass_l_d, bypass_r_d;
    reg signed [23:0] pilot_0, sub_0, pilot_1, sub_1;
    reg signed [24:0] sum_lr, diff_lr;
    reg signed [23:0] pilot, subcarrier;
    reg signed [23:0] pilot_d, sub_d;
    reg signed [47:0] stereo_product;
    reg signed [24:0] mono_d;
    reg signed [23:0] pilot_dd;
    // |9*(M+S*sin)+pilot| < 2^28. Keep /10 unsigned and bounded.
    reg signed [28:0] weighted;
    reg [27:0] magnitude, quotient;
    reg magnitude_sign, quotient_sign;
    reg  [8:0] valid_pipe;
    reg  [7:0] phase;
    wire [8:0] phase_next = {1'b0, phase} + 9'd19;
    wire [8:0] phase_double = {1'b0, phase} << 1;
    wire [7:0] sub_index = phase_double >= 240 ? phase_double - 240 : phase_double;
    wire signed [23:0] sin_p, sin_s;
    fm_sine_rom p_rom (
        .index(phase),
        .value(sin_p)
    );
    fm_sine_rom s_rom (
        .index(sub_index),
        .value(sin_s)
    );
    always @(posedge clk) begin
        if (!resetn) begin
            prev_l             <= 0;
            prev_r             <= 0;
            emph_l             <= 0;
            emph_r             <= 0;
            phase              <= 0;
            clip_sticky        <= 0;
            current_l_product  <= 0;
            current_r_product  <= 0;
            previous_l_product <= 0;
            previous_r_product <= 0;
            emph_now_l         <= 0;
            emph_now_r         <= 0;
            bypass_l           <= 0;
            bypass_r           <= 0;
            bypass_l_d         <= 0;
            bypass_r_d         <= 0;
            pilot_0            <= 0;
            sub_0              <= 0;
            pilot_1            <= 0;
            sub_1              <= 0;
            pilot              <= 0;
            subcarrier         <= 0;
            pilot_d            <= 0;
            sub_d              <= 0;
            sum_lr             <= 0;
            diff_lr            <= 0;
            stereo_product     <= 0;
            mono_d             <= 0;
            pilot_dd           <= 0;
            weighted           <= 0;
            magnitude          <= 0;
            quotient           <= 0;
            magnitude_sign     <= 0;
            quotient_sign      <= 0;
            valid_pipe         <= 0;
            mpx                <= 0;
            mpx_valid          <= 0;
        end else begin
            valid_pipe <= {valid_pipe[7:0], sample_valid};
            mpx_valid  <= valid_pipe[8];
            if (sample_valid) begin
                prev_l             <= left;
                prev_r             <= right;
                current_l_product  <= left * A;
                current_r_product  <= right * A;
                previous_l_product <= prev_l * (A - 32'sd16777216);
                previous_r_product <= prev_r * (A - 32'sd16777216);
                bypass_l           <= left;
                bypass_r           <= right;
                pilot_0            <= sin_p;
                sub_0              <= sin_s;
                phase              <= phase_next >= 240 ? phase_next - 240 : phase_next;
            end
            if (valid_pipe[0]) begin
                emph_now_l <= current_l_product - previous_l_product;
                emph_now_r <= current_r_product - previous_r_product;
                bypass_l_d <= bypass_l;
                bypass_r_d <= bypass_r;
                pilot_1    <= pilot_0;
                sub_1      <= sub_0;
            end
            if (valid_pipe[1]) begin
                emph_l     <= (PREEMPH_US == 0) ? bypass_l_d : q23(emph_now_l, 24);
                emph_r     <= (PREEMPH_US == 0) ? bypass_r_d : q23(emph_now_r, 24);
                pilot      <= pilot_1;
                subcarrier <= sub_1;
                if (PREEMPH_US != 0 && (clipped(emph_now_l, 24) || clipped(emph_now_r, 24)))
                    clip_sticky <= 1;
            end
            if (valid_pipe[2]) begin
                sum_lr  <= ($signed({emph_l[23], emph_l}) + $signed({emph_r[23], emph_r})) >>> 1;
                diff_lr <= ($signed({emph_l[23], emph_l}) - $signed({emph_r[23], emph_r})) >>> 1;
                pilot_d <= pilot;
                sub_d   <= subcarrier;
            end
            if (valid_pipe[3]) begin
                stereo_product <= diff_lr * sub_d;
                mono_d         <= sum_lr;
                pilot_dd       <= pilot_d;
            end
            if (valid_pipe[4]) weighted <= (64'sd9 * (mono_d + q23(stereo_product, 23)) + pilot_dd);
            if (valid_pipe[5]) begin
                magnitude      <= weighted < 0 ? -weighted + 29'sd5 : weighted + 29'sd5;
                magnitude_sign <= weighted[28];
            end
            if (valid_pipe[6]) begin
                quotient      <= magnitude / 28'd10;
                quotient_sign <= magnitude_sign;
            end
            if (valid_pipe[7]) begin
                mpx <= q23(
                    quotient_sign ? -$signed({1'b0, quotient}) : $signed({1'b0, quotient}), 0
                );
                if (quotient > (quotient_sign ? 28'd8388608 : 28'd8388607)) clip_sticky <= 1;
            end
        end
    end
endmodule
