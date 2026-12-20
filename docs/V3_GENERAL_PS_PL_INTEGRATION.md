# V3-General L8 冻结与 AX7020 通信系统

> 2026-12-20 更新。首次上板请从 [100 MHz 操作指南](L8_100MHZ.md) 选择整套文件。以下是原 50 MHz 归档，寄存器、按键、LED、通信链路及统计定义继续适用。当前构建命令、核心快照及频率相关参数见新指南。

2026-12-16 · `dev/v3-general` · Vivado 2025.1 · xc7z020clg400-2

**交付状态**　两套 50 MHz PS+PL 工程已实现，含 ILA 版用于联调，plain 版用于减少观测开销。独立 Cortex-A9 ELF 已与 RTL 联合仿真。Vitis 原生平台未建成。纯 PL 和 PS+PL 都留给操作者上板，本次没有连接目标、下载或采集真实通信数据。

## 1　从哪里开始

工作目录为 `D:\G3S1\VLSI\Project`。以下路径均相对该目录。先读第 2 节运行纯 PL，再按第 8 节运行 PS 及第 9 节采集。两种工程的 KEY1、LED 和时钟来源不同。

| 用途 | 本地目录 | 文件及证据 |
|---|---|---|
| L8 独立核 | `reports/general/l8/` | [优化原理、OOC 与扫描](V3_GENERAL_OPTIMIZATION.md)、[原数据](../reports/general/landslide_implementation.csv) |
| 纯 PL 自检 | `build/general/l8/board/split_50mhz/` | `general.xpr`、`general.bit`、`general.ltx`、`routed.dcp`、`control.mem`、`payload.mem`。[原报告](../reports/general/l8/board/split_50mhz) |
| AXI 仿真 | `build/soc/sim/` | `tb_axi.wdb` 和逐帧 CSV。[XSim 记录](../reports/soc/sim) |
| PS+PL 无探针 | `build/soc/plain/` | `soc.xpr`、`soc.bit`、`soc.xsa`、`routed.dcp`、`ps7_init.tcl`、`orb.elf`、`manifest.json`。[报告](../reports/soc/plain) |
| PS+PL 调试 | `build/soc/ila/` | 同上，另有 **`soc.ltx`**。[报告](../reports/soc/ila) |
| 固件和串口工具 | `soc/ps/`、`soc/standalone/`、`soc/pc/` | [PS C](../soc/ps)、[裸机入口与链接](../soc/standalone)、[采集、绘图及空模板](../soc/pc)。原始 ELF 及符号映射在 `build/soc/arm/orb.elf`、`orb.map` |

### 冻结边界

指定提交 `a56d6cb8ecdce5b7484b49dc618cc9d637421a1d` 为校验依据。开发开始时工作树干净，已有 annotated tag `v3-general-l8-freeze` 实际解引用到 `d470f230da8f5eb5d37e27d73594dd80961bc3e2`，即本次集成的父提交。两点之间仅移除旧 `partition_rows.sv` 和 `row_search.sv`。保留原标签和两个提交。

[核验脚本](../soc/scripts/check_freeze.py) 对指定提交执行 Git diff，逐文件比对 Git blob、转 LF 后的工作树字节，并记录原始 SHA-256。Windows 工作树部分文件带 CRLF，[核验记录](../reports/soc/freeze.txt) 同列两种哈希。五份 `scripts/general/rtl.f` 源码完全沿用，包括 `general_pkg`、`rank_selector`、`landslide`、`landslide_search` 和 `general_decoder`。三个层次均采用 LANES=8。原向量、报告、BIST 和约束不变。集成生成物在忽略目录内，`manifest.json` 记录打包时的源码提交与 SHA-256，Git 里保留两个版本的 `artifacts.json` 和 [ELF 记录](../reports/soc/arm.txt)。

## 2　第一步，纯 PL BIST

[板级 RTL](../board/general/ax7020_general.sv) 将配置头、H 列、帧操作和停机指令存入 24 位控制 ROM，独立 385 位 ROM 存 320 位 LLR、64 位期望字和 1 位预期耗尽。FETCH 同步预取，SEND 按握手送数据，WAIT_RESULT 等待完成并比较 65 位，HALT 保持结果。`decode_fail=1` 仍须比较整字。上电自动跑一次。**KEY1 拉低复位，松开重跑**。U18 提供独立 50 MHz；采用 [原 XDC](../board/ax7020.xdc)。

