# ORBGRAND V0 / V1

当前实现为 BCH(31,21) 的 Basic ORBGRAND 软件参考和串行 RTL Baseline。
已按 [DEVELOPMENT.md](DEVELOPMENT.md) 阅读 Abbas 2022 全文，V1 使用 **STRICT_LW**；
Python 同时提供 **ABBAS_SCHEDULE**。本次开发停在 V0/V1，等待代码审查。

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
`constraints/baseline.xdc` 仅指定 10 ns 时钟，器件是暂定参考型号，尚未确认实际板卡封装/速度等级。
没有板级引脚、I/O 延时约束或实现结果。报告在 [reports/v1/synthesis](reports/v1/synthesis)。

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

## 已知限制与待审查项

- 只支持固定 BCH(31,21)、5-bit LLR、LW≤20、HW≤4，未实现运行时 H 加载、其他码长或其他 RTL 搜索策略。
- 顺序排序器的动态读写 MUX 和寄存器开销较大，465 拍排序占短搜索帧的主要延迟；保留其作为 V1 基准。
- Verilator 的 3 条 `PINCONNECTEMPTY` 对应父 FSM 不使用的子模块 busy；
  1 条 `UNUSEDSIGNAL` 是仅供观察的 `iter_lw`；1 条 `UNUSEDPARAM` 是用于说明定点规格的 `FRAC_BITS`。
  使用 `-Wno-fatal` 保留全部诊断，没有关闭对应检查；直接使用默认 `-Wall` 会因这些警告返回非零。
- 项目模式波形窗口无法显示整个 151,294-bit TB 参考数组，XSim 会提示显示/日志大小限制；RTL 信号仍记录在 WDB，功能检查通过。
- OOC 缺少实际时钟缓冲位置及 I/O 时序预算，DRC 提示 Zynq PS7 缺失；这些保持为独立译码核心的集成待办。
  10 ns 下仍有负 WNS；尚未做布局布线、板上验证、Fmax 扫描、功耗或大样本 FER/BER 测量。
- V2 Abbas 并行阵列、Bitonic 排序以及 V3/V4 优化均未实现。请先审查 V0/V1 的 RTL、TB 和波形。
