# ORBGRAND · V1 基线、V2 Abbas 复现与 V3 架构优化

## AX7020 · 冻结 L8 与 PS+PL

**2026-12-20 上板入口**　[100 MHz 文件、回归、时序对比和 50 MHz 备用步骤](docs/L8_100MHZ.md)。升频工程从 Git 导出经原 50 MHz 哈希核对的 L8，保留当前分支已有的核心文件差异。实板验证由操作者完成。

[集成说明、寄存器表、上板步骤和验收清单](docs/V3_GENERAL_PS_PL_INTEGRATION.md) · [源码和测试](soc) · [独立报告](reports/soc)

保留原 877 帧纯 PL 双 ROM 自检。新增 GP0 AXI4-Lite、KEY1 启动、PS 裸机信道和串口实验。两套 50 MHz PS+PL 工程已导出 bit、DCP、XSA，调试版另有 LTX。AXI 回归 877 帧通过，独立 Cortex-A9 ELF 与 RTL 联合仿真 121 帧通过。本机 Vitis 平台创建受安装缺项阻塞，ELF 由 Clang/LLD 链接。纯 PL 和 PS+PL 均待实板验证，尚无板测通信曲线。

## V3-General · 八错 Landslide

[设计、实测和复现命令](docs/V3_GENERAL_OPTIMIZATION.md) · [配置与向量清单](tb/general/vectors/profiles.json) · [分组性能](reports/general/landslide_profiles.csv) · [综合与布线](reports/general/landslide_implementation.csv) · [核验记录](reports/general/landslide_validation.json)

2026-12-15 在 `dev/v3-general` 上由 `6cc12b4` 的 G4/G19 重构。单个网表可重载任意支持范围内的二元 H，n=2…64、r=1…min(16,n−1)、LW 上限 1…40、HW 上限 1…8。配置口 `cfg_hw` 扩为 4 位。保留 Q5、精确双拍最小值选择和 ABBAS_SCHEDULE。返回原位完整码字和失败标志。

L4/L8 采用同一 Landslide 生成器和分库存储，四个相邻 LW 共享前缀。水平展开 4/8 路，每拍最多比较 16/32 个多错。两版均通过 877 帧 RTL 和 100 MHz 布线后功能网表验证。最高已测通过 111.111 MHz，125 MHz 均有 Setup 违例。

| 100 MHz OOC | LUT / FF | WNS / WHS ns | 原 805 帧总周期 | BCH31 平均周期 | CRC64 平均周期 |
|---|---:|---:|---:|---:|---:|
| G4 | 3729 / 2606 | +0.495 / +0.155 | 145660 | 101.505 | 1579.219 |
| G19 | 5707 / 3149 | +0.595 / +0.151 | 80696 | 70.943 | 753.938 |
| L4 | 3661 / 2280 | +0.162 / +0.107 | 49132 | 45.478 | 402.281 |
| L8 | 4062 / 2444 | +0.393 / +0.069 | 39996 | 41.341 | 281.406 |

BCH31 沿用 299 帧 LW20/HW4，CRC64 使用同一组 32 帧 LW40/HW4。只跑固定 BCH 时原 V3-parallel 更快。原通用架构见 [G4/G19 数据](reports/general/implementation.csv)。

AX7020 选择 L8 双 ROM。50 MHz 含 ILA 的板级系统为 5881 LUT、6033 FF、22 BRAM36 等效，WNS/WHS 为 +8.656/+0.057 ns。BIST 仿真 31 组、877 帧符合预期，其中 359 帧为预期译码失败。**未执行下载或真实上板验证。**

本地 [工程](build/general/l8/board/split_50mhz/general.xpr) · [BIT](build/general/l8/board/split_50mhz/general.bit) · [LTX](build/general/l8/board/split_50mhz/general.ltx) · [哈希](reports/general/l8/board/split_50mhz/ready.json)

## 固定 BCH 的 V3 优化

**V3 固定码型结果（2026-12-14）** · [优化报告与复现命令](docs/V3_OPTIMIZATION.md) · [同条件比较](reports/v3/comparison.csv) · [板级产物哈希](reports/v3/parallel/board/ax7020_50mhz/ready_to_program.json)

V3 在 `dev/v3-optimization` 保持 V2c 的完整 ABBAS_SCHEDULE 与顶层接口。共享精确奇偶排序和单错旁路，分别构建逐拍发射、全并行两版多错核心。每份 filelist 只选择一个核心。

| 50 MHz OOC | LUT / FF | WNS / WHS ns | 平均 / 最大周期 | 信息吞吐率 Mbit/s |
|---|---:|---:|---:|---:|
| V2c | 8746 / 2765 | 3.071 / 0.074 | 56.826 / 90 | 18.158 |
| [V3 逐拍](scripts/v3/stream.f) | 4605 / 1137 | 8.657 / 0.086 | 39.980 / 62 | 25.622 |
| [V3 全并行](scripts/v3/parallel.f) | 3938 / 1357 | 11.144 / 0.096 | 16.789 / 23 | 59.024 |