1. 使用 Vivado 2025.1 打开表中的 `general.xpr`。Open Synthesized Design 查看插入 ILA 前的网表。该工程由 [原 Tcl](../scripts/general/board.tcl) 在综合后手工插入 ILA 并实现。用 File → Checkpoint → Open 或新会话 Tcl `open_checkpoint D:/G3S1/VLSI/Project/build/general/l8/board/split_50mhz/routed.dcp` 查看最终实现。无需重新运行 impl_1。
2. 在 Netlist 选择 `u_decoder` 或 `core`，右键 Schematic。Device 视图打开 Routing Resources 后可查看布线。Reports → Report Utilization 选择 Hierarchical。Report Timing Summary 里展开 Setup 或 Hold，双击最差路径，再用 Schematic 和 Highlight 在 Device 定位。也可直接读同目录名的归档 `critical_setup.rpt` 和 `critical_hold.rpt`。
3. 检查 SW1 已上电、USB-JTAG 数据线及 FTDI 驱动。V1 记录中 J13 保持 SD 也可使用 JTAG，曾因 SW1 和 Efinix 绑定冲突无法连接，恢复 FTDI USB Serial Converter 2.12.36.20 后解决。此处不要求烧写启动介质。Hardware Manager → Open Target → Auto Connect，选对应 xc7z020。Program Device 分别指定同一 `split_50mhz` 目录的 `general.bit` 和 `general.ltx`。更换设计后刷新探针，勿混用 PS+PL 的 LTX。
4. LED1…4 分别为运行、完成、通过、失败，均低有效。最终预期 `led_n[3:0]=1001`，LED2、3 亮。全程约 1.45 ms，LED1 可能看不清。先按住 KEY1，在 ILA 设置触发并 Run Trigger，再松开 KEY1。正常用 `debug_control[11]==1`，异常可另用 `[13]==1`。不要在已停机的电平上直接等待下一次运行。深度 1024、输入一级寄存，触发位置可设 768，只能观察末段或局部。
5. 保存每次原始截图、Export ILA Data 的 CSV 或 VCD、LED 照片、日期、板卡号、bit/LTX 哈希和通过判据，建议用本地 `build/captures/bist/<run>/`。重复复位核对，采集不足时记录缺项。BIST 没有直接输出 header_to_halt 计数，不能凭单窗声称测得全程 72432 拍。

| 探针，从高位到低位 | 仿真预期或解释 |
|---|---|
| `debug_control[15:0]` | config_fault、timed_out、bad、all_passed、complete、running、cfg_valid、cfg_ready、h_valid、h_ready、start、ready、busy、done、decode_fail、rst。前三位为 0，完成及通过为 1 |
| `debug_counts[44:0]` | [44:40] configs=31、[39:30] decode_failures=359、[29:20] failed=0、[19:10] passed=877、[9:0] frames=877 |
| `debug_cycles[79:0]` | [79:48] total=67347、[47:32] max=730、[31:16] last=27、[15:0] 当前计数 |
| `debug_actual` 和 `debug_expected` | [64] 耗尽、[63:0] 码字，完成帧二者一致 |

[冻结 TB](../tb/general/tb_bist.sv) 断言无超时、无配置异常及全部一致。[原仿真](../reports/general/l8/simulation/split_bist/simulate.txt) 首头至停机为 67347 + 3×877 + 2×1227 = **72432 拍**。上述全部为待查的仿真预期。当前配置计数仅 5 位，31 组已满。

## 3　通信系统和硬件依据

```mermaid
flowchart LR
  PC[串口终端或采集器] <-->|UART1 115200| PS[Cortex-A9 裸机任务]
  PS --> TX[随机或指定消息 / 合法码字]
  TX --> C[BPSK → AWGN → LLR → Q5]
  C --> GP[GP0 → SmartConnect]
  PS -->|H 和配置| GP
  subgraph PL[单一 FCLK0 50 MHz]
    GP --> AXI[AXI4-Lite 接口及寄存器]
    AXI --> D[冻结 L8]
    D -->|done / 全码字 / 耗尽| R[结果与周期快照]
    R --> AXI
    K[KEY1 同步消抖] --> AXI
    AXI --> LED[低有效 LED]
    AXI -.-> I[可选 ILA]
  end
  AXI -->|MMIO 读回| PS
  TX -->|保留发送字| S[PS 比较和统计]
  PS -->|硬件结果| S
  S --> PC
```

L8 零错优先，先查所有单错，重复列按可靠性优先，再按 ABBAS_SCHEDULE 搜索。按需精确选择每两拍给出一个排名，排序与搜索重叠。Landslide 驱动 8×4 校验、三 Bank、共享前缀及跨 LW 仲裁，最后双比特折叠纠错。详见[独立核报告](V3_GENERAL_OPTIMIZATION.md)。这里仅接入原接口。PS 没有软件译码器或期望答案表。

