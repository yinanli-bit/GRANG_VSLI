# AX7020 PL 独立测试平台

本目录在原 V1 `orbgrand_top` 外围增加 ROM、自检控制、计数器和板级 I/O。
译码器、算法、LLR 量化和 STRICT_LW 搜索策略保持不变；没有 PS、AXI、Vitis 或嵌入式程序。
ILA 在板级综合网表中插入，RTL 行为仿真不需要厂商仿真模型。

V1 已完成仿真、综合、布局布线、bitstream 生成、Program Device 和 50 MHz 实板验证。
统一性能基准见 [V1_BASELINE.md](../docs/V1_BASELINE.md)；冻结整理仅更新资料，不修改已验证设计。

## 官方依据与引脚

依据工程内 [ALINX AX7020 官方教程 V1.01](<../docs/cource_s1_ALINX_ZYNQ(AX7020)2023开发平台FPGA教程V1.01.pdf>)。
以下页码同时是 PDF 页序号和页面印刷的 `x / 281`，已核对表格及原理图片段。

| 项目 | 采用值 | 教程依据 |
|---|---|---|
| 芯片 | XC7Z020-2CLG400I；Vivado `xc7z020clg400-2` | 第 28、31、94 页 |
| PL 时钟 | 单端 50 MHz，3.3 V；U18 | 第 36–37 页，图 5-3 及引脚表 |
| 测试复位 | PL KEY1，N15；未按=1，按下=0 | 第 59–60 页，图 7-16 及引脚表 |
| LED1 | M14，0 点亮 | 第 58–59 页，图 7-13 及引脚表 |
| LED2 | M15，0 点亮 | 同上 |
| LED3 | K16，0 点亮 | 同上 |
| LED4 | J16，0 点亮 | 同上 |
| I/O 标准 | LVCMOS33 | 第 34 页 PL bank 供电；第 103–104 页标准说明 |
| JTAG | 板载 FT232HL USB-JTAG 接口 | 第 33–34 页 |
| 启动跳帽 | 实际 J13 保持 SD Card 模式，USB-JTAG 下载与 ILA 已验证可用 | 教程第 35 页说明启动选择；本项目现场验证，未要求切换跳帽 |
| 下载 | Hardware Manager / Auto Connect / Program Device | 第 114–115 页 |
| ILA / LTX | 下载后观察探针；可用 MARK_DEBUG 插入 | 第 115–122 页 |

KEY1 是本平台选择的 **PL 用户按键**，没有使用 CPU/PS 复位按键。
直接使用板载 50 MHz，未倍频或分频，XDC 时钟周期为 20 ns。
按钮经两级同步后转换为译码器所需的同步高有效 reset；同步寄存器 INIT=0 使配置后自动启动。
仅对异步按钮到第一级同步器 D 的路径作 false path；LED 没有同步外部接收器，其输出路径作 false path。
内部同步数据路径均参与 Setup/Hold 检查。

## 结构与行为

```mermaid
flowchart LR
    C[U18: 50 MHz] --> B[BIST FSM and counters]
    K[N15: KEY1] --> S[Two-stage reset synchronizer]
    S --> B
    R[299 x 208-bit synchronous ROM] --> B
    R --> D[Unchanged orbgrand_top]
    B -->|start / reset| D
    D -->|done / fail / word / message| B
    B --> L[Four active-low LEDs]
    B --> I[ILA]
    D --> I
```

`frames.mem` 由原 `tb/vectors/llrs.mem` 和 `expected.mem` 打包，每条记录：

```text
[154:0]   LLR input
[185:155] expected codeword
[206:186] expected message
[207]     expected decode_fail
```

全部 299 帧，包括 138 帧预期搜索失败。比较整个 `{decode_fail,message,codeword}`：
只要与 Golden 一致，即计入 pass_count；decode_fail=1 本身不是测试失败。
正常运行自动完成一轮后保持结果。按住并释放 KEY1 清除计数并重跑，可在译码中取消当前事务。
正常帧间隔为译码延迟加 3 拍，包括 ROM 与检查握手；周期统计只统计译码器接受 start 到输出 done 的间隔。

