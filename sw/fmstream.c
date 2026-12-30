/*
 * fmstream - stream raw 48 kHz stereo S16LE PCM from the Zynq PS into the
 * 1bitFM PL transmitter over M_AXI_GP0 (AXI-Lite at 0x4000_0000).
 *
 * Usage:
 *   fmstream <file.pcm> [loop|-]
 *
 * PCM format: interleaved L,R signed 16-bit little-endian at 48000 Hz.
 * Word written to TXDATA:  w = L | (R << 16)   (L in [15:0], R in [31:16]).
 *
 * Registers:
 *   0x00 TXDATA (WO)  push one stereo sample word
 *   0x04 STATUS (RO)  [0] empty [1] full [2] playing [3] underrun_sticky
 *                     [4] clip [5] dsp_error [6] format_error [7] tx_locked
 *                     [8] pll_locked [19:9] fifo_count
 *   0x08 CTRL   (RW)  [0] mute [1] src_ps (1 = PS stream) [2] clear FIFO
 *
 * Build (ARM, static; either toolchain works):
 *   arm-none-linux-gnueabihf-gcc -O2 -static -s -march=armv7-a \
 *       -mfpu=vfpv3-d16 -mfloat-abi=hard -o fmstream fmstream.c
 *   arm-linux-musleabihf-gcc -O2 -static -o fmstream fmstream.c
 */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>
#include <sys/stat.h>

#define GP0_PHYS 0x40000000UL
#define GP0_LEN  0x1000UL
#define REG_TXDATA 0x00
#define REG_STATUS 0x04
#define REG_CTRL   0x08

static volatile uint32_t *regs;

static inline void wr(unsigned off, uint32_t v) { regs[off >> 2] = v; }
static inline uint32_t rd(unsigned off) { return regs[off >> 2]; }

int main(int argc, char **argv)
{
    if (argc < 2) {
        fprintf(stderr, "usage: %s <pcm48_s16le_stereo.raw> [loop|-]\n", argv[0]);
        return 2;
    }
    int loop = 1;
    if (argc >= 3 && strcmp(argv[2], "-") == 0) loop = 0;

    /* load PCM file fully into RAM */
    int fd = open(argv[1], O_RDONLY);
    if (fd < 0) { perror("open pcm"); return 1; }
    struct stat st;
    if (fstat(fd, &st) != 0) { perror("fstat"); return 1; }
    size_t sz = (size_t)st.st_size & ~(size_t)3;  /* whole 32-bit words */
    if (sz == 0) { fprintf(stderr, "empty pcm file\n"); return 1; }
    uint32_t *buf = malloc(sz);
    if (!buf) { fprintf(stderr, "oom\n"); return 1; }
    size_t got = 0;
    while (got < sz) {
        ssize_t n = read(fd, (char *)buf + got, sz - got);
        if (n <= 0) break;
        got += (size_t)n;
    }
    close(fd);
    size_t nwords = got / 4;
    if (nwords == 0) { fprintf(stderr, "empty pcm file\n"); return 1; }
    fprintf(stderr, "fmstream: %zu samples (%.2f s @48k)\n", nwords, nwords / 48000.0);

    int mfd = open("/dev/mem", O_RDWR | O_SYNC);
    if (mfd < 0) { perror("/dev/mem"); return 1; }
    uint32_t *map = mmap(NULL, GP0_LEN, PROT_READ | PROT_WRITE, MAP_SHARED, mfd, GP0_PHYS);
    if (map == MAP_FAILED) { perror("mmap"); return 1; }
    regs = map;

    /* take over source, unmute, clear FIFO */
    wr(REG_CTRL, 0x2 | 0x4);
    usleep(20000);
    wr(REG_CTRL, 0x2);

    uint32_t status;
    size_t i = 0;
    unsigned long sent = 0;
    for (;;) {
        status = rd(REG_STATUS);
        if (!(status & 0x2)) {          /* FIFO not full */
            wr(REG_TXDATA, buf[i]);
            i++;
            if (i == nwords) {
                if (!loop) break;
                i = 0;
            }
            sent++;
        }
        if ((sent & 0xFFFFF) == 0 && sent != 0) {
            fprintf(stderr, "fmstream: sent=%lu status=0x%08x\n", sent, status);
        }
    }
    fprintf(stderr, "fmstream: done, sent=%lu\n", sent);
    return 0;
}
