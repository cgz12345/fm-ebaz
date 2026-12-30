`timescale 1ns / 1ps
// S16LE stereo: left in low half, right in high half. No packet buffering.
module axis_pcm_rx (
    input  wire        clk,
    input  wire        resetn,
    input  wire [31:0] s_data,
    input  wire [ 3:0] s_keep,
    input  wire        s_last,
    input  wire        s_valid,
    output wire        s_ready,
    output wire [31:0] m_data,
    output wire [ 3:0] m_keep,
    output wire        m_last,
    output wire        m_valid,
    input  wire        m_ready,
    output reg         format_error_sticky,
    output reg  [31:0] packet_count,
    output reg  [31:0] format_error_count
);
    assign s_ready = resetn && m_ready;
    assign m_valid = resetn && s_valid;
    assign m_data  = (s_keep == 4'hf) ? s_data : 32'd0;
    assign m_keep  = 4'hf;
    assign m_last  = s_last;
    always @(posedge clk) begin
        if (!resetn) begin
            packet_count        <= 0;
            format_error_count  <= 0;
            format_error_sticky <= 0;
        end else if (s_valid && s_ready) begin
            if (s_last && packet_count != 32'hffffffff) packet_count <= packet_count + 1'b1;
            if (s_keep != 4'hf) begin
                format_error_sticky <= 1;
                if (format_error_count != 32'hffffffff)
                    format_error_count <= format_error_count + 1'b1;
            end
        end
    end
endmodule
