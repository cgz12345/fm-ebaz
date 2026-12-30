`timescale 1ns / 1ps
// 32-bit NCO tuning word for 87.000 MHz +/- 75 kHz deviation (default base):
//   frequency_word = floor(2^32 * (f_c + 75e3*mpx/2^23) / 480e6)
//                  = floor((BASE_NUM + 2*mpx) / 25)
// with BASE_NUM = 25 * 2^32 * f_c / 480e6  (87 MHz -> 19461570572).
//
// BASE_NUM is runtime programmable (base_num, written by PS over AXI-Lite and
// handshaked into the 60 MHz domain by fm_tune_cdc); the default after reset is
// the upstream 87.000 MHz constant.
//
// Upstream evaluates the /25 as a single-cycle combinational divider, which
// fails timing at 60 MHz on the -1 part.  Here the exact same division is
// done serially (36 restoring steps, one per clock).  mpx_valid is only
// asserted once per 50 clocks (1.2 MHz), so the 37-clock latency is hidden.
module fm_frequency_word (
    input  wire               clk,
    input  wire               resetn,
    input  wire               sample_valid,
    input  wire signed [23:0] mpx,
    input  wire        [35:0] base_num,
    output reg         [31:0] frequency_word
);
    localparam [31:0] RESET_WORD = 32'd778462822;

    wire [35:0] mpx_ext   = {{12{mpx[23]}}, mpx};
    wire [35:0] numerator = base_num + {mpx_ext[34:0], 1'b0};

    reg        busy;
    reg [ 5:0] count;
    reg [35:0] dividend;   // remaining dividend bits, MSB first
    reg [ 4:0] remainder;  // 0..24
    reg [35:0] quotient;

    wire [5:0] rem_next = {remainder, dividend[35]};   // 0..49
    wire       q_bit    = (rem_next >= 6'd25);
    wire [4:0] rem_kept = q_bit ? (rem_next - 6'd25) : rem_next[4:0];

    always @(posedge clk) begin
        if (!resetn) begin
            busy           <= 1'b0;
            count          <= 6'd0;
            dividend       <= 36'd0;
            remainder      <= 5'd0;
            quotient       <= 36'd0;
            frequency_word <= RESET_WORD;
        end else if (sample_valid) begin
            busy      <= 1'b1;
            count     <= 6'd36;
            dividend  <= numerator;
            remainder <= 5'd0;
            quotient  <= 36'd0;
        end else if (busy) begin
            remainder <= rem_kept;
            quotient  <= {quotient[34:0], q_bit};
            dividend  <= {dividend[34:0], 1'b0};
            count     <= count - 6'd1;
            if (count == 6'd1) begin
                busy           <= 1'b0;
                frequency_word <= {quotient[30:0], q_bit};
            end
        end
    end
endmodule