两版通过 299 帧 RTL、100 MHz OOC 布线后功能网表及板级 BIST 仿真。吞吐率按 299 帧与帧间隔换算。全并行版最高已测通过 153.846 MHz OOC，AX7020 实际构建固定 50 MHz。
本地 [BIT](build/v3/parallel/board/ax7020_50mhz/ax7020_bist.bit) 和 [LTX](build/v3/parallel/board/ax7020_50mhz/ax7020_bist.ltx) 已就绪。**V3 未执行 Program Device，未进行实板验证。**

## V1 与 V2 历史基线

历史版本的 `build/` 产物仅存在于各自的本地构建目录，新工作树不会携带这些被 Git 忽略的文件。原始性能报告与 V1 采集证据保留在 `reports/`。

V1 实现了 BCH(31,21) 的 Basic ORBGRAND 软件参考和串行 RTL Baseline。
已按 [DEVELOPMENT.md](DEVELOPMENT.md) 阅读 Abbas 2022 全文，V1 使用 **STRICT_LW**；
Python 同时提供 **ABBAS_SCHEDULE**。V1 已完成仿真、综合、布局布线、bitstream 生成、Program Device 和
AX7020 **50 MHz 真实硬件验证**，原始 ILA CSV/VCD 采集于 2026-12-09 22:56:29（UTC+8）。
V1 已冻结于 `81a9a5f9d25c296834e1e2e2a0f4209dd026c9fc`，统一基准见 [docs/V1_BASELINE.md](docs/V1_BASELINE.md)。
2026-12-10 在独立分支 `dev/v2-abbas` 完成 V2a/V2b/V2c 仿真、50/100 MHz OOC 实验及 50 MHz 板级 bitstream 准备。
V2 原理、复现差异和结果见 [docs/V2_REPRODUCTION.md](docs/V2_REPRODUCTION.md)；**V2 尚未 Program Device 或真实上板验证**，等待人工审查。

## 配置与接口

固定配置：`N=31, K=21, R=10, Q=5, FRAC_BITS=3, LW_MAX=20, HW_MAX=4`。
这是当前唯一已验证的 RTL 配置，package 用于统一常量，不承诺任意改参可用；迭代器明确支持 HW=0..4。

- BCH 生成多项式 `g(x)=x^10+x^9+x^8+x^6+x^5+x^3+1=0x769`，GF(2⁵) 本原多项式 `0x25`。
- `codeword[i]` 对应 xⁱ；系统信息为 `codeword[30:10]`。
  `H[:,i]=x^i mod g(x)`，最低 10 列为单位阵。
- `llr_in[i*5 +: 5]` 为第 i 位的 5 位二补码 LLR 编码，范围 −16..15。
  LLR>0 判 1，零判 0。幅度为 5 位无符号数，`abs(-16)=16`。
- 软件量化先乘 8，恰好半整数时向远离零的方向舍入，再饱和至 −16..15。
- 精确排序键为 `(abs(LLR), original_index)`。原始索引 0-based，算法 rank 1-based。

顶层 [orbgrand_top.sv](rtl/orbgrand_top.sv) 接口：

```systemverilog
input  logic         clk, rst, start;
input  logic [154:0] llr_in;
output logic         busy, done, decode_fail;
output logic [30:0]  codeword_out;
output logic [20:0]  message_out;
```

`rst` 为同步高有效复位，优先于 start。仅在上升沿采到 `!busy && start` 时锁存一帧；
busy 时 start 和外部 LLR 变化不影响当前事务。start 是电平握手，持续为高会在下一次空闲沿再次接受一帧。
done 为单周期脉冲，完成时 busy=0；最早在其后的上升沿接受下一帧。
结果和失败标志保持到下一次接受或复位，接受新帧时清零。
搜索耗尽时 `decode_fail=1`，输出该帧原始硬判决及其高 21 位，仅作诊断。
零 syndrome 表示找到合法码字，不保证等于实际发送码字。

## 模块划分与原理

| 文件 | 职责 |
|---|---|
| `model/bch.py` | GF(2) 余数、GF(2⁵) 根推导、BCH 系统编码、H 列与 syndrome |
| `model/orbgrand.py` | 独立 combinations 枚举、两种策略、量化、译码结果和查询数 |
| `model/generate_vectors.py` | 有向/固定种子随机向量、期望输出、SHA-256 清单 |
| `rtl/common/bch_config_pkg.sv` | 固定规格；通过常量调用 `h_column(i)` 生成 H 列 |
| `rtl/common/hard_decision.sv` | 组合硬判决和无符号幅度 |
| `rtl/common/syndrome_calc.sv` | 固定 H 列的组合 XOR 校验 |
| `rtl/common/reliability_sorter.sv` | 每拍一个相邻比较的冒泡排序，同步交换幅度、原始索引与 H 列 |
| `rtl/serial/partition_iterator.sv` | 按 LW/HW/尾部 rank 顺序遍历互异整数分拆，无候选 ROM |
| `rtl/serial/decoder_core_serial.sv` | 每拍最多校验一个非零候选，返回排序坐标错误掩码或失败 |
| `rtl/common/word_generator.sv` | 排序掩码映射回原始位置并翻转 |
| `rtl/orbgrand_top.sv` | 帧锁存、零 syndrome 快速路径、排序/核心握手与结果寄存 |