硬件依据按 PDF 页序列出。S1 为仓库 `docs/cource_s1_ALINX_ZYNQ(AX7020)2023开发平台FPGA教程V1.01.pdf`。S2 为本机 `D:\BaiduNetdiskDownload\course_s2_ALINX_ZYNQ(AX7010_AX7020)2023开发平台Vitis应用教程V1.01.pdf`，SCH 为其下 `hardware\01_SCH\AX7020开发板原理图V2.0.pdf`。核对了 [ALINX 2023.1 ps_hello 配置](https://github.com/alinxalinx/AX7020_2023.1/blob/fcf1e4a239b0f47e8ee95dfde7c2eedc5685c327/course_s2_vitis/01_ps_hello/Vivado/auto_create_project/ps_config.tcl)，本工程只启用所需外设。

| 项目 | 选择及依据 |
|---|---|
| 器件、供电、时钟、下载 | 沿用 xc7z020clg400-2。S1 pp.33–37，SCH p.4。PS_CLK 33.333333 MHz。PS7 输出 FCLK_CLK0 50 MHz 给 GP0、SmartConnect、AXI、L8 及 ILA。FCLK_RESET0_N 经 proc_sys_reset 低有效输入，同步释放 peripheral_aresetn。PS 工程不接 U18 |
| PS DDR3 | S1 p.38、S2 pp.23–25、SCH p.8。两片 4 Gbit ×16 并成 32 位，1 GiB，533.333 MHz。使用教程指定的兼容时序预设 MT41J256M16 RE-125，板延迟 0.25 ns、DQS-to-CLK 0，读门控、数据眼和写校准开启。参考脚本导出的 HIGHADDR 是 0x1FFFFFFF，2025.1 按容量生成 0x3FFFFFFF。独立 ELF 只用 1–9 MiB 区间 |
| PS UART1 | S2 pp.21、39，SCH pp.4、13。MIO48/49，Bank500 3.3 V、501 1.8 V，独立 USB-UART，115200 8N1 无流控。100 MHz / (62×14) ≈ 115207。`serial0` 对应 UART1 |
| PL 按键和 LED | S1 pp.34、58–60、103–104。N15 KEY1，LED1…4 对应 M14、M15、K16、J16，均 LVCMOS33、低有效。[新 XDC](../soc/ax7020.xdc) 仅对按键同步入口和无同步接收器的 LED 给出例外 |

[PS 参数](../reports/soc/ila/ps7.txt)、[时钟](../reports/soc/ila/clocks.rpt)、[地址段](../reports/soc/ila/address.txt) 为实际 BD 输出。按器件创建工程，无 board_part。模块推断早期报告时钟频率元数据警告，传播后的 AXI 和 FCLK0 均为 50 MHz，时序周期 20 ns。功耗和频率没有上板测量。

## 4　AXI4-Lite 寄存器与时序

[orb_axi.v](../soc/rtl/orb_axi.v) 是 BD 可直接引用的 Verilog 模块，缓存独立的 AW 和 W，收齐后只提交一次。每个方向最多一笔未完成，B 和 R 在背压期间保持。并发读写同一寄存器读到更新前的快照。普通数据访问不按 PROT 区分权限。非对齐、未映射和方向错误返回 SLVERR，错误读返回零。应用级拒绝用 OKAY 加粘滞状态，便于 ARM 轮询。零 WSTRB 对合法地址无副作用。

[orb_regs.sv](../soc/rtl/orb_regs.sv) 在 **0x43C00000** 起的 64 KiB 窗口提供 32 位小端寄存器。表内地址为十六进制偏移，保留位写零。复位值指外设复位释放后。

| 偏移 | 名称、权限 | 复位 | 含义 |
|---|---|---|---|
| 00 / 04 | ID / VERSION，R | 4F524238 / 00010000 | ORB8、1.0 |
| 08 | CMD，W | 无存储 | 第 0 字节一次只写一个值，1 软复位、2 CLEAR、4 CONFIGURE、8 START、16 ACK_KEY。0 无动作，组合命令置 ILLEGAL |
| 0C | STATUS，R | 100 | [0] READY、[1] BUSY、[2] DONE、[3] DECODE_FAIL、[4] CFG_ERROR、[5] ILLEGAL、[6] TIMEOUT、[7] H_READY、[8] CFG_READY、[9] KEY_PENDING |
| 10 | HEADER，RW | 0 | [6:0] n=2…64、[11:7] r=1…min(16,n−1)、[17:12] LW=1…40、[21:18] HW=1…8。按 WSTRB 更新暂存值，CONFIGURE 才生效 |
| 14 | COLUMN，W | 无存储 | [15:0] H 列，WSTRB[1:0] 须为 11，仅 H_READY 时接受。第 0 列先写，高于 r 的行由核心屏蔽 |
| 18 | COUNT，R | 0 | [6:0] 已接受列数。新头、超时、复位清零，完整装载时为 n |
| 1C | LIMIT，RW | 4095 拍 | [15:0] 核心看门狗，按字节更新。0 可强制超时，恰好在限值完成时 DONE 优先 |
| 20 | CYCLES，R | 0 | [15:0] 完成帧的 C |
| 24 / 28 | LO / HI，R | 0 | 码字 [31:0]、[63:32]，仅 DONE=1 有效 |
| 2C | GPIO，RW | 0 | 第 0 字节 [3:0] 为点亮请求。bit0 BATCH，bit1 RUNNING，bit2 COMPLETE，bit3 ERROR。输出反相 |
| 40…64 | INPUT[0…9]，RW | 0 | 间隔 4 字节。第 j 字为 `llr_in[32*j +: 32]`，可字节写 |

事务顺序如下。

1. 外设空闲且无错误时写 HEADER、CMD=4。检查 H_READY，依次送 n 列，再检查 COUNT 和 READY。未完成加载时 BUSY=1。非法头使核心失配并复位，CFG_ERROR 保持，不能沿用旧 H。HEADER 仅暂存，改值后须显式重载。相同码型及 LW/HW 下驱动复用矩阵。
2. 每帧写 10 个字，检查 READY，再写 CMD=8。START 在核心 `ready` 有效的上升沿被接受，清除旧 DONE 和 FAIL。BUSY 包括配置、计算和最终采样。锁定期间禁止改输入、头、限值、重复启动或清状态。违规置 ILLEGAL，不破坏在途数据。
3. 接受沿记为 0。核心在第 C 沿置 done，第 C+1 沿外围采样完成码字、失败标志和计数器旧值 C，置 sticky DONE。CORRECT 中间值不对软件发布。计数与冻结 TB 相同，无需补偿。轮询同时检查错误位。完成状态一直保持到下次有效 START、CONFIGURE、CLEAR 或复位。CLEAR 仅空闲时执行，清错误与完成标志，保留可用 H 和旧数据寄存器。
4. 到期无 DONE 时复位核心、清列数、TIMEOUT 保持。CMD=1 可中止加载或计算，清所有译码暂存和错误、恢复 LIMIT，保留 GPIO。驱动还设 10 ms 轮询限时，异常后停止任务，清软件配置缓存，下次重新装 H。该限时要求 MMIO 读能返回。AXI 总线永久挂起、外部 abort 或处理器停机无法靠轮询恢复。配置事务不启动核心计时器，装载中断可软复位。
5. KEY1 两级同步，按下和释放各连续 1,000,000 拍（20 ms）确认，事件锁存到 ACK。运行时丢弃事件并解除按键使能，须稳定释放才可再次触发。PS 管理 IDLE、READY、RUNNING、COMPLETE、ERROR。LED4 只报接口、配置和超时等异常。上电 MANUAL，无需输入一行命令才能响应按键。

调试版 `probe0 = system_i/orb_trace_bus[127:0]`，1024 点、一级输入寄存器。高位 [127:64] 是**核心实时码字**，只在 [1] done 时读取。[63:48] elapsed、[47:41] H 列数、[40:25] 锁存写地址、[24] 写地址错误、[23:20] LED 请求、[19:10] STATUS、[9] 写提交、[8:7] cfg_valid/ready、[6:5] h_valid/ready、[4:0] start、ready、busy、done、decode_fail。地址仅在提交时解释。用 [19] 观察按键，用 [4] 上升沿触发、触发位置 128 查看一帧，或用 [1] 触发观察结果。轮询和 PS 算术可能跨多个窗口，按键到译码不保证同屏。

## 5　信道、位序与软件

[link.c](../soc/ps/link.c) 生成每列 H，编码后对每个发送字计算 Syndrome。串口整数左边为高位，多项式最低次项为 bit0。二进制可加 `0b`，必须恰好 k 或 n 位。十六进制须带 `0x`，可省略高位零，最多 ceil(width/4) 个数字，最高有效位不能越界。CW 必须满足 Hc=0。

| 码型 | 矩阵、编码 | 消息位置 |
|---|---|---|
| HAM7 | 仓库 [ham7](../model/general_vectors.py) 原列序 (6,2,5,1,3,7,4)。本次给该非连续排列选取系统映射，先放消息，再将 Syndrome 的 bit 0、1、2 写入位置 3、1、6 | 消息从低到高放在 0、2、4、5 |
| BCH31 | g=0x769，r=10，与 [bch.py](../model/bch.py) 一致 | 30…10 |
| CRC64 | g=0x11021，r=16，线性 CRC，无协议初值、反射或末异或 | 63…16 |

后两种码的 $H_i=x^i\bmod g(x)$，$v=m\ll r$，$c=v\oplus(v\bmod g)$。H 前 r 列构成单位阵，PS 用移位递推建列并以列 XOR 求余。

令 $R=k/n$，$d=E_b/N_0$（dB）。发送 $x_i=2c_i-1$，噪声方差 $\sigma^2=1/(2R\,10^{d/10})$，$y_i=x_i+w_i$。非零 xorshift32 种子，移位 13、17、5，输出除以 $2^{32}$。Box–Muller 每两个均匀数产生一对正态数，奇长丢弃末项。BATCH 每帧先连取两个 32 位数，高字在先，保留低 k 位作消息。每次 SEED 从给定状态重新开始，连续任务及扫描点不自动重播。CSV 的 rng_start 可作为单点复现实验的 SEED。不同 libm 和浮点实现可能在量化阈值附近产生差别。

$L_i=2y_i/\sigma^2$，表示 1 相对 0 的 LLR。$q_i=\mathrm{clip}(\mathrm{round}(8\alpha L_i),-16,15)$，半数远离零，截断前越界计一次饱和。只有 q>0 判 1。将有符号整数的低 5 位写入 `llr_in[5*i +: 5]`。从 $j=\lfloor5i/32\rfloor$ 字内偏移 $s=5i\bmod32$ 写入，s>27 时将剩余高位右移 32−s 写到下一字。第 i 个 q、码字 bit i、H 第 i 列完全同序。

**缩放选择**　[原量化函数](../model/orbgrand.py) 确定 3 位小数，没有规定 AWGN 前缩放。以下是 [PC 原生 C 信道实验](../reports/soc/channel.txt)，BCH31 每点 2000 个随机字、62000 bit，固定消息和噪声序列。单元格为饱和次数。

| Eb/N0 | α=0.0625 | α=0.125 | α=0.25 | α=1 |
|---|---:|---:|---:|---:|
| 0 dB | 0 | 0 | 757 | 39696 |
| 2 dB | 0 | 3 | 6428 | 49476 |
| 4 dB | 0 | 434 | 22992 | 56530 |
| 6 dB | 0 | 8122 | 45021 | 60398 |

默认固定 α=0.125。2 dB 每帧平均有 10.123 种绝对值，α=0.0625 仅 5.993 种，α=1 有 79.8% 样本截幅。6 dB 默认仍有 13.1% 截幅，值得与更小 α 对比。该折中没有证明 BER 最优。C 和 Python 同时核对了三种码的编码、列、校验、BPSK、噪声、浮点 LLR、量化及补码。在 2 dB 下三种码依次统计 14000、62000、128000 个噪声样本，均值 0.004179、0.002794、0.000363，方差 0.551482、0.463145、0.419544，目标 0.552088、0.465707、0.420638。

### 串口操作

[任务控制](../soc/ps/app.c) 每次轮询读取至多 64 字节，最多计算一帧。[驱动](../soc/ps/driver.c) 只从 PL 读取结果。[硬件入口](../soc/ps/main.c) 用 UART1 FIFO 和 Cortex-A9 全局计时器，偏移核对本机 Vitis `uartps_v3_16/src/xuartps_hw.h` 和 `standalone_v9_3/src/arm/cortexa9/{xtime_l,xparameters_ps}.h`。

大写 ASCII，每行以 CR 或 LF 结束，最长 319 字符。默认 MANUAL、BCH31、MSG=0、2 dB、LW40/HW8、1000 帧、SEED=12345。逐行等待 `READY. Press KEY1 to start.`。非法输入给出 ERR，保留现有参数。参数命令不启动。运行中只处理批量 STOP，其他完整命令返回 BUSY。粘贴长序列建议用下述脚本逐条确认，避免 UART FIFO 溢出。

| 命令 | 行为 |
|---|---|
| `HELP`、`STATUS` | 帮助、任务状态、配置、初始种子、当前 RNG 和 PL STATUS |
| `MODE MANUAL`、`MODE BATCH` | 单帧或静默批量。BATCH 固定为随机消息和 AWGN |
| `CODE HAM7`、`CODE BCH31`、`CODE CRC64` | 选择码型，将手动字清零，并切回 AWGN |
| `MSG 0x12345`、`CW 0x0` | 设置消息或合法码字，重新选 AWGN。非法 CW 拒绝 |
| `SNR 2.0` | −20…30 dB，取消扫描 |
| `SWEEP 0 6 1` | 批量起点、终点、步长，起止同 SNR 范围，步长 0.01…50。逐点递增到不超过终点，手动只取起点 |
| `LW 40`、`HW 8` | 支持 1…40 和 1…8，可换 20、4。所有单错优先 |
| `FRAMES 10000` | 每点 1…100000000 帧 |
| `SEED 12345`、`SCALE 0.125` | 种子 1…4294967295，α 为 0.0001…16，扫描时保持 |
| `CHANNEL CLEAN`、`CHANNEL AWGN` | 手动零噪声或正常信道。CLEAN 保留所设方差参与 LLR 换算 |
| `LLR 1 -1 -1 -1 -1 -1 -1` | 手动 DIRECT 诊断，输入严格 n 个 −16…15 的十进制整数，q0 在前。跳过信道，不消耗 RNG |
| KEY1 或 `RUN` | 启动当前任务。手动保留原消息，下一次 AWGN 取下一段噪声 |
| `STOP` | 本帧结束后终止剩余批量和扫描，输出部分统计并标记 STOP |

手动打印消息与合法字、BPSK、噪声、接收值、浮点 LLR、Q、硬判字、前后 Syndrome、PL 返回码字和信息、前后错误比特、耗尽、是否匹配、周期、微秒及饱和次数。DIRECT 仅有量化输入，参考字取当前设置，核验向量时以返回字、耗尽和周期为准。

## 6　实验证据与实现比较

| 验证 | 实际结果 |
|---|---|
| 原 L8 | 沿用 877 帧 RTL、候选枚举、100 MHz 布线后功能仿真和独立 OOC，见[冻结结果](../reports/general/landslide_validation.json) |
| [AXI TB](../soc/tb/tb_axi.sv) | XSim 2025.1 通过 31 组、877 帧，含 359 次预期耗尽。全字、标志及[逐帧 C](../reports/soc/sim/frames.csv) 与冻结向量和周期逐一相等，最大 730、累计 67347 |
| 接口专项 | AW/W 两种先后顺序及同时到达、跨通道并发、读写背压、WSTRB、SLVERR、对齐、高地址别名、非法头、部分列、忙时拒绝、复位打断、超时重装、连续帧、长短码切换、按键消抖长按和忙时按键。TB 将稳定窗口缩为 6 拍 |
| [Verilator lint](../reports/soc/lint.txt) | 无错误，有 3 个未用信号警告，两个 PROT 和原排序器 best 高位 |
| Python 与 PC C | 原 model 下 26 项 unittest 通过。另有 [C 对照](../soc/tb/channel.py) 的 201 个量化边界、每个字段全部 32 种补码及上节实验 |
| [ARM 指令与 RTL 联合仿真](../reports/soc/cosim.txt) | Unicorn 执行实际发布的 ARM ELF，经 [MMIO 适配](../soc/tb/bus.cpp) 驱动 Verilator 编译的真实 AXI+L8。9 次装头、121 帧有效结果逐一对照 Python，另强制 1 次超时。覆盖 KEY1、非法输入、H 复用、种子、SWEEP、忙时保护、STOP、恢复、未检测错误和 CSV 原始计数。直接向量 40、50、300、820 通过 |
| 采集和绘图 | 模拟 UART 走 PC 采集代码，2 个配置、7 张图通过，正式入口拒绝模拟 CSV。指令测试只模拟 FIFO、计时器和总线交易，不验证 PS7、SmartConnect 物理时延、DDR、电气连接或实测速率 |
| 实板 | 纯 PL、PS+PL、UART、真实速率及 BER/BLER 均待测。没有生成伪造实测表 |

下表均为 50 MHz 布线后结果。BRAM 为 36 Kb 等效。四行 TNS/THS 均为 0，DSP 均为 0。功耗为 Vivado 无向量总片上估计。

| 设计 | LUT | FF | BRAM | WNS / WHS ns | W |
|---|---:|---:|---:|---:|---:|
| L8 OOC | 4061 | 2444 | 0 | +9.036 / +0.094 | 0.114 |
| 双 ROM BIST 含 ILA | 5881 | 6033 | 22 | +8.656 / +0.057 | 0.130 |
| PS+PL plain | 5061 | 3687 | 0 | +9.230 / +0.047 | 1.690 |
| PS+PL ila | 8450 | 9159 | 10 | +8.996 / +0.029 | 1.711 |

两套 PS+PL 综合分别为 5200 LUT / 3702 FF / 506 LUTRAM / 2 SRL / 0 BRAM，8394 LUT / 8479 FF / 506 LUTRAM / 747 SRL / 10 BRAM。布线后分别为 506 LUTRAM + 2 SRL 和 530 LUTRAM + 577 SRL。分层取自 [plain](../reports/soc/plain/utilization_hierarchical.rpt) 和 [ila](../reports/soc/ila/utilization_hierarchical.rpt)。

| 实现层次 | plain LUT / FF | ila LUT / FF |
|---|---:|---:|
| decoder | 4154 / 2444 | 4158 / 2444 |
| AXI 握手，orb 减 regs | 35 / 90 | 35 / 90 |
| 寄存器、控制和按键 LED，regs 减 decoder | 407 / 495 | 409 / 495 |
| SmartConnect | 452 / 625 | 452 / 625 |
| ILA / debug hub | 0 / 0 | 2934 / 4731 加 449 / 741 |
| 其余含复位与顶层，按总数差额 | 13 / 33 | 13 / 33 |

GPIO 合并在寄存器模块内，未虚分子项面积。调试工程整体增加 3389 LUT、5472 FF、10 BRAM、约 0.021 W。两版功耗置信度 Low，PS7 估计各占 1.529 W，无法从总功耗差直接推导核心能效。独立核比较沿用同条件 OOC。同样的 L8 源码会因边界、逻辑共享、物理布局和探针出现不同 LUT 和路径。

- [plain 最差 Setup](../reports/soc/plain/critical_setup.rpt) 从 hard_bits[8] 到 codeword_out[32] 的 CE，9.979 ns，布线 8.811 ns。最差 Hold 从 tag 到 best_prefix。7277 条可布线网络全部完成。DRC 和 methodology 均 0 项。
- [ila 最差 Setup](../reports/soc/ila/critical_setup.rpt) 从排序器 local_min[7][9] 到 remaining[0]，10.589 ns，布线 7.154 ns。最差 Hold 在 ILA 内。14557 条可布线网络全部完成。[DRC](../reports/soc/ila/drc.rpt) 无 Error，保留 dbg_hub 的 PDCN-1569 ×3 和 RTSTAT-10 ×1。[方法学](../reports/soc/ila/methodology.rpt) 保留 LUTAR-1 ×4、XDCB-5 ×2。
- 两套 `check_timing.rpt` 均为 0 无时钟端点、0 未约束内部端点。1 个按键输入、4 个 LED 输出无同步外部延迟。板级 50 MHz 为约束和工具报告值，尚未用仪器测量。

## 7　重新构建

在仓库根目录执行。现成文件只需核验。重建 plain 或 ila 会重建对应的生成目录，请先关闭相应 Vivado 工程并另存需保留的自定义文件。不要用新结果覆盖原 L8 目录。纯 PL 若需另建可用 `python scripts/general/run.py l8 board review_50mhz`，另用新目录自己的 bit 和 LTX。

```powershell
python soc/scripts/check_freeze.py
python -m unittest discover -s model
python soc/tb/channel.py
wsl -e verilator --lint-only --sv -Wall -Wno-fatal -f scripts/general/rtl.f soc/rtl/orb_regs.sv soc/rtl/orb_axi.v
python soc/scripts/run.py sim
python soc/scripts/run.py plain
python soc/scripts/run.py ila
```

[构建 Tcl](../soc/scripts/build.tcl) 建立 PS7 与 IP、Validate、生成 BD 及 HDL wrapper，依次运行 synth_1、impl_1 至 write_bitstream，保存报告和 checkpoint，检查时序、DRC 及导出含 bit 的硬件平台。GUI 在 `soc.xpr` 打开 Block Design → system，Address Editor 查地址。Open Synthesized Design / Open Implemented Design 后按第 2 节查看 Netlist、Schematic、Device、时序、布线及分层资源。`routed.dcp` 可单独打开。XSim 只测外设与 L8，BD 另由 Vivado 校验和实现。

### 已构建的裸机版本

本机原生 GCC 用于 PC 对照。交叉构建在已有 WSL Ubuntu 24.04、libLLVM20 下，工作区局部解包 Clang 20、LLD、Newlib 和静态编译器辅助库，不安装操作系统到板上。首次执行脚本需要 apt 源可用。`build/soc/arm/orb.map` 可核验符号。自带入口设置 SVC 栈、开启 VFP、清 BSS 并调用 main，UART/计时器走 MMIO。ELF32 ARM EABI5 hard-float，入口 0x00100000，无动态段及未解析符号。只用于复位、初始化 DDR 后的 JTAG 轮询测试。无需 Linux、文件系统、DMA、Boot Image 或板端 Python。

```powershell
wsl -e sh soc/standalone/build.sh
wsl -e python3 -m pip install --target build/soc/wslpy unicorn==2.1.4 pyelftools
wsl -e sh soc/tb/build.sh
wsl -e python3 soc/tb/cosim.py
python soc/tb/plot_check.py
python soc/scripts/package.py
```

联仿需要 WSL 的 g++、make 和 Verilator，本次用 5.047。绘图需主机 matplotlib。打包会验证 `artifacts.json`、XSA 内 bit、调试总线 128 位，并从本版 XSA 提取初始化 Tcl。两版 PS 时钟、UART、地址一致，复制相同的裸机 ELF。若修改硬件地址或时钟，须同步驱动常量、重新构建和核验。

### Vitis 2025.1 原生平台路径，尚未通过

本机有 Vitis 2025.1 CLI，安装带 `.vitis_for_hls` 标记，未找到 ARM 裸机 GCC。两版 XSA 都生成了 SDT，识别 ps7_cortexa9_0 和 standalone，但 [服务端异常](../reports/soc/vitis_server_excerpt.txt) 明确缺 `Vitis\data\emulation\platforms\zynq\sw\a9_linux\qemu`。创建平台时安装自身请求复制此目录。没有创建假目录，也未安装其他版本。当前没有 Vitis BSP 或 `vitis.elf`。已发布的 `orb.elf` 来自上面的独立构建。

要使用厂商流程，在同版完整 Embedded Development 环境启用 Zynq-7000、对应平台支持和 ARM GNU 工具，指定空工作区。以下为待验证的复现入口。

```powershell
$env:ORB_VARIANT='ila'
$env:ORB_WORKSPACE='D:\G3S1\VLSI\Project\build\soc\ws_ila_full'
& C:\Xilinx\2025.1\Vitis\bin\vitis.bat -s soc/scripts/vitis_app.py
```

也可在 Unified IDE 新建 Platform Component，选择同版 `soc.xsa`、ps7_cortexa9_0、standalone 域 bare，Build。以该 XPFM 建空 Application，导入 `soc/ps/` 的 C 和头文件，保留 BSP 启动文件，不导入 `soc/standalone/start.S`。选择 DDR 链接，链接 libm、完整 Newlib 和浮点格式支持，建议栈及堆各至少 64 KiB。构建后检查 map 和 UART，单独保留 Vitis 结果。当前脚本的应用步骤尚未执行到。

## 8　第二步，PS+PL 上板联调

以下由操作者执行，**本次没有执行连接、复位或下载**。本机确认 `C:\Xilinx\2025.1\Vivado\bin\xsdb.bat` 可启动并识别相关命令。PS 复位会中断已有程序，先保存 BIST 结果并关闭 Vivado 硬件目标。

1. 断电，按 S1 p.35 和 S2 p.39 建议将 J13 设为 JTAG（图示右侧两针，按板上标识核对方向），避免 SD 启动已有程序。接 USB-JTAG 和独立 USB-UART，打开 SW1。设备管理器找 CP210x 的 COM 号。串口开 115200、8N1、无流控。同一 COM 口只交给一个终端或脚本。
2. 在 Vivado 2025.1 命令环境启动 `hw_server`，另开命令行运行 `xsdb`。以下是 XSDB 交互命令。先执行 connect、targets，核对唯一目标，名称不同时用 `targets -set 编号` 按列出的编号选择 A9 #0。若 CPU 已停则略去 stop。不要在多板未区分时执行复位。

```tcl
connect -url tcp:127.0.0.1:3121
targets
set dir D:/G3S1/VLSI/Project/build/soc/ila
targets -set -filter {name =~ "ARM*#0"}
rst -system
after 1500
targets -set -filter {name =~ "ARM*#0"}
stop
fpga -file $dir/soc.bit
source $dir/ps7_init.tcl
ps7_init
ps7_post_config
mrd 0x43C00000 2
```

3. `ps7_init` 初始化 MIO、PLL、时钟和 DDR，`ps7_post_config` 释放 PL。未正常完成初始化不要访问 AXI。确认 ID=4F524238、VERSION=00010000 后，在同一会话继续。换 plain 时一起换目录。

```tcl
dow $dir/orb.elf
con
```

4. 查看 `ORB8 1.0` 和 READY。若错过横幅，发 STATUS。含 ILA 版可在运行后用 Hardware Manager 连接同一 hw_server，指定该目录 `soc.ltx` 并 Refresh Device。不要再次 Program Device。若看不到调试核，确认 PS 时钟和 post_config 已完成。
5. 确定性诊断依次输入 `MODE MANUAL`、`CODE HAM7`、`LW 7`、`HW 3`、`LLR 1 -1 -1 -1 -1 -1 -1`，按 KEY1。对应原向量 300，预期 `PL_CW=0x0 DECODE_FAIL=0 CYCLES=5`。脚本支持 BCH31 0…298、HAM7 299…426、CRC64 817…848。建议覆盖第 40、50、300、820 帧，包括短延迟、耗尽、不同长度和高 32 位。
6. 正常手动实验逐行发送以下命令。按 KEY1 记录全链路，再按一次噪声应变化，重新设置同一 SEED 后可复现。另测 `CHANNEL CLEAN` 和不合法 `CW 0x1`。勿把 DIRECT、CLEAN 用于随机信道曲线。

```text
MODE MANUAL
CODE BCH31
SNR 2.0
LW 40
HW 8
SEED 12345
SCALE 0.125
MSG 0x12345
```

7. 再发 `MODE BATCH`、`FRAMES 10000`、`SWEEP 0 6 1`，按 KEY1。试长按、运行时再按、运行时改参数和 STOP，确认只启动一轮，LED1 指示批量、LED2 运行、LED3 完成、LED4 只在系统错误时亮。保存完整扫描和独立的 STOP 记录。切换三种码和搜索边界后逐一检查。
8. 如需复查 BIST，先停 PS 工作并断电，按第 2 节重新下载纯 PL。两套 bit 不可同时使用。上述流程不写 Flash。

## 9　PC 采集、统计口径与绘图

[采集脚本](../soc/pc/collect.py) 逐行配置并等 READY，默认等按键。`--run` 可代替按键，`--snr 2` 取单点，`--sweep 0 6 1` 取扫描。Ctrl+C 在接收期间发 STOP。`--timeout` 是串口空闲秒数，默认 1800，大任务可增加。每次用新前缀，已有文件拒绝覆盖。COM5 换为实际端口。

```powershell
python -m pip install pyserial matplotlib
python soc/pc/collect.py COM5 build/captures/check300 --diag 300
python soc/pc/collect.py COM5 build/captures/b40 --code BCH31 --frames 10000 --seed 12345 --scale 0.125 --lw 40 --hw 8
python soc/pc/collect.py COM5 build/captures/b20 --code BCH31 --frames 10000 --seed 12345 --scale 0.125 --lw 20 --hw 4
python soc/pc/collect.py COM5 build/captures/bscale --code BCH31 --scale 0.0625
python soc/pc/collect.py COM5 build/captures/h --code HAM7
python soc/pc/collect.py COM5 build/captures/c --code CRC64
python soc/pc/plot.py build/captures/b40.csv build/captures/b20.csv build/captures/bscale.csv --out build/captures/bch_plots
python soc/pc/plot.py build/captures/h.csv build/captures/b40.csv build/captures/c.csv --out build/captures/code_plots
```

`FIELDS` 为表头，`DATA` 为每点统计。保留原始 .txt 和带 source 的 .csv，诊断只保留文本。[空模板](../soc/pc/template.csv) 给出列顺序。实测另存板号、跳线、固件与 bit 哈希、串口号、异常说明。`pl_hz` 来自配置值 50000000，未在线测频。使用相同码型、起始种子、帧数、扫描顺序做配对对比。改变码长会改变每帧消耗的随机数个数。

- 设有效返回帧数 M，累计核心周期 Csum。每帧保留发送字，分别与硬判字、PL 字异或。码字 BER 的分母是 nM，信息 BER 为 kM，BLER 为 M。信息位错误按相同位置提取差分。正常耗尽帧全部纳入。`exhausted` 为硬件耗尽，`post_frames` 为返回字不同，`undetected` 为未耗尽且校验为零但返回字不同，`nonzero` 为返回字 Syndrome 非零。这些计数可能重合。
- `attempted = valid + timeouts + io_errors`，异常率按已尝试数，未启动的剩余帧不作样本。帧异常终止任务，保留错误和之前有效样本，零分母输出 nan。装载失败在计时前单列 ERROR CONFIG，valid=0。`clips` 按有效帧 nM 计。长期累加用 64 位。未观察到错误只表示这批计数为 0。
- 平均周期 Csum/M，单帧微秒为 C/50。核心信息吞吐率为 $kMf/C_{sum}$，历史口径为 $kMf/(C_{sum}+M)$，后者计入每帧一拍最短间隔，两者均不含配置与 AXI。f 用 MHz 时为 Mbit/s。历史口径是最短间隔估计，AXI 逐帧系统有额外开销。
- PS 全局计时器按 CPU/2，约 333.333 MHz。`system_mbps = kM × (666666666/2) / ps_ticks / 10^6`。每点第一帧前到统计输出前，包含随机消息、编码、信道、量化、自检、传输、译码、比较和轮询。排除预配置、等待按键、起始横幅、点末 UART 输出和点间输出。运行中交互会干扰计时，正式测试保持静默。错误帧也消耗系统时间，处理吞吐率不等于无误交付速率。
- [绘图](../soc/pc/plot.py) 生成译码前后 BER、BLER、平均周期、最大周期、核心与历史口径、端到端吞吐率、饱和率共七图。同图叠加多个 LW/HW 或缩放因子。正式入口仅接受 source=uart 且完整的输入，STOP、异常和模拟数据单独保留。零事件点在 1/分母位置用空心三角标出，该标记也不代表置信上界。

## 10　汇报和验收记录

| 汇报主线 | 当前可复核材料 | 现场补充 |
|---|---|---|
| ORBGRAND 与 VLSI 优化 | 历史 OOC、候选验证、排序重叠、分拆和校验阵列 | 结合独立核最差路径讲面积与周期权衡 |
| 独立 L8 与 FPGA | 相同器件下的 OOC、双 ROM 实现、877 帧仿真及文件哈希 | 实板日期、LED、ILA 终态、异常和重复次数待填 |
| PS+PL 通信 | 两套实现、裸机程序、诊断向量、PC 信道与联合仿真 | UART 原始记录、实测 BER/BLER、核心周期与系统吞吐率待填 |

实板验收仍须确认 PS 初始化、DDR 稳定性、JTAG 启动、真实 UART、50 MHz 下按钮与 LED 体验。独立入口未启用缓存，PS 浮点信道和串行 MMIO 可能主导总耗时，须以目标机计时判断。未加入排名计数，未扩展冻结核心。
