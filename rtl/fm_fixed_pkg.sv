package fm_fixed_pkg;
    function automatic clipped(input signed [63:0] value, input integer shift);
        reg signed [63:0] rounded;
        begin
            if (shift == 0) rounded = value;
            else if (value < 0) rounded = -(((-value) + (64'sd1 << (shift - 1))) >>> shift);
            else rounded = (value + (64'sd1 << (shift - 1))) >>> shift;
            clipped = rounded > 8388607 || rounded < -8388608;
        end
    endfunction
    // Signed rounding, nearest with ties away from zero, followed by Q1.23 saturation.
    function automatic signed [23:0] q23(input signed [63:0] value, input integer shift);
        reg signed [63:0] rounded;
        begin
            if (shift == 0) rounded = value;
            else if (value < 0) rounded = -(((-value) + (64'sd1 << (shift - 1))) >>> shift);
            else rounded = (value + (64'sd1 << (shift - 1))) >>> shift;
            if (rounded > 8388607) q23 = 24'sh7fffff;
            else if (rounded < -8388608) q23 = 24'sh800000;
            else q23 = rounded[23:0];
        end
    endfunction
endpackage