前后端与 Decoder Core 分离。核心只接收 `sc` 和 `sorted_h`，返回 `done/decode_fail/error_mask`；
调用者在核心 busy 期间保持 sorted_h 稳定。后续更换核心无需修改索引映射。
`scripts/rtl.f` 仅包含上述可综合 RTL，TB 不在综合文件列表内。

STRICT_LW 首先检查零模式，之后按 `(LW, HW, λ_P, …, λ_2)` 升序，
其中 `λ_1>…>λ_P≥1`，`LW=sum(λ)`，搜索限于 LW≤20、HW≤4。
迭代器递增最内层 λ₂，再推进 λ₃、λ₄，最大 rank 用残差计算：
`λ_1=LW−sum(λ_2…λ_P)`。最小和界 `P*a+P*(P−1)/2` 用于结束当前扫描。
残差采用 8 位有符号算术，最小和界采用 8 位无符号算术。
核心计算 `sc XOR sorted_H[λ_1−1] XOR …`，首个零结果即停止。

ABBAS_SCHEDULE 软件参考按论文 IV-D 提前检查全部 31 个单比特，然后检查同样顺序的多比特候选。
它可能与 STRICT_LW 得到不同结果；本测试集有 5 帧策略结果不同。
同批命中的确定性优先顺序是本项目约定，不宣称等同论文作者未公开的 RTL。
论文阅读记录、模块握手及周期边界详见 [design_notes.md](docs/design_notes.md)。

## 运行方法

在项目根目录执行，V0 仅需要 Python 标准库。已在 Python 3.11 上运行。

以下为初始开发命令，其中向量生成和原 V1 仿真/综合脚本会写入固定目录。
冻结后保留现有向量和报告；需要复跑这些历史命令时使用独立工作副本。新增实现和板级仿真流程使用新的实验名。
只读核对真实硬件采集可执行 `python scripts/check_hardware_capture.py reports/board/hardware/jtag_20261209_225608/hardware_capture.csv`。

```powershell
python -m unittest discover -s model -p "test_*.py" -v
python -m model.generate_vectors --seed 0x202231 --random-frames 256
python scripts/run_sim.py --tb tb_partition_iterator
python scripts/run_sim.py --tb tb_frontend
python scripts/run_sim.py --tb tb_decoder_core_serial
python scripts/run_sim.py --tb tb_orbgrand
python scripts/inspect_waveforms.py
```

仿真脚本查找 PATH 中的 xvlog，或当前已安装的 `C:/Xilinx/2025.1/Vivado/bin`。
其他安装路径可传 `--vivado-bin ".../Vivado/bin"`。
每次执行 xvlog、xelab、xsim，并检查 TB 的 PASS 标记及 fatal 信息。
独立构建目录为 `build/<tb>/`，命令、返回码和日志保存在 `reports/v1/<tb>/`。
脚本处理 Windows Vivado batch 参数中等号的引用，以及 Tcl 路径中的斜杠。

本地 WSL Ubuntu 已安装 Verilator，可执行：

```powershell
python scripts/run_lint.py
python scripts/run_synth.py --part xc7z020clg400-2
```

综合脚本创建 `build/vivado_v1/orbgrand_v1.xpr`，正式区分 sources_1 和 sim_1，
先执行项目模式 behavioral simulation，再执行 OOC synthesis 和资源/时序/DRC 报告。
原 V1 `constraints/baseline.xdc` 仅指定 10 ns 时钟；该历史 OOC 综合实验没有板级引脚约束。
器件型号已在本次 AX7020 官方教程第 94 页确认。原始报告保留在 [reports/v1/synthesis](reports/v1/synthesis)，
新增布局布线/板级实验见后文，各自独立保存。

仿真后可用 Vivado 打开 `build/tb_orbgrand/tb_orbgrand.wdb` 查看 RTL 内部波形。
协议 VCD 为 `build/tb_orbgrand/protocol.vcd`。
`python scripts/inspect_waveforms.py --plot` 额外使用 matplotlib 绘制
[关键波形](reports/v1/waveform_review.png)；基本验证不依赖 matplotlib。

## 向量格式

`tb/vectors/manifest.json` 记录种子、帧名、两种策略期望结果摘要和所有 `.mem` 文件 SHA-256。
默认生成 43 帧有向测试和 256 帧随机测试，共 299 帧；随机包括任意量化 LLR 和 BPSK/AWGN 样本。
随机集用于功能覆盖，不作为 FER/BER 测量。
所有 `.mem` 均为一行一条记录、最高有效十六进制位在左，填充高位为零。
向量槽位 i 总在 `i*width +: width`。

| 文件 / 位宽 | 字段（高位在前） |
|---|---|
| `llrs.mem` / 155 | 31 个 5-bit LLR，原始位置 0 在最低 5 位 |
| `expected.mem` / 93 | `[92:62]` 排序错误掩码，`[61:53]` 查询数，`[52]` fail，`[51:31]` message，`[30:0]` word |
| `frontend.mem` / 506 | `[505:196]` sorted H，`[195:41]` ind，`[40:31]` syndrome，`[30:0]` 硬判决 |
| `partitions.mem` / 28 | `[27:23]` LW，`[22:20]` HW，`[19:0]` 四个 5-bit 降序 rank，λ₁ 在最低槽位，未用槽位为零 |
| `core.mem` / 361 | `[360:352]` 查询数，`[351:321]` 错误掩码，`[320]` fail，`[319:310]` sc，`[309:0]` 排序 H 列 |