超时门限为 2,048 拍，参数只用于测试平台。未完成时计一次测试失败和超时，停止本轮并保持译码器复位，
不将未测试的帧计为成功。V1 最大正常译码延迟为 990 拍。

| LED | 状态 |
|---|---|
| LED1 | 测试运行中点亮；整轮约数毫秒，肉眼可能看不清该短脉冲 |
| LED2 | 测试停止/完成后点亮，包含超时停止 |
| LED3 | 全部 299 帧通过且无测试失败时点亮 |
| LED4 | 任一结果不匹配或超时时点亮 |

正常最终状态为 LED2/LED3 亮、LED1/LED4 灭，`led_n=4'b1001`。
配置 DONE 与板上电源灯不能代替自检结果。

## 构建与验证

在仓库根目录执行：

冻结版本保留已有 `frames.mem`；前两条是历史打包/验证命令，会写入原目录，不应在冻结副本原地重跑。
需要重新生成向量时使用独立工作副本，其余实验命令选择新的实验名。

```powershell
python -m board.generate_rom
python -m board.verify_rom
python scripts/run_board_sim.py --tb tb_ax7020 --name review_board_sim
python scripts/run_board_sim.py --tb tb_bist_faults --name review_fault_sim
python -m unittest discover -s board -p "test_*.py" -v
python scripts/run_board.py --name review_ax7020_50mhz
```

每个实验名必须新建，避免覆盖已有结果。`run_board.py` 自动创建工程、综合、插入 ILA、
执行 opt/place/route，保存各阶段 DCP，再生成报告。
只有 Setup/Hold 非负、routing errors=0、bitstream DRC 无 Error，才生成 `.bit` 和 `.ltx`。
之后写入 `ready_to_program.json`，记录构建文件哈希；下载脚本校验该记录。
不会通过修改 DRC severity 或关闭内部时序检查来放行下载。

主要文件：

| 文件 | 用途 |
|---|---|
| `board_config_pkg.sv` | 帧数、计数器位宽、结果格式 |
| `vector_rom.sv` | 可综合、同步读、初始化 block ROM |
| `orbgrand_bist.sv` | ROM 地址、start/done 握手、比较、计数、超时 |
| `ax7020_top.sv` | 未修改译码器的连接、复位同步、LED、MARK_DEBUG 总线 |
| `ax7020.xdc` | 经官方教程核对的时钟、引脚和路径例外 |
| `tb_ax7020.sv` | 真正译码器、自动运行/复位恢复、逐帧 Golden 和时间戳检查 |
| `tb_bist_faults.sv` | 独立检查控制器的结果错误、标志错误、超时故障注入 |
| `build.tcl` | 板级综合、ILA、布局布线、报告、bitstream 门限 |
| `program.tcl` | Hardware Manager/JTAG 发现、下载、采样 |

构建文件在 `build/board/<实验名>/`，报告在 `reports/board/implementation/<实验名>/`。
自检仿真及故障注入日志在 `reports/board/simulation/`。
根目录 README 汇总本次最终结果和可用构建名。

本次可直接使用的构建为 `build/board/ax7020_50mhz_ila/`，`.bit/.ltx/routed.dcp` 已生成；
20 ns 下 WNS=8.568 ns、WHS=0.042 ns，routing errors=0、bitstream DRC 无 Error。
2026-12-09 22:56 已成功下载并取得真实 ILA CSV/VCD，结果见下节；早期“仅交付文件”的记录保留为历史状态。
重现下载和采集可执行：

```powershell
python scripts/program_board.py --build build/board/ax7020_50mhz_ila
```

