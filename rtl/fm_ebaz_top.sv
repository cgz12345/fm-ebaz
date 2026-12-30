// EBAZ4205 (XC7Z010CLG400-1) top: Zynq PS7 (hard block) + 1bitFM transmitter in PL.
//
// Clocking: PS FCLK_CLK0 = 50 MHz -> clk_wiz (100 / 60 / 240 MHz),
// same MMCM ratios as the upstream 1bitFM clk_global IP.
// Audio in: PS userspace writes 32-bit stereo PCM words to M_AXI_GP0 (AXI-Lite).
// RF out:   single PL IO pin rf_out (constraints/fm_ebaz.xdc).
`timescale 1ns / 1ps
module fm_ebaz_top (
    inout  wire [53:0] MIO,
    inout  wire        DDR_CAS_n,
    inout  wire        DDR_CKE,
    inout  wire        DDR_Clk_n,
    inout  wire        DDR_Clk,
    inout  wire        DDR_CS_n,
    inout  wire        DDR_DRSTB,
    inout  wire        DDR_ODT,
    inout  wire        DDR_RAS_n,
    inout  wire        DDR_WEB,
    inout  wire [ 2:0] DDR_BankAddr,
    inout  wire [14:0] DDR_Addr,
    inout  wire        DDR_VRN,
    inout  wire        DDR_VRP,
    inout  wire [ 3:0] DDR_DM,
    inout  wire [31:0] DDR_DQ,
    inout  wire [ 3:0] DDR_DQS_n,
    inout  wire [ 3:0] DDR_DQS,
    inout  wire        PS_SRSTB,
    inout  wire        PS_CLK,
    inout  wire        PS_PORB,
    output wire        rf_out,
    output wire        led_locked
);
    wire FCLK_CLK0;
    wire FCLK_RESET0_N;

    // ------------------------------------------------------------------
    // PS7 hard block: M_AXI_GP0 master (AXI-Lite to PL), FCLK0 50 MHz
    // ------------------------------------------------------------------
    wire [11:0] s_axi_awid, s_axi_bid, s_axi_arid, s_axi_rid;
    wire [31:0] s_axi_awaddr;
    wire        s_axi_awvalid;
    wire        s_axi_awready;
    wire [31:0] s_axi_wdata;
    wire [ 3:0] s_axi_wstrb;
    wire        s_axi_wvalid;
    wire        s_axi_wready;
    wire [ 1:0] s_axi_bresp;
    wire        s_axi_bvalid;
    wire        s_axi_bready;
    wire [31:0] s_axi_araddr;
    wire        s_axi_arvalid;
    wire        s_axi_arready;
    wire [31:0] s_axi_rdata;
    wire [ 1:0] s_axi_rresp;
    wire        s_axi_rvalid;
    wire        s_axi_rlast;
    wire        s_axi_rready;

    processing_system7_0 ps7_inst (
        .M_AXI_GP0_ARVALID  (s_axi_arvalid),
        .M_AXI_GP0_AWVALID  (s_axi_awvalid),
        .M_AXI_GP0_BREADY   (s_axi_bready),
        .M_AXI_GP0_RREADY   (s_axi_rready),
        .M_AXI_GP0_WLAST    (),
        .M_AXI_GP0_WVALID   (s_axi_wvalid),
        .M_AXI_GP0_ARID     (s_axi_arid),
        .M_AXI_GP0_AWID     (s_axi_awid),
        .M_AXI_GP0_WID      (),
        .M_AXI_GP0_ARBURST  (),
        .M_AXI_GP0_ARLOCK   (),
        .M_AXI_GP0_ARSIZE   (),
        .M_AXI_GP0_AWBURST  (),
        .M_AXI_GP0_AWLOCK   (),
        .M_AXI_GP0_AWSIZE   (),
        .M_AXI_GP0_ARPROT   (),
        .M_AXI_GP0_AWPROT   (),
        .M_AXI_GP0_ARADDR   (s_axi_araddr),
        .M_AXI_GP0_AWADDR   (s_axi_awaddr),
        .M_AXI_GP0_WDATA    (s_axi_wdata),
        .M_AXI_GP0_ARCACHE  (),
        .M_AXI_GP0_ARLEN    (),
        .M_AXI_GP0_ARQOS    (),
        .M_AXI_GP0_AWCACHE  (),
        .M_AXI_GP0_AWLEN    (),
        .M_AXI_GP0_AWQOS    (),
        .M_AXI_GP0_WSTRB    (s_axi_wstrb),
        .M_AXI_GP0_ACLK     (FCLK_CLK0),
        .M_AXI_GP0_ARREADY  (s_axi_arready),
        .M_AXI_GP0_AWREADY  (s_axi_awready),
        .M_AXI_GP0_BVALID   (s_axi_bvalid),
        .M_AXI_GP0_RLAST    (s_axi_rlast),
        .M_AXI_GP0_RVALID   (s_axi_rvalid),
        .M_AXI_GP0_WREADY   (s_axi_wready),
        .M_AXI_GP0_BID      (s_axi_bid),
        .M_AXI_GP0_RID      (s_axi_rid),
        .M_AXI_GP0_BRESP    (s_axi_bresp),
        .M_AXI_GP0_RRESP    (s_axi_rresp),
        .M_AXI_GP0_RDATA    (s_axi_rdata),
        .FCLK_CLK0          (FCLK_CLK0),
        .FCLK_RESET0_N      (FCLK_RESET0_N),
        .MIO                (MIO),
        .DDR_CAS_n          (DDR_CAS_n),
        .DDR_CKE            (DDR_CKE),
        .DDR_Clk_n          (DDR_Clk_n),
        .DDR_Clk            (DDR_Clk),
        .DDR_CS_n           (DDR_CS_n),
        .DDR_DRSTB          (DDR_DRSTB),
        .DDR_ODT            (DDR_ODT),
        .DDR_RAS_n          (DDR_RAS_n),
        .DDR_WEB            (DDR_WEB),
        .DDR_BankAddr       (DDR_BankAddr),
        .DDR_Addr           (DDR_Addr),
        .DDR_VRN            (DDR_VRN),
        .DDR_VRP            (DDR_VRP),
        .DDR_DM             (DDR_DM),
        .DDR_DQ             (DDR_DQ),
        .DDR_DQS_n          (DDR_DQS_n),
        .DDR_DQS            (DDR_DQS),
        .PS_SRSTB           (PS_SRSTB),
        .PS_CLK             (PS_CLK),
        .PS_PORB            (PS_PORB)
    );

    // ------------------------------------------------------------------
    // MMCM: 50 MHz -> 100 / 60 / 240 MHz
    // ------------------------------------------------------------------
    wire clk_100, clk_60, clk_240, locked;
    clk_global clocks (
        .clk_in1 (FCLK_CLK0),
        .resetn  (FCLK_RESET0_N),
        .locked  (locked),
        .clk_out1(clk_100),
        .clk_out2(clk_60),
        .clk_out3(clk_240)
    );
    assign led_locked = locked;

    // ------------------------------------------------------------------
    // PS-fed PCM feeder / tone generator
    // ------------------------------------------------------------------
    wire [31:0] axis_tdata;
    wire [ 3:0] axis_tkeep;
    wire        axis_tlast, axis_tvalid, axis_tready;
    wire        mute;
    wire        playing, underrun_sticky, clip_sticky, dsp_error,
                format_error_sticky, tx_locked;
    wire [35:0] tune_data_src, base_num_60;
    wire        tune_req_toggle;

    fm_ps_feed feed (
        .clk                (clk_100),
        .resetn             (FCLK_RESET0_N),
        .s_axi_awaddr       (s_axi_awaddr),
        .s_axi_awvalid      (s_axi_awvalid),
        .s_axi_awready      (s_axi_awready),
        .s_axi_awid         (s_axi_awid),
        .s_axi_wdata        (s_axi_wdata),
        .s_axi_wstrb        (s_axi_wstrb),
        .s_axi_wvalid       (s_axi_wvalid),
        .s_axi_wready       (s_axi_wready),
        .s_axi_bresp        (s_axi_bresp),
        .s_axi_bvalid       (s_axi_bvalid),
        .s_axi_bid          (s_axi_bid),
        .s_axi_bready       (s_axi_bready),
        .s_axi_araddr       (s_axi_araddr),
        .s_axi_arvalid      (s_axi_arvalid),
        .s_axi_arready      (s_axi_arready),
        .s_axi_arid         (s_axi_arid),
        .s_axi_rdata        (s_axi_rdata),
        .s_axi_rresp        (s_axi_rresp),
        .s_axi_rvalid       (s_axi_rvalid),
        .s_axi_rlast        (s_axi_rlast),
        .s_axi_rid          (s_axi_rid),
        .s_axi_rready       (s_axi_rready),
        .playing            (playing),
        .underrun_sticky    (underrun_sticky),
        .clip_sticky        (clip_sticky),
        .dsp_error          (dsp_error),
        .format_error_sticky(format_error_sticky),
        .tx_locked          (tx_locked),
        .pll_locked         (locked),
        .audio_mute         (mute),
        .tune_data          (tune_data_src),
        .tune_req_toggle    (tune_req_toggle),
        .m_axis_tdata       (axis_tdata),
        .m_axis_tkeep       (axis_tkeep),
        .m_axis_tlast       (axis_tlast),
        .m_axis_tvalid      (axis_tvalid),
        .m_axis_tready      (axis_tready)
    );

    // ------------------------------------------------------------------
    // Runtime carrier tuning word: PS (100 MHz) -> TX (60 MHz) handshake CDC
    // ------------------------------------------------------------------
    fm_tune_cdc tune_cdc (
        .clk_src    (clk_100),
        .rst_src_n  (FCLK_RESET0_N),
        .data_src   (tune_data_src),
        .req_toggle (tune_req_toggle),
        .clk_dst    (clk_60),
        .rst_dst_n  (FCLK_RESET0_N),
        .data_dst   (base_num_60)
    );

    // ------------------------------------------------------------------
    // FM transmitter core + OSERDESE2 serializer
    // ------------------------------------------------------------------
    fm_stereo_tx tx (
        .s_axis_aclk         (clk_100),
        .s_axis_aresetn      (FCLK_RESET0_N),
        .tx_clk              (clk_60),
        .ser_clk             (clk_240),
        .clk_locked          (locked),
        .tx_enable           (1'b1),
        .audio_mute          (mute),
        .base_num            (base_num_60),
        .s_axis_audio_tdata  (axis_tdata),
        .s_axis_audio_tkeep  (axis_tkeep),
        .s_axis_audio_tlast  (axis_tlast),
        .s_axis_audio_tvalid (axis_tvalid),
        .s_axis_audio_tready (axis_tready),
        .rf_out              (rf_out),
        .tx_locked           (tx_locked),
        .playing             (playing),
        .underrun_sticky     (underrun_sticky),
        .clip_sticky         (clip_sticky),
        .format_error_sticky (format_error_sticky),
        .dsp_error           (dsp_error)
    );
endmodule