查询数包含零模式；失败时等于 352，错误掩码为零，输出保留硬判决。
核心 TB 在初始零检查之外，每观察一次 `check_valid` 加一；这些计数器不进入 RTL 综合。
`vector_counts.svh` 提供 TB 长度和有向帧索引，与向量一起重新生成。

## 实际验证结果

2026-12-07 至 2026-12-08，Vivado/XSim 2025.1 Build 6140274；日志与报告保存在 [reports/v1](reports/v1)。

| 检查 | 结果 |
|---|---|
| Python unittest | 10 项通过；GF 根推导、H 秩/余数、编码、全部 36,456 个 HW≤4 非零错误、小码型全码本参考及搜索边界 |
| 候选集合 | STRICT_LW 352 个（HW=0/1/2/3/4：1/20/90/147/94）；ABBAS_SCHEDULE 363 个 |
| 迭代器 XSim | 352 项逐项一致；背压稳定、复位重启通过；无背压完整枚举 519 拍，候选间隔 1–4 拍 |
| 前后端 XSim | 299 帧；全部 32 种 LLR 编码；排序索引、H 列、硬判决、syndrome 和还原码字一致 |
| 独立核心 XSim | 1,155 例，包括全部 1,024 种 BCH syndrome、128 组置换和 3 组人工列；结果和查询数一致 |
| 全链路 XSim | 299 帧 codeword/message/fail/queries 一致；138 帧预期搜索失败，30 帧快速完成 |
| 事务/波形 | 303 次完成、2 次复位取消；busy 时 start、连续帧、done 脉宽和空闲结果保持通过 |
| Vivado 项目模式仿真 | 同一全链路 TB 通过 |
| Verilator lint | 0 error，5 条保留的未使用警告，详见下文 |

从接受 start 的上升沿到 done 上升沿的时钟间隔：

| 场景 | 周期 |
|---|---:|
| 零 syndrome | 1 |
| 排序（从排序器接受到 done） | 465 |
| 第一非零候选命中 | 472 |
| 有向 HW=2 / 3 / 4 首次命中 | 481 / 500 / 549 |
| 第 352 个候选命中 | 986 |
| 搜索耗尽 | 990 |
| 299 帧均值 / 中位数 / P95 | 730.608696 / 892 / 990 |

完整逐帧数据见 [frame_cycles.csv](reports/v1/tb_orbgrand/frame_cycles.csv)。这些是当前功能测试集统计，
平均值不代表某个 Eb/N0 下的性能。单帧无重叠时下一帧最早在 done 后一拍接受，因此最大帧间隔为 991 拍。
352 是候选总数，与 990 拍延迟的口径不同。

最终 OOC 综合结果（2026-12-08，`xc7z020clg400-2`，10 ns，Vivado 默认 rebuilt hierarchy）：

| 项目 | 结果 |
|---|---:|
| 总 LUT / FF | 2,635 / 914 |
| BRAM / DSP | 0 / 0 |
| 排序器 LUT / FF | 2,270 / 648 |
| 核心 LUT / FF（含迭代器） | 327 / 73 |
| WNS / TNS | −0.303 ns / −9.452 ns |

**综合完成，10 ns 时序预估尚未达标。** 最差路径从迭代器 λ₄ 寄存器到核心命中结果寄存器使能，
报告数据通路延时 10.092 ns，14 级逻辑；这是未布局布线的估计，不能据此宣称 Fmax。
资源和详细路径分别见 [utilization.rpt](reports/v1/synthesis/utilization.rpt) 与
[timing_synth.rpt](reports/v1/synthesis/timing_synth.rpt)。
`check_timing` 无未约束内部寄存器端点、无组合环和 latch 环，但有 157 个输入、55 个输出未设置 I/O 延时。
Vivado 还报告 OOC 时钟位置缺失、排序器 primitives 较多不适于直接 floorplan，以及未启用并行综合等提示；
未为消除这些提示增加板级逻辑或修改综合策略。

## 原 V1 基线限制

- 只支持固定 BCH(31,21)、5-bit LLR、LW≤20、HW≤4，未实现运行时 H 加载、其他码长或其他 RTL 搜索策略。
- 顺序排序器的动态读写 MUX 和寄存器开销较大，465 拍排序占短搜索帧的主要延迟；保留其作为 V1 基准。
- Verilator 的 3 条 `PINCONNECTEMPTY` 对应父 FSM 不使用的子模块 busy；
  1 条 `UNUSEDSIGNAL` 是仅供观察的 `iter_lw`；1 条 `UNUSEDPARAM` 是用于说明定点规格的 `FRAC_BITS`。
  使用 `-Wno-fatal` 保留全部诊断，没有关闭对应检查；直接使用默认 `-Wall` 会因这些警告返回非零。