`run_board.py --from-project <XPR>` 可将源哈希匹配的已有综合工程复制到新实验，避免重复综合；
原工程按只读打开。普通从源码构建不需要此选项。
若旧工程的 XDC 文本格式发生变化，字节哈希检查会拒绝复用；此时省略该选项重新综合。
`run_impl.py`、`run_board.py`、`run_board_sim.py` 均提供 `--rtl-filelist` 选择同接口的其他核心版本，
默认保持 V1 文件列表；相对源码路径以仓库根目录为基准。

## 下载与实板验证

打开 SW1 并确认正常供电，连接板上的 **USB-JTAG**，避免误接 USB-UART。
本次实际 J13 保持 **SD Card** 模式，已验证不影响 USB-JTAG 下载 PL bitstream 和 ILA 调试，无需切换或制作 SD 卡镜像。
先检测，再对已完成的构建下载：

```powershell
python scripts/program_board.py --probe
python scripts/program_board.py --build build/board/review_ax7020_50mhz
```

脚本要求恰好一个 JTAG target 和一个 xc7z020 器件，避免对不明确的目标下载。
成功下载后预留 20 ms（按 50 MHz、299 帧及超时门限计算足够完成一轮），再采集 ILA，保存 CSV/VCD并检查终止状态与计数。
输出中的 `programmed` 和 `hardware_verified` 是不同字段：下载成功不能代替硬件自检通过。
扫描不到目标、ILA 不可用或采样无法确认终止结果时，会保留日志并报告阻塞。
CSV 解析器的人工夹具测试只验证解析逻辑，不是硬件采样证据。

GUI 步骤：

1. 在 Vivado 2025.1 打开该构建目录的 `ax7020_bist.xpr`，或直接打开 Hardware Manager。
2. 选择 **Open Target → Auto Connect**，确认出现目标 FPGA `xc7z020`。教程示例名为 `xc7z020_1`，实际名称以扫描结果为准。
3. 右键 FPGA，选择 **Program Device**。Bitstream 选择 `ax7020_bist.bit`，Debug probes 选择同一构建的 `ax7020_bist.ltx`。
4. 点击 Program，确认工具报告配置成功，再观察四个 PL 用户 LED。正常结果是 LED2/LED3 亮。
5. 在 Hardware ILA 中选择 u_ila，Run Trigger/Run Immediate 可读取已保持的最终计数。
   如需捕获动态过程，先设置触发再按下、释放 KEY1。可用 debug_control bit3 的 done、bit9 的 complete 或 bit11 的测试失败触发。
6. 检查 frames=299、passed=299、failed=0、decode_failures=138、timeouts=0；V1 参考 max_cycles=990、total_cycles=218452。
7. 导出 Hardware ILA CSV 后可运行 `python scripts/check_hardware_capture.py <CSV路径>`。

ILA 深度为 1,024，不能同时存下整轮约 219k 拍；整轮功能由 ROM 比较器与累计计数确认。
probe 输入有一拍流水延迟，所有探针同属自由运行的 50 MHz 时钟域。
JTAG 调试器时钟需满足 AMD Debug Hub 的频率关系，若无法发现 ILA，应检查自由运行时钟和下载器 TCK 设置，
不要改用依赖 PS 软件启动的 FCLK。
本阶段只做 JTAG 易失性配置，不烧写 QSPI/SD 启动镜像；教程第 115 页说明 PL-only 工程不能直接完成其 Flash 固化流程。

## 已完成的真实硬件验证

证据位于 [jtag_20261209_225608](../reports/board/hardware/jtag_20261209_225608)：
[vivado.txt](../reports/board/hardware/jtag_20261209_225608/vivado.txt) 记录 `PROGRAM_DEVICE_SUCCEEDED device=xc7z020_1`，
以及 2026-Dec-09 22:56:29 的 ILA 触发和采集；[status.json](../reports/board/hardware/jtag_20261209_225608/status.json)
记录 `programmed=true`、`hardware_verified=true`。
原始 [CSV](../reports/board/hardware/jtag_20261209_225608/hardware_capture.csv) 与
[VCD](../reports/board/hardware/jtag_20261209_225608/hardware_capture.vcd) 均已存在，验证结论有实际文件依据，不以截图代替。

