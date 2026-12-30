#include "Vfm_ps_feed.h"
#include "verilated.h"
#include <cstdio>
#include <cstdint>

static Vfm_ps_feed* t;
static int errors = 0;

static void tick() { t->clk = 1; t->eval(); t->clk = 0; t->eval(); }

static bool axi_write(uint32_t addr, uint32_t data, uint16_t id) {
    t->s_axi_awaddr = addr; t->s_axi_awid = id; t->s_axi_awvalid = 1;
    t->s_axi_wdata = data; t->s_axi_wstrb = 0xF; t->s_axi_wvalid = 1;
    t->s_axi_bready = 0;
    bool aw_done = false, w_done = false;
    int guard = 0;
    while ((!aw_done || !w_done) && guard++ < 200) {
        bool awr = t->s_axi_awready, wr = t->s_axi_wready;
        tick();
        if (awr) { aw_done = true; t->s_axi_awvalid = 0; }
        if (wr)  { w_done = true;  t->s_axi_wvalid = 0; }
    }
    if (!aw_done || !w_done) { printf("write handshake timeout\n"); return false; }
    guard = 0;
    while (!t->s_axi_bvalid && guard++ < 200) tick();
    if (!t->s_axi_bvalid) { printf("no bvalid\n"); return false; }
    if (t->s_axi_bid != id) { printf("BAD BID got=%u want=%u\n", t->s_axi_bid, id); errors++; }
    if (t->s_axi_bresp != 0) { printf("BAD BRESP\n"); errors++; }
    t->s_axi_bready = 1; tick(); t->s_axi_bready = 0;
    if (t->s_axi_bvalid) { printf("bvalid stuck\n"); errors++; }
    return true;
}

static uint32_t axi_read(uint32_t addr, uint16_t id) {
    t->s_axi_araddr = addr; t->s_axi_arid = id; t->s_axi_arvalid = 1;
    t->s_axi_rready = 0;
    int guard = 0;
    bool ar_done = false;
    while (!ar_done && guard++ < 200) {
        bool arr = t->s_axi_arready;
        tick();
        if (arr) { ar_done = true; t->s_axi_arvalid = 0; }
    }
    guard = 0;
    while (!t->s_axi_rvalid && guard++ < 200) tick();
    if (!t->s_axi_rvalid) { printf("no rvalid\n"); errors++; return 0; }
    if (t->s_axi_rid != id) { printf("BAD RID got=%u want=%u\n", t->s_axi_rid, id); errors++; }
    if (!t->s_axi_rlast) { printf("RLAST not set\n"); errors++; }
    if (t->s_axi_rresp != 0) { printf("BAD RRESP\n"); errors++; }
    uint32_t v = t->s_axi_rdata;
    t->s_axi_rready = 1; tick(); t->s_axi_rready = 0;
    if (t->s_axi_rvalid) { printf("rvalid stuck\n"); errors++; }
    return v;
}

int main() {
    t = new Vfm_ps_feed;
    t->clk = 0; t->eval();
    t->resetn = 0;
    t->s_axi_awvalid = 0; t->s_axi_wvalid = 0; t->s_axi_arvalid = 0;
    t->s_axi_bready = 0; t->s_axi_rready = 0;
    t->s_axi_awaddr = 0; t->s_axi_wdata = 0; t->s_axi_wstrb = 0; t->s_axi_araddr = 0;
    t->s_axi_awid = 0; t->s_axi_arid = 0;
    t->m_axis_tready = 1;
    t->playing = 0; t->underrun_sticky = 0; t->clip_sticky = 0;
    t->dsp_error = 0; t->format_error_sticky = 0; t->tx_locked = 1; t->pll_locked = 1;
    for (int i = 0; i < 5; i++) tick();
    t->resetn = 1;
    for (int i = 0; i < 5; i++) tick();

    // ID register read with a non-zero AXI ID (echo test)
    uint32_t id = axi_read(0x4000000C, 0x5A7);
    if (id != 1) { printf("ID reg = %u want 1\n", id); errors++; }

    // Built-in tone: m_axis_tvalid is 1, data walks 48-sample LUT
    if (!t->m_axis_tvalid) { printf("tone not valid\n"); errors++; }

    // Switch to PS source, clear FIFO
    axi_write(0x40000008, 0x6, 0x123);
    tick();
    uint32_t st = axi_read(0x40000004, 0x0FF);
    if ((st & 1) == 0) { printf("fifo not empty after clear: %08x\n", st); errors++; }

    // Push 10 samples with consumer stalled
    t->m_axis_tready = 0;
    for (uint32_t i = 0; i < 10; i++)
        axi_write(0x40000000, 0x12340000u + i, 0x77);
    st = axi_read(0x40000004, 0x001);
    uint32_t cnt = (st >> 9) & 0x7FF;
    if (cnt != 10) { printf("fifo_count = %u want 10\n", cnt); errors++; }
    if ((st & 1) != 0) { printf("empty set with count 10\n"); errors++; }
    if ((st & 2) != 0) { printf("full set with count 10\n"); errors++; }

    // Drain and verify order
    for (uint32_t i = 0; i < 10; i++) {
        if (!t->m_axis_tvalid) { printf("valid low at %u\n", i); errors++; }
        if (t->m_axis_tdata != 0x12340000u + i) {
            printf("data[%u] = %08x want %08x\n", i, t->m_axis_tdata, 0x12340000u + i);
            errors++;
        }
        t->m_axis_tready = 1; tick(); t->m_axis_tready = 0;
    }
    st = axi_read(0x40000004, 0x001);
    if ((st & 1) == 0) { printf("not empty after drain: %08x\n", st); errors++; }
    if (t->m_axis_tvalid) { printf("valid still high after drain\n"); errors++; }

    // Mute control
    axi_write(0x40000008, 0x1, 0x1);
    if (!t->audio_mute) { printf("mute not set\n"); errors++; }
    axi_write(0x40000008, 0x0, 0x1);
    if (t->audio_mute) { printf("mute not cleared\n"); errors++; }

    printf(errors == 0 ? "TB_PASS\n" : "TB_FAIL errors=%d\n", errors);
    delete t;
    return 0;
}