- 项目模式波形窗口无法显示整个 151,294-bit TB 参考数组，XSim 会提示显示/日志大小限制；RTL 信号仍记录在 WDB，功能检查通过。
- 原综合 OOC 缺少实际时钟缓冲位置及 I/O 时序预算，DRC 提示 Zynq PS7 缺失。
  原报告的 10 ns 综合 WNS 为负；新增布局布线结果单独报告，保留该历史数据。
- V1 冻结时仅有串行实现。V2、V3 后续结果分别见各版本报告。

## V1 布局布线评估（2026-12-09）

原实现评估保留了 V1 译码器功能。此次冻结整理未改动任何 `rtl/` 文件；开始整理时已有的注释/格式和学习笔记改动完整保留。
现有 V1 仿真/综合报告均保留，
起始快照和 SHA-256 清单在 [baseline_snapshot](reports/v1_impl/baseline_snapshot)。
正式比较使用综合前已经加入周期约束的独立实验；Vivado 2025.1、`xc7z020clg400-2`、默认 opt/place/route 指令、最多两线程。

```powershell
python scripts/run_impl.py --period 10 --name review_ooc_10ns
python scripts/run_impl.py --period 20 --name review_ooc_20ns
python scripts/run_impl.py --period 9.5 --name review_ooc_scan_9p5ns
python scripts/summarize_impl.py
```

实验名必须新建，已有目录不会覆盖。实现流程重新综合，然后执行 `opt_design`、`place_design`、`route_design`。
各阶段 DCP 在 `build/v1_impl/<实验名>/`；统一报告在 `reports/v1_impl/<实验名>/`，包括：
utilization、Setup/Hold timing_summary、critical_setup/hold、route_status、DRC、methodology、check_timing、power。
[summary.json](reports/v1_impl/summary.json) 和 [summary.csv](reports/v1_impl/summary.csv) 从实际报告生成。

| 实验 | 时钟条件 | LUT / FF | BRAM / DSP | WNS / TNS (ns) | WHS / THS (ns) | 结果 |
|---|---|---:|---:|---:|---:|---|
| 原 V1 综合 | 100 MHz / 10 ns | 2635 / 914 | 0 / 0 | −0.303 / −9.452 | 未报告完整 Hold | 综合完成；Setup 估计未达标 |
| OOC 正式布局布线 | 100 MHz / 10 ns | 2599 / 914 | 0 / 0 | 0.072 / 0 | 0.156 / 0 | 通过内部 Setup/Hold |
| OOC 正式布局布线 | 50 MHz / 20 ns | 2597 / 914 | 0 / 0 | 8.443 / 0 | 0.139 / 0 | 通过内部 Setup/Hold |
| OOC 扫描 | 125 MHz / 8 ns | 2633 / 914 | 0 / 0 | −0.731 / −24.348 | 0.115 / 0 | Setup 失败 |
| OOC 扫描 | 111.111 MHz / 9 ns | 2624 / 914 | 0 / 0 | −0.321 / −7.478 | 0.124 / 0 | Setup 失败 |
| OOC 扫描 | 105.263 MHz / 9.5 ns | 2607 / 914 | 0 / 0 | 0.276 / 0 | 0.116 / 0 | 通过内部 Setup/Hold |

正式 10 ns 目录为 `ooc_10ns_constrained`，20 ns 为 `ooc_20ns`。
`ooc_10ns` 是保留的流程检查实验，周期在综合后加入，不用于正式频率比较。
扫描的各次实现互相独立，不用修改同一个已布线 DCP 的时钟来冒充重新实现。
各正式实验 routing errors=0；OOC 数据端口没有 PartPin 位置和 I/O 时序预算，
因此 212 条缺少边界延时的 methodology 提示保留。`HD.CLK_SRC=BUFGCTRL_X0Y0` 是虚拟父级时钟来源，
不是板级引脚；这里的通过仅涵盖孤立译码器内部路径，不代表完整系统时序或板上验证。

10 ns 最差 Setup 路径为 `u_core/u_iterator/lambda4_reg[3]/C` → `u_core/error_mask_reg[15]/CE`，
Hold 为顶层 FSM 到 decode_fail 寄存器；20 ns 同样以候选产生至命中控制为关键路径。
按同一次布线结果的 `1000/(period−WNS)` 计算，10 ns 拓扑的 Setup 频率估计约 100.73 MHz；
这不是重新布局后的最大频率保证。独立扫描的最高已测通过频率是 **105.263 MHz（9.5 ns）**，
111.111 MHz（9 ns）失败；9.0–9.5 ns 之间未进一步细扫。单次布局结果不保证随约束严格单调，也不代表所有布局种子的全局最优值。
扫描图见 [clock_scan.png](reports/v1_impl/clock_scan.png)，可用 `python scripts/plot_impl.py`（可选 matplotlib）重建。

译码周期没有变化。299 帧平均 730.608696 拍、最大 990 拍：

| 条件 | 平均 / 最大译码延迟 | 最小帧间隔下的信息吞吐率 |
|---|---:|---:|
| 100 MHz OOC | 7.3061 / 9.9000 µs | 2.8704 Mbit/s |
| 50 MHz OOC | 14.6122 / 19.8000 µs | 1.4352 Mbit/s |