| ILA 计数 | 实际值 |
|---|---:|
| 最后帧索引 / 完成帧数 | 298 / 299 |
| 通过 / 硬件测试失败 | 299 / 0 |
| 预期译码失败 / 超时 | 138 / 0 |
| 最后帧 / 最大译码周期 | 990 / 990 |
| 累计译码周期 | 218452 |

1024 个采样均为保持的完成状态，`debug_control=0x670`，最后实际结果与期望结果一致。
VCD 只记录变化，终态总线没有变化，文件较小；其五条调试总线与 CSV 对应。
整轮功能由 BIST 逐帧比较和累计计数确认，采集并未保存全部 299 帧的动态轨迹。
冻结整理时实际执行的只读复核命令：

```powershell
python scripts/check_hardware_capture.py reports/board/hardware/jtag_20261209_225608/hardware_capture.csv
```

下载前 `ready_to_program.json` 和早期延期/失败日志保持原样，不能用其中的 false 字段覆盖本次真实成功记录。
本轮仅复核现有文件，没有再次 Program Device、改变驱动或操作板卡。

## 连接故障与现场修复记录

- J13 因亚克力保护板限制保持 SD Card 模式。实际成功下载及 ILA 调试确认本实验不需要更改该启动选择。
- 初次无 JTAG Target 的现场原因是 SW1 未打开，以及 Windows 将 FT232H 下载器绑定到 Efinix libusbK 驱动。
- 打开 SW1、安装 Vivado Cable Drivers，并在设备管理器改为 **FTDI USB Serial Converter 2.12.36.20** 后解决。
- 21:13–21:46 的失败日志保留在 `reports/board/hardware/jtag_20261209_21*/`；22:01 的
  [探测日志](../reports/board/hardware/jtag_20261209_220107/vivado.txt) 已识别 `arm_dap_0 xc7z020_1`，22:56 成功下载及采集。

供电、驱动版本与跳帽状态来自用户现场调试记录；成功识别、Program Device 和 ILA 结果另有原始日志/采集支持。

## ILA 探针格式

| 探针 | 位宽 | 高位到低位 |
|---|---:|---|
| debug_control | 12 | bit11 测试失败、10 all_passed、9 complete、8 running、7 timed_out、6 last_match、5 expected_fail、4 decode_fail、3 decoder_done、2 decoder_busy、1 decoder_start、0 rst |
| debug_counts | 54 | timeout_count / decode_fail_count / fail_count / pass_count / frame_count / frame_index，各 9 位 |
| debug_cycles | 80 | total_cycles[31:0] / max_cycles[15:0] / last_cycles[15:0] / cycle_count[15:0] |
| debug_actual | 53 | 最后完成帧的 decode_fail / message / codeword |
| debug_expected | 53 | 当前 ROM 对应的 expected_fail / expected_message / expected_codeword |

当前帧完成后 ROM 会前进；中间帧的 debug_actual 与 debug_expected 可能分别属于上一帧和下一帧。
结果比较发生在 done 观测沿，最终停在最后一帧时两者对应同一帧。

实现命令参考 AMD UG835 2025.1 的
[create_debug_core](https://docs.amd.com/r/2025.1-English/ug835-vivado-tcl-commands/create_debug_core)、
[connect_debug_port](https://docs.amd.com/r/2025.1-English/ug835-vivado-tcl-commands/connect_debug_port)、
[write_debug_probes](https://docs.amd.com/r/2025.1-English/ug835-vivado-tcl-commands/write_debug_probes) 和
[wait_on_hw_ila](https://docs.amd.com/r/2025.1-English/ug835-vivado-tcl-commands/wait_on_hw_ila)。
