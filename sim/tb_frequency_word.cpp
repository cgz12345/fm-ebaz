#include "Vfm_frequency_word.h"
#include "verilated.h"
#include <cstdio>
#include <cstdint>

static void tick(Vfm_frequency_word* t) {
    t->clk = 1; t->eval();
    t->clk = 0; t->eval();
}

int main() {
    Vfm_frequency_word* t = new Vfm_frequency_word;
    t->clk = 0; t->resetn = 0; t->sample_valid = 0; t->mpx = 0;
    t->eval();
    for (int i = 0; i < 4; i++) tick(t);
    t->resetn = 1; tick(t);
    if (t->frequency_word != 778462822u) {
        printf("FAIL reset value %u\n", t->frequency_word);
        return 1;
    }
    int errors = 0;
    for (int i = 0; i < 2000; i++) {
        int32_t m;
        if (i == 0) m = -8388608;
        else if (i == 1) m = 8388607;
        else if (i == 2) m = 0;
        else if (i < 20) m = (int32_t)((((int64_t)(-8388608 + i * 1000000) + 8388608) % 16777216) - 8388608);
        else m = (int32_t)((i * 2654435761u) % 16777216u) - 8388608;
        int64_t n = 19461570572LL + 2LL * m;
        uint32_t expect = (uint32_t)(n / 25);
        t->mpx = (uint32_t)m & 0xFFFFFF;
        t->sample_valid = 1;
        tick(t);
        t->sample_valid = 0;
        for (int k = 0; k < 37; k++) tick(t);
        if (t->frequency_word != expect) {
            if (errors < 10)
                printf("FAIL mpx=%d got=%u want=%u\n", m, t->frequency_word, expect);
            errors++;
        }
        for (int k = 0; k < 12; k++) tick(t);
    }
    printf(errors == 0 ? "TB_PASS\n" : "TB_FAIL errors=%d\n", errors);
    delete t;
    return 0;
}