吞吐率使用 K=21 和平均帧间隔 `平均译码周期+1`，是该功能测试集下的调度换算，
不包含原 TB 人为插入的空闲周期，也不是某个 Eb/N0 下的统计性能。
未满足时序的扫描点不报告为有效吞吐率。

100/50 MHz OOC 的 vectorless 总片上功耗估计分别为 0.149/0.126 W。
50 MHz 的动态/静态为 0.023/0.103 W，环境默认 25°C、250 LFM、无散热片、typical process，置信度 Medium，
没有 SAIF 活动文件。这些是工具默认条件下包含器件静态项的估计，不是 AX7020 电源实测，也不用于与论文 ASIC 作绝对对比。

## AX7020 50 MHz PL 独立测试

板级文件和操作说明见 [board/README.md](board/README.md)，其中记录官方教程页码、完整引脚表、系统框图、ILA 探针格式及详细 GUI 下载步骤。
本平台使用 U18 上的实际 50 MHz；KEY1 N15 复位；低有效 LED 使用 M14/M15/K16/J16；全部 I/O 为 LVCMOS33。
依据为教程第 28/31/34/36–37/58–60/94/103–104 页，未猜测板卡参数。

```powershell
python -m board.generate_rom
python -m board.verify_rom
python scripts/run_board_sim.py --tb tb_ax7020 --name review_board_sim
python scripts/run_board_sim.py --tb tb_bist_faults --name review_fault_sim
python scripts/run_board.py --name review_ax7020_50mhz
python scripts/program_board.py --probe
python scripts/program_board.py --build build/board/review_ax7020_50mhz
```

新 ROM 复用原始 299 帧向量及期望结果。BIST 比较整个 `{decode_fail,message,codeword}`，
正常时 pass_count=299、fail_count=0；138 次预期 decode_fail 另行计数。
时钟周期计数、frame/pass/fail/decode_fail/timeout 计数及最后结果经 ILA 观察。
超时门限 2048 拍，超时停止并保持译码器复位；按 KEY1 清零和重跑。
板级握手的帧间开销为 3 拍，50 MHz 下按同一测试集换算的信息吞吐率约 1.4313 Mbit/s。

已执行的验证：独立 Python 对打包 ROM 重新译码 299 帧通过；50 MHz 自检 TB 的全部帧、独立周期时间戳、自动启动和复位恢复通过；
错误码字、错误 decode_fail 和缺失 done 的故障注入均被发现；CSV 检查器的 3 个人工夹具测试通过。
最终行为仿真日志为 `reports/board/simulation/tb_ax7020_filelist` 和 `tb_bist_faults`。
测试平台用独立边沿时间戳检查周期计数，不将 V1 的延迟常数写进通过条件，方便后续替换核心。
早期 TB 的复位等待方式未按时结束，改为时钟边沿采样后通过；失败诊断日志仍保留。
板级 lint 0 error、11 条保留警告，其中新增的 INIT 警告对应 FPGA 配置初始化，5 条未使用总线对应综合后连接的 ILA。

下载脚本只接受已通过 20 ns Setup/Hold、无 routing error、无阻挡 bitstream DRC 的构建，并校验文件哈希。
会分别记录 `programmed` 与 `hardware_verified`，采不到实际硬件结果时不会报告板上通过。
早期发现不到 JTAG 的日志及当时的延期记录保留在 `reports/board/hardware/`，反映当时状态。
后续已修复供电和驱动问题，22:01 的探测成功识别 `xc7z020_1`，22:56 完成 Program Device 和真实 ILA 采集。
实际 J13 保持 **SD Card 启动模式**，不影响本次 USB-JTAG 下载及 ILA 调试，无需制作 SD 启动镜像。
现场调试确认初次失败由 SW1 未打开及 Efinix libusbK 驱动绑定冲突导致；打开 SW1、安装 Vivado Cable Drivers，
并切换为 **FTDI USB Serial Converter 2.12.36.20** 后解决。详细过程见 [board/README.md](board/README.md)。

最终板级构建为 **`ax7020_50mhz_ila`**，报告位于
[reports/board/implementation/ax7020_50mhz_ila](reports/board/implementation/ax7020_50mhz_ila)。

| 板级项目 | 50 MHz / 20 ns 结果 |
|---|---:|
| LUT / FF | 4,372 / 4,330 |
| BRAM / DSP | 10 RAMB36 + 1 RAMB18（10.5 个 36K 等效）/ 0 |
| WNS / TNS | 8.568 / 0 ns |
| WHS / THS | 0.042 / 0 ns |
| 可布线网络 / 已完成网络 / routing errors | 7,777 / 7,777 / 0 |
| 未约束内部端点 | 0 |
| bitstream DRC | 0 Error，5 条 Warning 保留 |
| 总片上 / 动态 / 静态功耗估计 | 0.124 / 0.018 / 0.107 W（显示值有独立舍入） |
| behavioral simulation | 299 帧通过，预期 decode_fail=138，测试 fail=0，timeout=0 |
| 真实 ILA 验证 | 299 帧全部通过，预期 decode_fail=138，硬件测试 fail=0，timeout=0 |
| 真实 ILA 周期计数 | 最大 990，累计 218452；平均 730.608696 拍 |
| bitstream generated / device programmed / hardware verified | 是 / 是 / 是 |

