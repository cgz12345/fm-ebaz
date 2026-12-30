`timescale 1ns / 1ps
// AXI4-Lite fed PCM feeder for the 1-bit FM transmitter (EBAZ4205 port).
//
// PS writes one 32-bit stereo PCM sample per TXDATA write (L = [15:0], R = [31:16]).
// Samples are buffered in a 1024-entry sync FIFO and streamed (AXIS) into
// fm_stereo_tx.  When CTRL.src_ps is 0 (default at reset) the feeder instead
// streams a built-in 48-sample sine LUT: L = 1 kHz, R = 2 kHz, so that the
// bitstream works stand-alone right after PL configuration (no PS software).
//
// Registers (word addresses at GP0 0x4000_0000 + offset):
//   0x00 TXDATA (WO)  push {R[31:16], L[15:0]}
//   0x04 STATUS (RO)  [0] empty [1] full [2] playing [3] underrun_sticky
//                     [4] clip_sticky [5] dsp_error [6] format_error_sticky
//                     [7] tx_locked [8] pll_locked [19:9] fifo_count
//   0x08 CTRL   (RW)  [0] mute [1] src_ps (1=PS stream, 0=built-in tone)
//                     [2] W1P: clear FIFO
//   0x0C ID     (RO)  reads 0x00000001
//   0x10 TUNE_LO (RW) BASE_NUM[31:0]
//   0x14 TUNE_HI (RW) [3:0] BASE_NUM[35:32]; writing this register commits the
//                     new frequency: BASE_NUM = 25 * 2^32 * f_c(Hz) / 480e6
//                     (keep writes to 0x14 at least ~1 us apart)
module fm_ps_feed (
    input  wire        clk,
    input  wire        resetn,

    input  wire [31:0] s_axi_awaddr,
    input  wire        s_axi_awvalid,
    output wire        s_axi_awready,
    input  wire [11:0] s_axi_awid,
    input  wire [31:0] s_axi_wdata,
    input  wire [ 3:0] s_axi_wstrb,
    input  wire        s_axi_wvalid,
    output wire        s_axi_wready,
    output reg  [ 1:0] s_axi_bresp,
    output reg         s_axi_bvalid,
    output wire [11:0] s_axi_bid,
    input  wire        s_axi_bready,
    input  wire [31:0] s_axi_araddr,
    input  wire        s_axi_arvalid,
    output reg         s_axi_arready,
    input  wire [11:0] s_axi_arid,
    output reg  [31:0] s_axi_rdata,
    output reg  [ 1:0] s_axi_rresp,
    output reg         s_axi_rvalid,
    output reg         s_axi_rlast,
    output wire [11:0] s_axi_rid,
    input  wire        s_axi_rready,

    input  wire        playing,
    input  wire        underrun_sticky,
    input  wire        clip_sticky,
    input  wire        dsp_error,
    input  wire        format_error_sticky,
    input  wire        tx_locked,
    input  wire        pll_locked,

    output wire        audio_mute,
    output wire [35:0] tune_data,
    output wire        tune_req_toggle,

    output wire [31:0] m_axis_tdata,
    output wire [ 3:0] m_axis_tkeep,
    output wire        m_axis_tlast,
    output wire        m_axis_tvalid,
    input  wire        m_axis_tready
);
    // ------------------------------------------------------------------
    // reset synchronizer (async assert, sync release)
    // ------------------------------------------------------------------
    reg [1:0] rst_sync;
    always @(posedge clk or negedge resetn) begin
        if (!resetn) rst_sync <= 2'b11;
        else         rst_sync <= {rst_sync[0], 1'b0};
    end
    wire srst = rst_sync[1];

    // ------------------------------------------------------------------
    // AXI4-Lite write channel capture
    // ------------------------------------------------------------------
    reg        aw_have;
    reg [31:0] aw_addr_q;
    reg [11:0] awid_q;
    reg        w_have;
    reg [31:0] w_data_q;
    reg [11:0] arid_q;

    // PS7 M_AXI_GP0 is an AXI3 master with non-zero transaction IDs; echo the
    // captured ID on B/R so the PS accepts the response.
    assign s_axi_bid = awid_q;
    assign s_axi_rid = arid_q;

    assign s_axi_awready = !aw_have && !s_axi_bvalid;
    assign s_axi_wready  = !w_have  && !s_axi_bvalid;
    wire wr_fire = aw_have && w_have && !s_axi_bvalid && !srst;
    wire [5:0] wr_idx = aw_addr_q[7:2];
    wire [5:0] rd_idx = s_axi_araddr[7:2];

    // ------------------------------------------------------------------
    // PCM FIFO (1024 x 32, async read via LUTRAM) + control
    // ------------------------------------------------------------------
    reg [31:0] fifo_mem [0:1023];
    reg [ 9:0] wr_ptr, rd_ptr;
    reg [10:0] fifo_count;
    reg        ctrl_mute, ctrl_src_ps;
    reg        clear_pulse;
    // Runtime carrier tuning: BASE_NUM = 25 * 2^32 * f_c / 480e6 (default 87.0 MHz)
    reg [31:0] tune_lo;
    reg [ 3:0] tune_hi;
    reg [35:0] tune_data_q;
    reg        tune_req;
    assign tune_data       = tune_data_q;
    assign tune_req_toggle = tune_req;

    wire push = wr_fire && (wr_idx == 6'h00) && (fifo_count < 11'd1024);
    wire pop  = ctrl_src_ps && (fifo_count != 11'd0) && m_axis_tready && !srst;

    always @(posedge clk) begin
        if (srst) begin
            wr_ptr <= 10'd0; rd_ptr <= 10'd0; fifo_count <= 11'd0;
        end else if (clear_pulse) begin
            wr_ptr <= 10'd0; rd_ptr <= 10'd0; fifo_count <= 11'd0;
        end else begin
            if (push) begin
                fifo_mem[wr_ptr] <= w_data_q;
                wr_ptr <= wr_ptr + 10'd1;
            end
            if (pop) rd_ptr <= rd_ptr + 10'd1;
            case ({push, pop})
                2'b10:   fifo_count <= fifo_count + 11'd1;
                2'b01:   fifo_count <= fifo_count - 11'd1;
                default: ;
            endcase
        end
    end

    // ------------------------------------------------------------------
    // Built-in test tone: 48 samples/period -> L=1 kHz, R=2 kHz at 48 kHz
    // ------------------------------------------------------------------
    reg  [5:0] tone_idx;
    wire [6:0] tone_dbl  = {tone_idx, 1'b0};
    wire [6:0] tone_idx2_7 = (tone_dbl >= 7'd48) ? (tone_dbl - 7'd48) : tone_dbl;
    wire [5:0] tone_idx2 = tone_idx2_7[5:0];

    function automatic signed [15:0] sine48(input [5:0] i);
        begin
            case (i)
                6'd0:  sine48 = 16'sd0;
                6'd1:  sine48 = 16'sd2673;
                6'd2:  sine48 = 16'sd5301;
                6'd3:  sine48 = 16'sd7837;
                6'd4:  sine48 = 16'sd10240;
                6'd5:  sine48 = 16'sd12467;
                6'd6:  sine48 = 16'sd14482;
                6'd7:  sine48 = 16'sd16248;
                6'd8:  sine48 = 16'sd17736;
                6'd9:  sine48 = 16'sd18921;
                6'd10: sine48 = 16'sd19782;
                6'd11: sine48 = 16'sd20305;
                6'd12: sine48 = 16'sd20480;
                6'd13: sine48 = 16'sd20305;
                6'd14: sine48 = 16'sd19782;
                6'd15: sine48 = 16'sd18921;
                6'd16: sine48 = 16'sd17736;
                6'd17: sine48 = 16'sd16248;
                6'd18: sine48 = 16'sd14482;
                6'd19: sine48 = 16'sd12467;
                6'd20: sine48 = 16'sd10240;
                6'd21: sine48 = 16'sd7837;
                6'd22: sine48 = 16'sd5301;
                6'd23: sine48 = 16'sd2673;
                6'd24: sine48 = 16'sd0;
                6'd25: sine48 = -16'sd2673;
                6'd26: sine48 = -16'sd5301;
                6'd27: sine48 = -16'sd7837;
                6'd28: sine48 = -16'sd10240;
                6'd29: sine48 = -16'sd12467;
                6'd30: sine48 = -16'sd14482;
                6'd31: sine48 = -16'sd16248;
                6'd32: sine48 = -16'sd17736;
                6'd33: sine48 = -16'sd18921;
                6'd34: sine48 = -16'sd19782;
                6'd35: sine48 = -16'sd20305;
                6'd36: sine48 = -16'sd20480;
                6'd37: sine48 = -16'sd20305;
                6'd38: sine48 = -16'sd19782;
                6'd39: sine48 = -16'sd18921;
                6'd40: sine48 = -16'sd17736;
                6'd41: sine48 = -16'sd16248;
                6'd42: sine48 = -16'sd14482;
                6'd43: sine48 = -16'sd12467;
                6'd44: sine48 = -16'sd10240;
                6'd45: sine48 = -16'sd7837;
                6'd46: sine48 = -16'sd5301;
                6'd47: sine48 = -16'sd2673;
                default: sine48 = 16'sd0;
            endcase
        end
    endfunction

    wire signed [15:0] tone_l = sine48(tone_idx);
    wire signed [15:0] tone_r = sine48(tone_idx2);

    assign m_axis_tdata  = ctrl_src_ps ? fifo_mem[rd_ptr] : {tone_r, tone_l};
    assign m_axis_tkeep  = 4'hF;
    assign m_axis_tlast  = 1'b0;
    assign m_axis_tvalid = ctrl_src_ps ? (fifo_count != 11'd0) : 1'b1;
    assign audio_mute    = ctrl_mute;

    wire tone_xfer = !ctrl_src_ps && m_axis_tready && !srst;
    always @(posedge clk) begin
        if (srst) tone_idx <= 6'd0;
        else if (tone_xfer) tone_idx <= (tone_idx == 6'd47) ? 6'd0 : tone_idx + 6'd1;
    end

    // ------------------------------------------------------------------
    // AXI4-Lite handshake / register file
    // ------------------------------------------------------------------
    always @(posedge clk) begin
        if (srst) begin
            aw_have      <= 1'b0;
            aw_addr_q    <= 32'd0;
            awid_q       <= 12'd0;
            arid_q       <= 12'd0;
            w_have       <= 1'b0;
            w_data_q     <= 32'd0;
            s_axi_bvalid <= 1'b0;
            s_axi_bresp  <= 2'b00;
            s_axi_arready<= 1'b1;
            s_axi_rvalid <= 1'b0;
            s_axi_rlast  <= 1'b0;
            s_axi_rdata  <= 32'd0;
            s_axi_rresp  <= 2'b00;
            ctrl_mute    <= 1'b0;
            ctrl_src_ps  <= 1'b0;
            clear_pulse  <= 1'b0;
            tune_lo      <= 32'd2281701388;  // 19461570572 & 0xFFFFFFFF
            tune_hi      <= 4'd4;            // 19461570572 >> 32
            tune_data_q  <= 36'd19461570572;
            tune_req     <= 1'b0;
        end else begin
            clear_pulse <= 1'b0;
            if (s_axi_awready && s_axi_awvalid) begin
                aw_have   <= 1'b1;
                aw_addr_q <= s_axi_awaddr;
                awid_q    <= s_axi_awid;
            end
            if (s_axi_wready && s_axi_wvalid) begin
                w_have   <= 1'b1;
                w_data_q <= s_axi_wdata;
            end
            if (wr_fire) begin
                aw_have      <= 1'b0;
                w_have       <= 1'b0;
                s_axi_bvalid <= 1'b1;
                s_axi_bresp  <= 2'b00;
                case (wr_idx)
                    6'h02: begin // CTRL at 0x08
                        ctrl_mute   <= w_data_q[0];
                        ctrl_src_ps <= w_data_q[1];
                        if (w_data_q[2]) clear_pulse <= 1'b1;
                    end
                    6'h04: tune_lo <= w_data_q;          // 0x10 TUNE_LO
                    6'h05: begin                         // 0x14 TUNE_HI: commit
                        tune_hi     <= w_data_q[3:0];
                        tune_data_q <= {w_data_q[3:0], tune_lo};
                        tune_req    <= ~tune_req;
                    end
                    default: ;
                endcase
            end else if (s_axi_bvalid && s_axi_bready) begin
                s_axi_bvalid <= 1'b0;
            end

            if (s_axi_arready && s_axi_arvalid) begin
                s_axi_arready <= 1'b0;
                s_axi_rvalid  <= 1'b1;
                s_axi_rlast   <= 1'b1;
                s_axi_rresp   <= 2'b00;
                arid_q        <= s_axi_arid;
                case (rd_idx)
                    6'h01: s_axi_rdata <= {
                        12'd0,
                        fifo_count,
                        pll_locked,
                        tx_locked,
                        format_error_sticky,
                        dsp_error,
                        clip_sticky,
                        underrun_sticky,
                        playing,
                        (fifo_count == 11'd1024),
                        (fifo_count == 11'd0)
                    };
                    6'h02: s_axi_rdata <= {30'd0, ctrl_src_ps, ctrl_mute};
                    6'h03: s_axi_rdata <= 32'd1;
                    6'h04: s_axi_rdata <= tune_lo;
                    6'h05: s_axi_rdata <= {28'd0, tune_hi};
                    default: s_axi_rdata <= 32'd0;
                endcase
            end
            if (s_axi_rvalid && s_axi_rready) begin
                s_axi_rvalid  <= 1'b0;
                s_axi_rlast   <= 1'b0;
                s_axi_arready <= 1'b1;
            end
        end
    end
endmodule
