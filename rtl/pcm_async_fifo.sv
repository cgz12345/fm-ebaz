`timescale 1ns / 1ps
// Async AXIS FIFO: XPM FIFO (xpm_fifo_async, Block RAM, 4096 x 37, FWFT).
// 37 bits = {tlast, tkeep[3:0], tdata[31:0]}.
// Original 1bitFM used "AXI4-Stream Data FIFO v2.0"; this is the equivalent
// XPM implementation used for the EBAZ4205 / Vivado 2021.1 port.
module pcm_async_fifo (
    input  wire        s_clk,
    input  wire        s_resetn,
    input  wire        m_clk,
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
    output wire [31:0] read_count,
    output wire [31:0] write_count
);
    wire        wr_full, rd_empty;
    wire [36:0] rd_dout;
    wire [12:0] rd_cnt, wr_cnt;
    wire [36:0] din = {s_last, s_keep, s_data};

    assign s_ready   = s_resetn && !wr_full;
    wire   wr_en     = s_valid && s_ready;
    assign m_valid   = !rd_empty;
    wire   rd_en     = m_valid && m_ready;
    assign {m_last, m_keep, m_data} = rd_dout;

    xpm_fifo_async #(
        .FIFO_MEMORY_TYPE    ("block"),
        .ECC_MODE            ("no_ecc"),
        .RELATED_CLOCKS      (0),
        .SIM_ASSERT_CHK      (0),
        .CASCADE_HEIGHT      (0),
        .FIFO_WRITE_DEPTH    (4096),
        .WRITE_DATA_WIDTH    (37),
        .WR_DATA_COUNT_WIDTH (13),
        .PROG_FULL_THRESH    (10),
        .FULL_RESET_VALUE    (0),
        .USE_ADV_FEATURES    ("0707"),
        .READ_MODE           ("fwft"),
        .FIFO_READ_LATENCY   (0),
        .READ_DATA_WIDTH     (37),
        .RD_DATA_COUNT_WIDTH (13),
        .PROG_EMPTY_THRESH   (10),
        .DOUT_RESET_VALUE    ("0"),
        .CDC_SYNC_STAGES     (3),
        .WAKEUP_TIME         (0)
    ) fifo_inst (
        .sleep         (1'b0),
        .rst           (!s_resetn),
        .wr_clk        (s_clk),
        .wr_en         (wr_en),
        .din           (din),
        .full          (wr_full),
        .prog_full     (),
        .wr_data_count (wr_cnt),
        .overflow      (),
        .wr_rst_busy   (),
        .almost_full   (),
        .wr_ack        (),
        .rd_clk        (m_clk),
        .rd_en         (rd_en),
        .dout          (rd_dout),
        .empty         (rd_empty),
        .prog_empty    (),
        .rd_data_count (rd_cnt),
        .underflow     (),
        .rd_rst_busy   (),
        .almost_empty  (),
        .data_valid    (),
        .injectsbiterr (1'b0),
        .injectdbiterr (1'b0),
        .sbiterr       (),
        .dbiterr       ()
    );

    assign read_count  = {19'd0, rd_cnt};
    assign write_count = {19'd0, wr_cnt};
endmodule