真实证据目录为 [jtag_20261209_225608](reports/board/hardware/jtag_20261209_225608)，包含
[Vivado 下载日志](reports/board/hardware/jtag_20261209_225608/vivado.txt)、[硬件状态](reports/board/hardware/jtag_20261209_225608/status.json)、
[原始 CSV](reports/board/hardware/jtag_20261209_225608/hardware_capture.csv) 和 [原始 VCD](reports/board/hardware/jtag_20261209_225608/hardware_capture.vcd)。
冻结时实际重跑 CSV 检查器，1024 个终态采样全部一致；VCD 中五条调试总线与 CSV 一致。
这是完整 BIST 运行后的累计结果，未捕获整轮逐帧波形；138 帧预期搜索失败仍计为测试通过，不代表 BER/FER 为零。

板级最差 Setup 路径为 `u_decoder/u_core/u_iterator/lambda4_reg[3]/C` → `u_decoder/u_core/error_mask_reg[16]/CE`，
数据路径延时 10.922 ns、16 级逻辑；Hold 为 `u_bist/total_cycles_reg[13]/C` → `u_bist/total_cycles_reg[16]/D`。
最高已通过的 **OOC 实现频率为 105.263 MHz**，真实上板只验证 **50 MHz**；未进行板上超频或电源功耗测量。
约 1.4313 Mbit/s 的板级信息吞吐率由实际累计译码周期与仿真已核对的 3 拍帧间开销换算，并非独立外部流量测量。

最终下载文件：

- [ax7020_bist.bit](build/board/ax7020_50mhz_ila/ax7020_bist.bit)
- [ax7020_bist.ltx](build/board/ax7020_50mhz_ila/ax7020_bist.ltx)
- [routed.dcp](build/board/ax7020_50mhz_ila/routed.dcp)
- [ax7020_bist.xpr](build/board/ax7020_50mhz_ila/ax7020_bist.xpr)

重现已经通过的板级下载及采集流程可执行（本轮冻结整理未重新下载）：

```powershell
python scripts/program_board.py --build build/board/ax7020_50mhz_ila
```

`ready_to_program.json` 保存 bit/LTX/DCP 哈希和已通过的实现门限，其 `programmed=false` 是下载前快照，不作最终硬件状态。
最终硬件状态以 `jtag_20261209_225608/status.json` 及原始采集为准；旧报告没有被改写。
本次完整板级实现复用了 `ax7020_50mhz_release` 的匹配综合工程，再在新目录保存 ILA 约束并完成 opt/place/route/bitgen；
使用 `--from-project` 时脚本核对 RTL/XDC/ROM 源哈希，不允许将修改后的 RTL 与旧综合结果混用。
默认不指定该选项时会自动从源码执行完整综合。
ILA 自动插入需要已保存的工程综合 run 和专用 debug XDC，本次最终流程使用 `save_constraints -force` 写入新建的 debug 文件，
没有向 `board/ax7020.xdc` 写入 ILA 约束，原 V1 约束保持原样。板级 XDC 当前字节哈希与构建前记录存在文本格式差异，
已用综合/布线 DCP 内保存的原约束逐行复核一致；原 provenance 保留，核对结果见最终复核记录。
早期工具参数诊断和失败实验完整保留在独立目录。

5 条 DRC Warning 为厂商 Debug Hub 中的 3 条 PDCN-1569、1 条无可布线负载提示 RTSTAT-10、1 条 Zynq PS7 提示 ZPS7-1；
methodology 保留 Debug Hub 的 4 条异步复位 LUT 提示和 2 条 XDC 对象查找效率提示。
这些没有降级或关闭。异步按钮与静态 LED 的时序例外在 XDC 中显式说明，其余内部路径受检查。
带 BIST/ILA 的 vectorless 功耗估计低于裸 OOC，并不能说明增加这些逻辑更省电：两者的边界、默认活动传播和静态器件项不同，
未使用真实运行 SAIF，也未测量板卡供电。

新增 OOC、板级构建及板级仿真脚本均接受 `--rtl-filelist`，默认 `scripts/rtl.f`。
后续核心版本提供同名 `orbgrand_top` 和相同端口契约，通过独立 RTL 文件列表选择；无需修改 ROM、自检 FSM、计数器或板级引脚。
文件列表中的相对源码路径按仓库根目录解析。这里只提供版本选择入口，未创建 V2 实现。
已报告实验的执行脚本快照在 `reports/v1_impl/flow_snapshot/` 和板级报告的 `build_script_used.tcl`，便于追溯。
早期实现分类和诊断索引见 [EXPERIMENTS.md](reports/v1_impl/EXPERIMENTS.md)。
[validation_platform.json](reports/v1_impl/validation_platform.json) 是 14:59 上板前的历史核对记录；
当前冻结核对及真实证据哈希见 [reports/v1_freeze/validation.json](reports/v1_freeze/validation.json)。
源码、约束、向量、脚本、性能报告和真实采集保留在 Git 范围内；`.gitignore` 显式保留硬件 VCD，忽略 build/、DCP/bit/LTX 和根目录临时运行摘要。

