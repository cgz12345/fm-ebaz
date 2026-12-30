`timescale 1ns / 1ps
module tb_fm_frequency_word;
    reg clk = 0;
    reg resetn = 0;
    reg sample_valid = 0;
    reg signed [23:0] mpx = 0;
    reg [35:0] base_num = 36'd19461570572;
    wire [31:0] fw;
    integer errors = 0;
    integer i;
    reg signed [63:0] n;
    reg [31:0] exp;

    fm_frequency_word dut (
        .clk(clk), .resetn(resetn), .sample_valid(sample_valid),
        .mpx(mpx), .base_num(base_num), .frequency_word(fw)
    );

    always #5 clk = ~clk;

    initial begin
        repeat (4) @(posedge clk);
        resetn = 1;
        @(posedge clk);
        // check reset value
        if (fw !== 32'd778462822) begin
            $display("FAIL reset value %0d", fw);
            errors = errors + 1;
        end
        for (i = 0; i < 2000; i = i + 1) begin
            if (i == 1000) base_num = 36'd22481469440; // ~100.5 MHz runtime tune
            // sweep extremes and pseudo-random values
            if (i == 0) mpx = -24'sd8388608;
            else if (i == 1) mpx = 24'sd8388607;
            else if (i == 2) mpx = 0;
            else if (i < 20) mpx = -24'sd8388608 + i * 1000000;
            else mpx = $random;
            @(negedge clk);
            sample_valid = 1;
            @(negedge clk);
            sample_valid = 0;
            // 36 more clocks then sample next cycle (50-clock cadence)
            repeat (37) @(negedge clk);
            n = $signed({28'd0, base_num}) + 64'sd2 * mpx;
            exp = n / 64'sd25;
            if (fw !== exp) begin
                $display("FAIL mpx=%0d got=%0d want=%0d", mpx, fw, exp);
                errors = errors + 1;
            end
            repeat (12) @(negedge clk);
        end
        if (errors == 0) $display("TB_PASS");
        else $display("TB_FAIL errors=%0d", errors);
        $finish;
    end
endmodule
