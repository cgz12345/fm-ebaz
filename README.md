# 1bitFM on EBAZ4205 (Vivado 2021.1)

[LNC0831/1bitFM](https://github.com/LNC0831/1bitFM) 的 EBAZ4205 移植版：Zynq-7010（`xc7z010clg400-1`）PS +
PL 内的 1 bit 立体声 FM 发射器，87.000 MHz 默认载波（运行时可调，无需重配比特流）。PS 通过 `M_AXI_GP0`（AXI4-Lite）把 48 kHz 立体声
S16LE PCM 写入 PL；PL 输出单 bit 射频流过 `OSERDESE2` 送出到一根杜邦线天线。收音机调到对应频率即可收听。

本工程**不使用**以太网 / lwIP / AXI DMA / SD 卡；PL 配置完成后默认自动循环播放内置测试音
（左 1 kHz / 右 2 kHz），PS 程序 `fmstream` 可在运行时接管并循环播放任意 PCM 歌曲。

> 状态：RTL / 构建 / 比特流生成已完成并在 Vivado 2021.1 时序收敛（见文末）。**尚未上板实测**
> （EBAZ4205 目前失联，等待物理上电）。

## 与上游 1bitFM 的差异

| 项目 | 上游 1bitFM | 本移植 |
|------|-------------|--------|
| 器件 / 工具 | `xc7z010clg400-2`，Vivado 2024.2 + Vitis | `xc7z010clg400-1`（EBAZ4205），Vivado 2021.1，纯 RTL + 用户态程序 |
| PS 侧音频输入 | lwIP TCP → DDR → AXI DMA（HP0）→ 32-bit AXIS | PS `/dev/mem` 写 AXI-Lite 寄存器（`M_AXI_GP0`），无 DMA/网络 |
| 跨时钟 FIFO | Xilinx AXI4-Stream Data FIFO IP | 手写 `pcm_async_fifo`（XPM async FIFO，4096×37，FWFT，block RAM） |
| 时钟 | clk_wiz（50 MHz → 100 / 60 / 240 MHz） | 同比例手动 MMCM 参数（见下）；PS `FCLK_CLK0=50 MHz` 直接作为 50 MHz 输入，不需要板载外接时钟 |
| 喂数模块 | `axis_pcm_rx` 前有 AXIS 源 | 新增 `fm_ps_feed`：AXI4-Lite 从设备 + 1024×32 LUTRAM FIFO + 48 点正弦测试音 |
| 音频编码 / 调制 / NCO / 串化 | 原样 | 原样（`stereo_dsp` / `stereo_encoder` / `fm_frequency_word` / `fm_nco8` / `fm_serializer` 等），但 `BASE_NUM` 改成可由 PS 运行时改写 |
| 载波频率 | 编译期常数（87 MHz） | 运行时可调：`fmstream -f 100.5 ...` 或直接写 `TUNE_LO/TUNE_HI` 寄存器（`fm_ps_feed` 100 MHz → `fm_tune_cdc` 握手同步到 60 MHz DSP） |
| 时序收敛 | 2024.2 下 WNS +3.239 ns @60 MHz | 修复三处问题（见下），2021.1 下全部时钟组收敛：全局 WNS **+0.387 ns**（100↔60 MHz 跨域），100 MHz 组 WNS +1.206 ns，60 MHz 组 WNS +15.327 ns |

### 时序修复点（相对上游 RTL）

1. `fm_frequency_word.sv`：上游用单周期组合除法 `numerator / 25`（36 位 / 常量），在 60 MHz 下
   17.2 ns 路径违例（-0.740 ns）。改为**逐位串行恢复除法**（36 拍、精确整数运算、结果与上游逐位一致）。
   `mpx_valid` 每 50 拍才来一次（1.2 MHz），37 拍延迟完全被隐藏。`sim/tb_frequency_word.cpp` 用
   Verilator 对 2000 个样本（含正负满幅）验证与 `floor((19461570572 + 2*mpx)/25)` 一致。
2. `stereo_dsp.sv`：FIR 输出 `l_data/r_data`（47 位）经 `q23()` 舍入后直接进 `stereo_encoder` 的 DSP
   乘法器，违例 -0.027 ns。在 `q23()` 后加一级寄存器 `l_q/r_q` 并把 `audio_take` 延迟一拍与
   `sample_valid` 对齐，切断长组合路径。
3. `clk_wiz`：Vivado 2021.1 自动求解得 19.25/9.625/16/4 → 实际 100.000 / 60.156 / 240.625 MHz。
   用 `CONFIG.OVERRIDE_MMCM true` 固定 `M=24, DIVCLK=1, CLKOUT0=12.0, CLKOUT1=20, CLKOUT2=5`
   （VCO=1200 MHz）→ 精确 100.000 / 60.000 / 240.000 MHz，`audio_playout` 的 1250 分频恰为 48.000 kHz。
4. `fm_ps_feed.sv`：PS7 `M_AXI_GP0` 是 AXI3 主机且带非零 ID，B/R 通道必须回显捕获到的 AWID/ARID
   （与 rv32-lab 的 AXI-Lite 从设备做法一致），否则 PS 写事务会挂死。

### 运行时调频实现

- `fm_ps_feed` 新增 `TUNE_LO`（0x10，`BASE_NUM[31:0]`）、`TUNE_HI`（0x14，`[3:0] BASE_NUM[35:32]`）；
  写 `TUNE_HI` 的最后一次写提交一次调频请求（`tune_req` 翻转）。
- `fm_tune_cdc.sv`：在 100 MHz 域捕获 36 位 `BASE_NUM` + toggle，跨到 60 MHz 域用同步器握手确认
  （回传 ack 到 100 MHz 域，未确认前不允许下一次调频），输出稳定的 `base_num` 给 `fm_frequency_word`。
  没有用 36 位总线直接打拍，避免亚稳态和控制信号不同步。
- `fm_frequency_word.sv`：`numerator = base_num + 2*mpx`，串行 36 拍恢复除法 `numerator / 25`，
  `valid_d` 延迟链同步拉长，复位默认值仍是 87.0 MHz 的 `19461570572`。
- 公式：`BASE_NUM = 25 × 2³² × f_c(Hz) / 480e6 = f_c(MHz) × 25 × 2³² / 480`
  （87.0 MHz → 19461570560 = `0x488000000`，复位默认值 `19461570572` 对应 87.00000005 MHz，
  偏差可忽略；100.0 MHz → 22369621333；100.5 MHz → 22481469440；104.0 MHz → 23264406187）。
  `fmstream -f <MHz>` 会自动算这个值并写寄存器；`fmstream` 也只在 `-f` 时写，不带 `-f` 时保持当前频率（默认 87.0）。
- 上电默认（未写 TUNE 寄存器）固定 87.000 MHz。

## 目录结构

```
rtl/                    RTL 源码（上游 14 个 .sv 中的 12 个 + 本移植新增/修改的 4 个）
  fm_ebaz_top.sv        EBAZ4205 顶层：PS7 + clk_wiz + fm_ps_feed + fm_stereo_tx
  fm_ps_feed.sv         AXI4-Lite 喂数器 / 内置测试音 / 1024×32 FIFO
  pcm_async_fifo.sv     XPM 异步 FIFO（替代 AXI FIFO IP）
  fm_frequency_word.sv  串行 /25 除法 + 可写 BASE_NUM（时序修复 + 运行时调频）
  fm_tune_cdc.sv        36 位 BASE_NUM 100 MHz → 60 MHz 握手 CDC
  stereo_dsp.sv         q23 输出流水一级（时序修复）
  （其余：audio_playout / axis_pcm_rx / fm_fixed_pkg / fm_nco8 / fm_reset /
    fm_sine_rom / fm_serializer / fm_stereo_tx / fm_tx_core / stereo_encoder）
constraints/fm_ebaz.xdc PS DDR/PS_CLK/PS_PORB/PS_SRSTB 等 305 行 + rf_out=R19 + led_locked=W13
coeffs/                 FIR 系数（audio_interp.coe 401 抽头、mpx_interp.coe 81 抽头）
scripts/build.tcl       Vivado 2021.1 一键构建（PS7/clk_wiz/FIR IP + 综合实现 + bitstream）
sw/fmstream.c           ARM 用户态喂数程序（/dev/mem 写 AXI-Lite）
sw/fmstream             静态 ARM 可执行文件（GNU/Linux EABI5，Cortex-A9 可运行）
tools/audio_to_pcm.py   歌曲 → 48 kHz S16LE 立体声裸 PCM（ffmpeg 或 wave 回退）
sim/tb_frequency_word.cpp  Verilator C++ 测试台（fm_frequency_word）
```

## 引脚

| 信号 | 引脚 | 说明 |
|------|------|------|
| `rf_out` | R19 | DATA3 排针 pin 14（`IO_0_34`，Bank 34，3.3 V），接杜邦线天线 |
| `led_locked` | W13 | 板载绿色 LED，MMCM 锁定即亮 |
| PS 时钟/复位/DR | PS_CLK / PS_PORB / PS_SRSTB / DDR 等 | 与 rv32-lab 相同的 PS 专用配置 |

## 构建

```bash
source /tools/Xilinx/Vivado/2021.1/settings64.sh
cd fm-ebaz
FM_TAG=z10 vivado -mode batch -source scripts/build.tcl \
    -log build_z10.log -journal build_z10.jou
```

产物：

```
build_z10/fm_ebaz_z10.runs/impl_1/fm_ebaz_top.bit      (Vivado 直接下载用)
build_z10/fm_ebaz_z10.runs/impl_1/fm_ebaz_top.bit.bin  (bootgen 转换，Linux /dev/xdevcfg 用)
build_z10/util_impl.rpt / timing_impl.rpt / drc_impl.rpt
```

`scripts/build.tcl` 中 PS7 只开 `PCW_USE_M_AXI_GP0`、`PCW_EN_CLK0_PORT`、`PCW_FPGA0_PERIPHERAL_FREQMHZ=50`；
FIR Compiler 7.2 ×2（×5 插值，Systolic MAC，S_DATA_HAS_FIFO，M_DATA_HAS_TREADY）。

`sw/fmstream` 重新编译（服务器 `/tools/arm/arm-none-linux-gnueabihf`）：

```bash
arm-none-linux-gnueabihf-gcc -O2 -static -s -march=armv7-a \
    -mfpu=vfpv3-d16 -mfloat-abi=hard -o fmstream fmstream.c
```

## 上板步骤

1. 板子正常上电、U-Boot / Linux 启动（串口 115200）。注意 U-Boot 的 `nandboot` 每次启动都会从 NAND
   0x2220000 重配 PL，若走 U-Boot 那条路要先把该区域换成 `fm_ebaz_top.bit.bin` 对应格式；
   更简单的做法是 Linux 起来后手动加载：
   ```sh
   # Linux 下（有 /dev/xdevcfg 时）
   cat /mnt/fm_ebaz_top.bit.bin > /dev/xdevcfg
   # 或者 fpga manager：cp fm_ebaz_top.bit.bin /lib/firmware/ && \
   #   echo fm_ebaz_top.bit.bin > /sys/class/fpga_manager/fpga0/firmware
   ```
   加载后 LED W13 亮 = MMCM 锁定，此时**默认已在发射内置测试音**（左 1 kHz / 右 2 kHz，`CTRL.src_ps=0`）。
2. 收音机调到 **87.0 MHz**（立体声模式），DATA3 排针 pin 14（R19）插一根杜邦线当天线，靠近收音机。
3. 播放自选歌曲：
   ```sh
   # PC 端（有 ffmpeg 可解 mp3/flac/m4a；无 ffmpeg 时支持 16-bit WAV）
   python tools/audio_to_pcm.py song.mp3 song.pcm          # 全曲
   python tools/audio_to_pcm.py song.mp3 song.pcm 30 120   # 从 30 s 起取 120 s
   # 传到板子（串口 zmodem / NFS / 任何方式），例如 /tmp/
   chmod +x fmstream
   ./fmstream /tmp/song.pcm               # 循环播放（保持当前载波频率，默认 87.0 MHz）
   ./fmstream -f 100.5 /tmp/song.pcm      # 把载波改到 100.5 MHz 再循环播放
   ./fmstream -f 100.5 a.pcm b.pcm c.pcm  # 播放列表循环（fmstream 支持多文件顺序播放）
   ./fmstream -1 /tmp/song.pcm            # 只播一遍
   ```
   `-f <MHz>` 只在给出时写 `TUNE_LO/TUNE_HI`；`-`（旧版写法）等同 `-1`。调频后收音机调到新频率即可，
   不需要重新加载比特流或重跑 Vivado。
   `fmstream` 会写 `CTRL=0x6`（切到 PS 源 + 清 FIFO）→ 20 ms 后 `CTRL=0x2`，然后轮询 `STATUS.full`，
   非满就写一个 32-bit 字 `L | (R<<16)`。PC 端 PCM 格式：48 kHz、双声道、S16LE 交错，每样本 4 字节
   （1 分钟约 11.5 MB，板子 RAM 为 128 MB，注意 `mem=128M`）。

### 寄存器（GP0 基址 0x4000_0000）

| 偏移 | 名称 | 属性 | 说明 |
|------|------|------|------|
| 0x00 | TXDATA | WO | 写一个样本字：`{R[31:16], L[15:0]}`（FIFO 满时丢弃） |
| 0x04 | STATUS | RO | `[0]` empty，`[1]` full，`[2]` playing，`[3]` underrun_sticky，`[4]` clip_sticky，`[5]` dsp_error，`[6]` format_error_sticky，`[7]` tx_locked，`[8]` pll_locked，`[19:9]` fifo_count |
| 0x08 | CTRL | RW | `[0]` mute，`[1]` src_ps（1=PS 流，0=内置测试音），`[2]` W1P 清 FIFO |
| 0x0C | ID | RO | 0x00000001 |
| 0x10 | TUNE_LO | RW | `BASE_NUM[31:0]`（`BASE_NUM = 25×2³²×f_c/480e6`） |
| 0x14 | TUNE_HI | RW | `BASE_NUM[35:32]`；**写此寄存器触发一次调频**（写前先写 0x10，间隔 ≥ ~2 µs） |

## 资源与时序（Vivado 2021.1，`xc7z010clg400-1`，实现后）

| 资源 | 用量 | 占比 |
|------|------|------|
| Slice LUT | 4629（26.30%） | 26.30% |
| Slice FF | 3040 | 8.64% |
| Block RAM Tile | 5 | 8.33% |
| DSP48E1 | 27 | 33.75% |
| MMCM / BUFG | 1 / 5 | 50% / 15.63% |
| OSERDESE2 | 1 | — |

时序（`timing_impl.rpt`，含运行时调频的最终版）：

- 全局：WNS **+0.387 ns**（`clk_out1` 100 MHz → `clk_out2` 60 MHz 跨域，`fm_tune_cdc` 握手）、
  TNS 0、**0 failing**（17959 端点）；WHS **+0.041 ns**、0 failing（17922 端点）；WPWS **+2.011 ns**、0 failing（4630 端点）
- 单时钟组：`clk_fpga_0` 50 MHz WNS +17.845；`clk_out1` 100 MHz WNS **+1.206**（`feed/wr_ptr_reg → fifo_mem`）；
  `clk_out2` 60 MHz WNS **+15.327**；跨域 `clk_out1→clk_out2` WNS +0.387（62 端点）、`clk_fpga_0→clk_out1` +2.118（193 端点）
- 历史：首版 WNS −0.740 ns / TNS −19.014 / 80 failing（`clk_out2` 60.156 MHz，`numerator/25` 单拍除法）
- DRC 47 条全部为 warning/advisory（DSP 输入输出流水 `DPIP-1/DPOP-1/DPOP-2`、`REQP-1839`、`REQP-28/30`），无 error
- 时钟实测：`clk_fpga_0` 50.000 / `clk_out1` 100.000 / `clk_out2` 60.000 / `clk_out3` 240.000 MHz（`OVERRIDE_MMCM` 生效）

产物校验和（2026-12-30 运行时调频最终构建）：

```
md5  fm_ebaz_top.bit     51cf7d562a598e5ed46101249f6940b9  (2083847 B)
md5  fm_ebaz_top.bit.bin 94bda39ad94de0044b2a2444eba6b44d  (2083744 B)
md5  sw/fmstream         b5eddf949f61a8dfa5b5482288b34fbe  (349160 B)
```

## 预置歌曲（本地 `songs/`，未入库）

| 文件 | 来源 | 时长 | 大小 |
|------|------|------|------|
| `kexue_mimi_teto.pcm` / `_60s.pcm` | B 站 BV1rmc6ziEHN《科学》MIMI feat. 重音テト | 188.0 s / 60 s | 36.1 MB / 11.5 MB |
| `yulai_sifeng.pcm` / `_60s.pcm` | B 站 BV1hjkxz1E4x《雨爱》活司凤版 | 237.8 s / 60 s | 45.7 MB / 11.5 MB |

板子 rootfs（mtd6 jffs2）共 64 MB、空闲约 51.5 MB，两首全长 82 MB 放不下：
可以放两首 60 s 版本（共 23 MB），或一次只放一首全长（`fmstream -f 87 a.pcm` 循环）。

## 已知限制

- 尚未在实物 EBAZ4205 上验证 RF 波形/接收效果（板子失联），时序与功能仅经过仿真/报告确认。
- 射频为标准 1-bit 方波输出，带外杂散和实际接收灵敏度未测量；天线用杜邦线只能近距离接收。
- 无 SD 卡驱动：PCM 需先拷到板载存储（NAND rootfs 或 `/tmp`）。
- 上游 RTL 与系数来自 LNC0831/1bitFM（MIT，见上游 `LICENSE`/`NOTICE.md`）；本移植修改部分同样按 MIT 发布。