原始 V1 基线、OOC、带 ROM/ILA 的完整板级系统属于不同资源和功耗口径。
本次未做 FER/BER 大样本统计、板级电源测量或 PS+PL 联合开发。上述 V1 数据已由用户审查冻结；V2 结果独立列于下节。

## V2 Abbas 架构复现（2026-12-10）

工作分支 `dev/v2-abbas`，从冻结的 `81a9a5f` 建立。V1 的 333 个受保护文件保持原样；只新增 V2 RTL/向量/脚本/报告，并更新本 README 与 DEVELOPMENT。
详细模块职责、Fig.5–11 对应、窗口映射、工程约定及运行命令见 [V2_REPRODUCTION.md](docs/V2_REPRODUCTION.md)。

| 版本 | 核心/排序 | 策略 | 平均 / 最大拍数 | 预期 decode_fail |
|---|---|---|---:|---:|
| V2a | 六 Bus 固定阵列，V1 冒泡 | STRICT_LW | 484.561873 / 569 | 138 |
| V2b | 六 Bus 固定阵列，V1 冒泡 | ABBAS_SCHEDULE | 470.672241 / 550 | 134 |
| V2c | 六 Bus 固定阵列，五级精确 Bitonic | ABBAS_SCHEDULE | 56.826087 / 90 | 134 |

三阶段逐步验证：17 项 Python 测试通过；窗口/阵列 624 组、独立控制器、各版本 1155 个核心用例和 299 帧整机/板级 BIST 仿真均通过。
LW=20 六条 Bus 的有效候选数为 9/8/6/5/3/2，HW4 三时间步为 14/7/2；完整集合为 352/363 个候选。
新的板级 TB 和采集配置按 Golden 统计预期失败数，V2b/c 使用 134，不沿用 V1 的 138。
论文未公开的装填与时序细节明确记录为工程约定：LOAD 与 CHECK 分拍，核心 XOR/NOR/二维编码路径无流水。

| 版本 | OOC 条件 | LUT / FF | WNS / WHS ns | 结果 |
|---|---|---:|---:|---|
| V2a | 100 MHz / 10 ns | 5051 / 1421 | 0.087 / 0.131 | 通过 |
| V2a | 50 MHz / 20 ns | 4991 / 1421 | 7.686 / 0.066 | 通过 |
| V2b | 100 MHz / 10 ns | 4924 / 1106 | 0.357 / 0.152 | 通过 |
| V2b | 50 MHz / 20 ns | 4890 / 1106 | 6.843 / 0.140 | 通过 |
| V2c | 100 MHz / 10 ns | 10016 / 2765 | -3.397 / 0.108 | Setup 失败 |
| V2c | 50 MHz / 20 ns | 8746 / 2765 | 3.071 / 0.074 | 通过 |

OOC BRAM/DSP 均为 0；综合与 routed 结果分别保存在 [summary.json](reports/v2/summary.json) 和 [summary.csv](reports/v2/summary.csv)。
V2c 100 MHz WNS=-3.397 ns、TNS=-1908.148 ns，失败报告保留，未引入 V3 流水优化。

| 版本 | 完整板级 50 MHz LUT / FF | BRAM36 等效 | WNS / WHS ns | 换算吞吐率 Mbit/s | 功耗估计 W |
|---|---:|---:|---:|---:|---:|
| V2a | 6770 / 4837 | 10.5 | 7.025 / 0.038 | 2.153573 | 0.127 |
| V2b | 6666 / 4522 | 10.5 | 7.484 / 0.053 | 2.216723 | 0.127 |
| V2c | 10521 / 6181 | 10.5 | 3.013 / 0.050 | 17.550872 | 0.119 |

三个板级实现的 DSP=0、routing errors=0、bitstream DRC 无 Error，已生成各自 bit/LTX/DCP。
功耗为 vectorless 工具估计；吞吐率按 K=21、平均译码周期+3 换算，不是实板功耗或流量测量。
下载文件位于 `build/v2/<stage>/board/ax7020_50mhz_01/`，对应报告和 capture_expectations.json 位于 `reports/v2/<stage>/board/ax7020_50mhz_01/`。
**V2 尚未下载或真实硬件验证。** 人工审查后再开展上板，不能把 V1 的真实采集作为 V2 的证据。

复跑示例（使用新实验名）：

```powershell
python scripts/v2/run_sim.py --stage v2c --tb tb_orbgrand_v2 --filelist scripts/v2/v2c.f --vectors tb/v2/vectors/v2c --name review_top
python scripts/v2/run_flow.py --stage v2c --mode ooc --period 20 --name review_ooc20
python scripts/v2/run_flow.py --stage v2c --mode board --name review_board
```

关键 XSim 波形：[核心调度](reports/v2/waveforms/core_schedule.png)、[Bitonic 流水](reports/v2/waveforms/bitonic_pipeline.png)。
最终实验索引与保护/验证记录见 [reports/v2/EXPERIMENTS.md](reports/v2/EXPERIMENTS.md) 和 [validation.json](reports/v2/validation.json)。
V2 阶段结束时未操作设备。后续 V3 独立实验见本文开头。
