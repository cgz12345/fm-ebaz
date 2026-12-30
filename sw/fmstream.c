/*
 * fmstream - stream raw 48 kHz stereo S16LE PCM from the Zynq PS into the
 * 1bitFM PL transmitter over M_AXI_GP0 (AXI-Lite at 0x4000_0000).
 *
 * Usage:
 *   fmstream [-f freq_MHz] [-1] <file1.pcm> [file2.pcm ...]
 *
 *   -f freq_MHz  set the carrier frequency (default 87.0 MHz); can be changed
 *                at runtime without re-programming the bitstream
 *   -1           play the playlist once and exit (default: loop forever)
 *   -            (legacy) same as -1 when given as the last argument
 *
 * PCM format: interleaved L,R signed 16-bit little-endian at 48000 Hz.
 * Word written to TXDATA:  w = L | (R << 16)   (L in [15:0], R in [31:16]).
 *
 * Registers:
 *   0x00 TXDATA   (WO) push one stereo sample word (dropped when FIFO full)
 *   0x04 STATUS   (RO) [0] empty [1] full [2] playing [3] underrun_sticky
 *                      [4] clip [5] dsp_error [6] format_error [7] tx_locked
 *                      [8] pll_locked [19:9] fifo_count
 *   0x08 CTRL     (RW) [0] mute [1] src_ps (1 = PS stream) [2] clear FIFO
 *   0x0C ID       (RO) 0x00000001
 *   0x10 TUNE_LO  (RW) BASE_NUM[31:0]
 *   0x14 TUNE_HI  (RW) [3:0] BASE_NUM[35:32] (write commits new frequency)
 *        BASE_NUM = 25 * 2^32 * f_c(Hz) / 480e6  (87 MHz -> 19461570572)
 *
 * Build (ARM, static):
 *   arm-none-linux-gnueabihf-gcc -O2 -static -s -march=armv7-a \
 *       -mfpu=vfpv3-d16 -mfloat-abi=hard -o fmstream fmstream.c
 *   arm-linux-musleabihf-gcc -O2 -static -o fmstream fmstream.c
 */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <math.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>
#include <sys/stat.h>

#define GP0_PHYS 0x40000000UL
#define GP0_LEN  0x1000UL
#define REG_TXDATA  0x00
#define REG_STATUS  0x04
#define REG_CTRL    0x08
#define REG_TUNE_LO 0x10
#define REG_TUNE_HI 0x14

#define CHUNK_WORDS 65536            /* 256 KiB streaming buffer */

static volatile uint32_t *regs;

static inline void wr(unsigned off, uint32_t v) { regs[off >> 2] = v; }
static inline uint32_t rd(unsigned off) { return regs[off >> 2]; }

/* BASE_NUM = 25 * 2^32 * f_C / 480e6 = f_MHz * 25 * 2^32 / 480 */
static uint64_t base_num_for_mhz(double mhz)
{
    return (uint64_t)(mhz * (25.0 * 4294967296.0 / 480.0) + 0.5);
}

static void set_frequency(double mhz)
{
    uint64_t base = base_num_for_mhz(mhz);
    wr(REG_TUNE_LO, (uint32_t)(base & 0xFFFFFFFFu));
    usleep(2);
    wr(REG_TUNE_HI, (uint32_t)((base >> 32) & 0xFu));
    usleep(2);
    fprintf(stderr, "fmstream: carrier %.3f MHz (BASE_NUM=%llu)\n",
            mhz, (unsigned long long)base);
}

int main(int argc, char **argv)
{
    double freq_mhz = 87.0;
    int freq_set = 0;
    int loop = 1;
    const char *files[64];
    int nfiles = 0;

    for (int a = 1; a < argc; a++) {
        if (strcmp(argv[a], "-f") == 0 && a + 1 < argc) {
            freq_mhz = atof(argv[++a]);
            freq_set = 1;
        } else if (strcmp(argv[a], "-1") == 0 || strcmp(argv[a], "-") == 0) {
            loop = 0;
        } else if (argv[a][0] == '-' && argv[a][1] == 'f') {
            freq_mhz = atof(argv[a] + 2);
            freq_set = 1;
        } else if (nfiles < 64) {
            files[nfiles++] = argv[a];
        } else {
            fprintf(stderr, "too many files\n");
            return 2;
        }
    }
    if (nfiles == 0) {
        fprintf(stderr,
            "usage: %s [-f freq_MHz] [-1] <pcm48_s16le_stereo.raw> [...]\n",
            argv[0]);
        return 2;
    }
    if (freq_mhz < 1.0 || freq_mhz > 250.0) {
        fprintf(stderr, "frequency out of range: %.3f MHz\n", freq_mhz);
        return 2;
    }

    int mfd = open("/dev/mem", O_RDWR | O_SYNC);
    if (mfd < 0) { perror("/dev/mem"); return 1; }
    uint32_t *map = mmap(NULL, GP0_LEN, PROT_READ | PROT_WRITE, MAP_SHARED, mfd, GP0_PHYS);
    if (map == MAP_FAILED) { perror("mmap"); return 1; }
    regs = map;

    if (freq_set)
        set_frequency(freq_mhz);
    else
        fprintf(stderr, "fmstream: carrier %.3f MHz (default, not rewritten)\n", freq_mhz);

    /* take over source, unmute, clear FIFO */
    wr(REG_CTRL, 0x2 | 0x4);
    usleep(20000);
    wr(REG_CTRL, 0x2);

    uint32_t *buf = malloc((size_t)CHUNK_WORDS * 4);
    if (!buf) { fprintf(stderr, "oom\n"); return 1; }

    unsigned long sent = 0;
    size_t file_secs = 0;
    for (;;) {
        for (int fi = 0; fi < nfiles; fi++) {
            int fd = open(files[fi], O_RDONLY);
            if (fd < 0) { perror(files[fi]); return 1; }
            size_t total = 0;
            for (;;) {
                size_t got = 0;
                while (got < (size_t)CHUNK_WORDS * 4) {
                    ssize_t n = read(fd, (char *)buf + got,
                                     (size_t)CHUNK_WORDS * 4 - got);
                    if (n <= 0) break;
                    got += (size_t)n;
                }
                size_t nwords = got / 4;
                if (nwords == 0) break;
                total += nwords;
                for (size_t i = 0; i < nwords; i++) {
                    while (rd(REG_STATUS) & 0x2) { }  /* wait while FIFO full */
                    wr(REG_TXDATA, buf[i]);
                    sent++;
                    if ((sent & 0xFFFFF) == 0) {
                        fprintf(stderr, "fmstream: sent=%lu status=0x%08x\n",
                                sent, rd(REG_STATUS));
                    }
                }
                if (got < (size_t)CHUNK_WORDS * 4) break;
            }
            close(fd);
            file_secs = total / 48000;
            fprintf(stderr, "fmstream: %-24s %zu samples (%.2f s), total sent=%lu\n",
                    files[fi], total, total / 48000.0, sent);
        }
        if (!loop) break;
        fprintf(stderr, "fmstream: playlist loop (%zu file%s, last %.0f s)\n",
                (size_t)nfiles, nfiles > 1 ? "s" : "", (double)file_secs);
    }
    free(buf);
    fprintf(stderr, "fmstream: done, sent=%lu\n", sent);
    return 0;
}
