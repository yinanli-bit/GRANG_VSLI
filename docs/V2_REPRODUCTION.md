# V2 — Abbas 2022 ORBGRAND 架构复现

本阶段从冻结提交 `81a9a5f9d25c296834e1e2e2a0f4209dd026c9fc` 建立 `dev/v2-abbas`，开始时工作区干净。
V1 源码、向量、约束、报告和真实硬件证据保持原样，保护清单见 [v1_protected_sha256.json](../reports/v2/v1_protected_sha256.json)。
仅新增 V2 架构与实验，不进行自主 VLSI 优化、PS+PL 开发、设备配置或 Git 合并/提交/推送。

参考为工程内 [Abbas 2022 原论文](<references/Abbas 等 - 2022 - High-Throughput and Energy-Efficient VLSI Architecture for Ordered Reliability Bits GRAND.pdf>)，
DOI [10.1109/TVLSI.2022.3153605](https://doi.org/10.1109/TVLSI.2022.3153605)。
已核对 Section III、IV、V-C 及 Fig.5–11；PDF 第 6–9 页对应 Fig.5–11，第 11 页说明 Bitonic 的 log2(n) 级流水划分。
这是 BCH(31,21)、Q=5、LW_MAX=20、HW_MAX=4 下的缩小规模复现，保留 V1 位序、量化和顶层 ABI，非作者 128 bit / 65 nm ASIC 的逐门复制。

## 1. 三个独立版本

| 版本 | 搜索策略 | 排序器 | 核心文件 | 文件列表 |
|---|---|---|---|---|
| V2a | STRICT_LW，352 候选 | 原 V1 冒泡，465 拍 | `rtl/abbas/decoder_core_abbas.sv`、`partition_scheduler.sv` | [v2a.f](../scripts/v2/v2a.f) |
| V2b | ABBAS_SCHEDULE，363 候选 | 同一 V1 冒泡 | `rtl/abbas/v2b/decoder_core_abbas.sv`、`partition_scheduler.sv` | [v2b.f](../scripts/v2/v2b.f) |
| V2c | ABBAS_SCHEDULE，363 候选 | 精确非分段 Bitonic，5 拍 | 复用 V2b 核心；新增 Bitonic 与独立顶层 | [v2c.f](../scripts/v2/v2c.f) |

V2a 功能关卡通过后再实现 V2b，V2b 功能关卡通过后再实现 V2c；已通过的核心文件独立保留。
每份 filelist 只包含一个当前核心和一个排序器；同名模块由文件列表选择，不同时综合备用核心。
V2a 与 V1 结果等价；V2b/c 与 ABBAS_SCHEDULE Golden 比较，不能要求与 STRICT_LW 所有结果相同。

```mermaid
flowchart LR
    L[LLR frame buffer] --> H[Hard decision and initial syndrome]
    L --> S[Bubble V2a/b or five-stage Bitonic V2c]
    H --> C[Controller: zero, single, LW and fold]
    S -->|sorted H columns| W[Three registered syndrome windows]
    C -->|load, m, a and sc| W
    W --> X[Six fixed XOR buses and valid-gated NOR]
    X --> P[Two-dimensional priority encoder]
    C -->|m and a| P
    P --> M[Sorted-coordinate error mask]
    M --> G[Common word generator]
    S -->|original indices| G
    H --> G
    G --> O[codeword, message and decode_fail]
```

零 syndrome 的顶层快速路径与 V1 相同：不排序，1 拍完成。事务不重叠，busy 期间忽略外部 start/LLR 变化，done 为单周期。

## 2. 论文与 RTL 对应

| 论文内容 | RTL 实现 | 验证 |
|---|---|---|
| Section III 整数分拆与边界式 (3) | `partition_scheduler` 只枚举 LW 和 HW4 固定最小 rank a；每批内候选由固定连接同时产生 | 独立 combinations Golden 校验完整空间 |
| Fig.5/7 三组 syndrome 寄存器 | [syndrome_windows.sv](../rtl/abbas/syndrome_windows.sv)：SR1/SR2 各 12×10 bit，SR3 为 5×10 bit，另有 s_comp 寄存器 | 624 组窗口/阵列向量 |
| Fig.5/6 六条 Bus、固定错位 XOR/NOR | [xor_bus_array.sv](../rtl/abbas/xor_bus_array.sv)：genvar 固定取槽，不动态寻址候选 | LW=20 各 Bus 为 9、8、6、5、3、2 |
| Fig.8/9，P>3 时间复用 | fold=a=lambda4，s_comp=sc XOR s_a，禁用第一条 Bus，调整相同三组窗口 | LW=20 的 a=1/2/3 为 14、7、2 |
| Fig.11 二维优先选择 | [abbas_priority_encoder.sv](../rtl/abbas/abbas_priority_encoder.sv)：每行选择最小 j，再选最小 Bus | 人工多命中、零值 syndrome、所有核心期望掩码 |
| Section IV-D 提前单比特检查 | V2b 同时比较全部 31 个 sorted_H 列，最低 rank 优先 | 1155 个核心用例，全部 363 个候选的耗尽检查 |
| Section V-C，非分段 Bitonic | [reliability_sorter_bitonic.sv](../rtl/abbas/reliability_sorter_bitonic.sv)，32 输入、5 个寄存器级 | 299 帧排序、列/索引一致性、各流水位置复位 |
| Fig.11 原始位置恢复 | 复用冻结的 word_generator、hard_decision、syndrome_calc | 顶层 299 帧与独立 Golden 逐项比较 |

### 槽位、排名、位置和数值

`s_r` 是可靠性 rank r 对应的 R=10 bit 校验矩阵列；r 不是 syndrome 数值。
物理槽位 j、b、l 在下面公式中为 1-based，SV packed slice 的地址为 `(slot-1)*R`。
原始码字位置 ind 为 0-based，保持 `(abs(LLR), original_index)` 排序规则。

对每个批次 LW=m，a=0 表示 HW2/3；a>0 表示固定 lambda4=a 的 HW4：

```text
SR1[l] = s_(m-3a-l)       l=1..12
SR2[j] = s_(j+a)          j=1..12
SR3[b] = s_(b+a)          b=1..5
s_comp = sc              a=0
s_comp = sc XOR s_a      a>0

Bus 1 (b=0):  s_comp XOR SR1[j]   XOR SR2[j]
Bus b+1:      s_comp XOR SR1[j+b] XOR SR2[j] XOR SR3[b]
```

HW4 有 T=a，因此这正是 DEVELOPMENT 第 7.2 节 `m-T-2a-l` 的逻辑槽位映射。
例如 m=20、a=1、b=1、j=2 时，得到 (lambda1,lambda2,lambda3,lambda4)=(14,3,2,1)。
HW2/3 使用 a=0；HW4 禁用 b=0，只使用另外五条 Bus。

连接约束 `j>b`、`j+b<=12` 以及在 LW_MAX 下永不成立的 lane 在编译期裁除。
运行时有效性要求 `lambda1>lambda2`，即 `m>4a+2j+b`；b=0 另要求 a=0。
零值列可以是真实输入，**hit=lane_valid && NOR(check)**，不能把论文红色 0 当成合法数据命中。
一次 HW2/3 检查最多 33 个有效候选，HW4 三个时间步分别检查 14、7、2 个。

窗口从稳定的 sorted_H 装填时可以有输入选择器；所有选择都在寄存器之前，加载次数按批次计。
XOR 阵列只接编译期常量槽位，没有逐候选 H 地址 MUX、候选 ROM 或多个串行迭代器。
RTL 保留 12/12/5 的寄存器组布局，综合可移除在本缩小参数下没有负载的槽位位段。

## 3. 控制、优先级与工程约定

V2a：零模式 → 对每个递增 m 检查单比特 m → HW2/3 并行批次 → 依次固定 a 检查 HW4。
V2b/c：零模式 → 全部 N=31 个单比特同时检查 → 递增 m 的 HW2/3 和 HW4。
HW4 仅在 `4a+6<=m` 时生成任务；m=20 有三个任务。

同批命中按项目 Golden 顺序确定：HW2 先于 HW3，然后按最小 lambda3、lambda2 选择；HW4 按 a、lambda3、lambda2。
全部单比特同时命中时选择最低 rank。先看完整命中向量再选赢家，不因某个低优先 lane 先出现而提前终止。

以下是**工程约定/复现差异**，不声称来自作者私有 RTL：

- 使用 DEVELOPMENT 7.2 的逻辑槽号表达 HW4 平移，未逐像素照搬 Fig.9 中前导禁用槽的绘图布局。
- 每批先在 LOAD 边沿并行装填真实窗口，后在 CHECK 边沿采样 XOR/NOR/优先结果；未把窗口准备隐藏为零周期。
  核心组合判决路径没有插入流水寄存器。论文的一个 time step 不能直接替代这里测出的时钟周期。
- 最坏核心延迟为 V2a 100 拍、V2b/c 81 拍，包含零检查、装填和结束握手；不是 352/363 个时钟。
- 保留固定 BCH H 列，未实现论文可编程 H memory；输出仍按 V1 ABI 返回 N 位排序坐标掩码，复用原后端恢复原始位置。
- Bitonic 使用 32 个条目和显式 invalid bit，排序 key 为 `{invalid,magnitude,original_index}`。
  填充项的幅度为零也能排到最后，不依赖可能与有效幅度冲突的哨兵常量。
- 遵照 Section V-C，每个 Bitonic merge 规模占一个流水级，级内有 1/2/3/4/5 层组合比较，共 15 层、5 拍。
  输入采样寄存器属于接口，未给 Decoder Core 增加自主流水、重定时或帧间重叠。

## 4. 实际功能验证

Python 原 10 项测试和新增 7 项布局/采集解析测试全部通过，见 [python_tests_final.txt](../reports/v2/python_tests_final.txt)。
Golden 继续使用冻结的 combinations 枚举和 BCH 多项式模型，不用硬件调度器作为唯一参考。

| 检查 | 实际结果 |
|---|---|
| 全部多比特候选 | 331 个，逐项与 combinations 一致，无遗漏/重复/非法 rank；加零与单比特后为 352/363 |
| 独立窗口/固定阵列 | 624 组通过，包括所有 m/a、真实/逆序/全零/重复列、多候选命中及禁用 lane |
| 独立控制器 | V2a 的 100 步、V2b 的 81 步序列通过；busy start、提前 stop、复位和重启通过 |
| 独立 Decoder Core | 每版本 1155 例通过；含全部 1024 种真实 BCH syndrome、128 组置换及 3 组人工列 |
| Bitonic | 299 帧全部排序/列/索引一致，精确 5 拍，填充项最后；busy 输入变化和各流水位置复位通过 |
| 整机 | 每版本复用 V1 的 299 帧输入；结果/掩码、合法码字多项式余数、done、连续帧、复位和 LLR 平局通过 |
| PL BIST 行为仿真 | 每版本 299 帧全部通过，硬件测试失败和超时为 0；周期计数与独立边沿时间戳一致 |
| Verilator | 三个目标均无 Error；保留未使用观测信号/参数和空 busy 端口等诊断，无关闭检查 |

V2a 的新 expected.mem/core.mem 与冻结 V1 期望一致。
核心用例实际覆盖了最后候选命中：最大成功串行参考序号为 V2a 的 352、V2b/c 的 363；失败用例均遍历全部候选。
V2b/c 独立生成 ABBAS_SCHEDULE 期望；5 帧策略结果不同，预期搜索失败由 138 变为 134，见 [policy_comparison.json](../reports/v2/policy_comparison.json)。
预期 decode_fail 仍是通过结果之一，不等于硬件测试失败，也不等于传输 BER/FER 为零。

| 版本 | 排序器拍数 | 最坏核心拍数 | 整机平均 / 最大拍数 | 累计拍数 | 预期 decode_fail |
|---|---:|---:|---:|---:|---:|
| V2a | 465 | 100 | 484.561873 / 569 | 144884 | 138 |
| V2b | 465 | 81 | 470.672241 / 550 | 140731 | 134 |
| V2c | 5 | 81 | 56.826087 / 90 | 16991 | 134 |

CSV 中 `physical_checks` 是各有效核心检查事件的所有有效 lane 数，包含整个命中批次；顶层快速路径的零模式计一次。
不把前端/核心重复的初始 syndrome 表达式或空闲组合翻转另算候选；`reference_queries` 是 Golden 首次命中的串行查询序号。
两者可以不同，且均不等于时钟周期。耗尽时检查数量严格为 352 或 363。

原始 XSim 日志/周期数据在 `reports/v2/<stage>/simulation/`。
关键波形由真实 XSim CSV 绘制：[核心调度](../reports/v2/waveforms/core_schedule.png)、[Bitonic 五拍](../reports/v2/waveforms/bitonic_pipeline.png)。
原始 core_trace.csv、sorter_trace.csv 随仿真报告保存；完整 WDB 保留在对应 build/v2 仿真目录。

## 5. 使用方法与独立实验

从仓库根目录运行。先复跑公共窗口/阵列及 V2a 控制器：

```powershell
python -m model.v2_abbas
python scripts/v2/run_sim.py --stage v2a --tb tb_abbas_array --filelist scripts/v2/array.f --vectors tb/v2/vectors/array --name review_array
python scripts/v2/run_sim.py --stage v2a --tb tb_abbas_scheduler --filelist scripts/v2/scheduler.f --vectors tb/v2/vectors/array --name review_scheduler
```

以下集成示例选择 V2c。核心/整机/板级命令可替换 stage/filelist 复跑 V2a/b；Bitonic 专用 TB 仅适用于 V2c。
所有实验名必须新建，避免覆盖现有结果。

```powershell
python -m unittest discover -s model -p "test_*.py" -v
python -m model.generate_v2_vectors --stage v2c
python scripts/v2/run_sim.py --stage v2c --tb tb_bitonic_sorter --filelist scripts/v2/v2c.f --vectors tb/v2/vectors/v2c --name review_sorter
python scripts/v2/run_sim.py --stage v2c --tb tb_abbas_core --filelist scripts/v2/v2c.f --vectors tb/v2/vectors/v2c --name review_core
python scripts/v2/run_sim.py --stage v2c --tb tb_orbgrand_v2 --filelist scripts/v2/v2c.f --vectors tb/v2/vectors/v2c --name review_top
python scripts/v2/run_sim.py --stage v2c --tb tb_board_v2 --filelist scripts/v2/v2c.f --vectors tb/v2/vectors/v2c --name review_board_sim
python scripts/v2/run_flow.py --stage v2c --mode ooc --period 10 --name review_clk10
python scripts/v2/run_flow.py --stage v2c --mode ooc --period 20 --name review_clk20
python scripts/v2/run_flow.py --stage v2c --mode board --name review_board
python scripts/v2/make_capture_config.py --build-report reports/v2/v2c/board/review_board --cycles reports/v2/v2c/simulation/review_board_sim/board_cycles.csv
```

生成器只读取 V1 输入及独立 Python 模型，输出到 `tb/v2/vectors/<stage>/`；不会重生成或覆盖 V1 向量。
原 V1 仿真、实现及下载脚本保持不变。V2 Tcl 复用原公共报告过程和器件/时钟条件，输出为 `reports/v2/` 与 `build/v2/`。
OOC 重新综合后执行 opt/place/route，保存 synthesized/optimized/placed/routed DCP；分别保存综合资源/Setup/Hold 和完整 routed 报告。
时序失败也保留报告，不通过架构优化把失败隐藏。吞吐率仅对已满足 Setup/Hold 的相应实现列为有效值。

## 6. 板级复用与人工验证边界

原 `board/ax7020_top.sv`、`orbgrand_bist.sv`、`vector_rom.sv`、`board_config_pkg.sv` 均直接复用。
板级 XDC 先复制到新 build 目录，再保存独立 debug XDC，避免工具重写冻结约束。
输入仍是实际板载 50 MHz，ILA 探针格式与 V1 相同；ROM 改为对应 V2 策略的数据文件。

独立 `tb_board_v2` 从 ROM Golden 记录统计期望失败数，并用独立边沿时间戳核对周期，不使用 V1 的固定 138。
每份板级 ready_to_program.json 记录本版本策略、预期失败数及 bit/LTX/DCP 哈希；
capture_expectations.json 另外从对应版本实际仿真 CSV 生成最大/累计周期等预期字段，明确标为**期望配置，非硬件采样**。

本轮只生成下载文件和检查配置，**没有 Program Device，没有 V2 实板 ILA 采集，也没有改变驱动、跳帽或设备设置**。
原 V1 的实际硬件成功记录仍仅证明 V1；它不能作为 V2 的硬件通过证据。
人工审查后，可按 [板级 GUI 步骤](../board/README.md) 选择对应 V2 构建的 bit/LTX，另存下载日志及真实 CSV/VCD，再执行：

```powershell
python scripts/v2/check_capture.py <真实CSV路径> --config reports/v2/v2c/board/ax7020_50mhz_01/capture_expectations.json
```

应按目标 stage 选择配置，不使用 V1 固定验收值的采集检查器宣布 V2 成功。
采集解析器的 3 项人工夹具测试只验证软件解析，未生成任何伪装成真实硬件证据的文件。

## 7. 保留的限制与归档

尚未开展 V2 真实上板、FER/BER 大样本统计、SAIF 功耗分析或板卡功耗测量；未扫描 V2 的全局最优频率。
原论文的 454 MHz、42.5 Gb/s、9.3 us 属于不同码长/工艺/信道条件，不能作为本 FPGA 的性能保证。
后续自主流水、重定时、折叠或并行度调整、近似/分段排序、帧间重叠和 PS+PL 均留待新的明确授权。

早期 Python PowerShell 重定向、调度期望的小 LW 基准批次遗漏、Bitonic padding 的无效分支索引及数组层次 lint 诊断均有原始日志保留，
最终用标准子进程日志、完整调度参考、编译期 padding 分支和独立层连线修正；未关闭相应 lint 检查。
最终有效实验、历史诊断分类和检查结果见 reports/v2 下的实验索引与 validation.json。

## 8. 实际综合、布局布线与性能结果

Vivado 2025.1 Build 6140274，xc7z020clg400-2，与 V1 相同默认 opt/place/route、最多两线程。
所有数据来自实际运行报告，汇总源为 [summary.json](../reports/v2/summary.json) 和 [summary.csv](../reports/v2/summary.csv)。

### 综合（尚未布局布线）

| 版本 | 约束 ns | LUT / FF | BRAM / DSP | WNS / TNS ns | WHS / THS ns |
|---|---:|---:|---:|---:|---:|
| V2a | 10 | 5040 / 1421 | 0 / 0 | -0.733 / -10.663 | 0.251 / 0.000 |
| V2a | 20 | 5039 / 1421 | 0 / 0 | 9.272 / 0.000 | 0.251 / 0.000 |
| V2b | 10 | 4933 / 1106 | 0 / 0 | 0.213 / 0.000 | 0.251 / 0.000 |
| V2b | 20 | 4933 / 1106 | 0 / 0 | 10.213 / 0.000 | 0.251 / 0.000 |
| V2c | 10 | 9290 / 2765 | 0 / 0 | -2.289 / -1006.246 | 0.263 / 0.000 |
| V2c | 20 | 8762 / 2765 | 0 / 0 | 7.711 / 0.000 | 0.263 / 0.000 |

综合时序仅为估计。V2a 10 ns 综合 WNS 为负，完成布局布线后变为正；两个阶段分别归档。

### Routed 资源、Setup/Hold 与功耗估计

| 版本 | 条件 | LUT / FF | BRAM36 等效 / DSP | WNS / TNS ns | WHS / THS ns | 总片上估计 W |
|---|---|---:|---:|---:|---:|---:|
| V2a | OOC 100 MHz | 5051 / 1421 | 0 / 0 | 0.087 / 0.000 | 0.131 / 0.000 | 0.187 |
| V2a | OOC 50 MHz | 4991 / 1421 | 0 / 0 | 7.686 / 0.000 | 0.066 / 0.000 | 0.142 |
| V2a | 板级 50 MHz | 6770 / 4837 | 10.5 / 0 | 7.025 / 0.000 | 0.038 / 0.000 | 0.127 |
| V2b | OOC 100 MHz | 4924 / 1106 | 0 / 0 | 0.357 / 0.000 | 0.152 / 0.000 | 0.141 |
| V2b | OOC 50 MHz | 4890 / 1106 | 0 / 0 | 6.843 / 0.000 | 0.140 / 0.000 | 0.122 |
| V2b | 板级 50 MHz | 6666 / 4522 | 10.5 / 0 | 7.484 / 0.000 | 0.053 / 0.000 | 0.127 |
| V2c | OOC 100 MHz | 10016 / 2765 | 0 / 0 | -3.397 / -1908.148 | 0.108 / 0.000 | 0.204 |
| V2c | OOC 50 MHz | 8746 / 2765 | 0 / 0 | 3.071 / 0.000 | 0.074 / 0.000 | 0.150 |
| V2c | 板级 50 MHz | 10521 / 6181 | 10.5 / 0 | 3.013 / 0.000 | 0.050 / 0.000 | 0.119 |

所有实验 routing errors=0。完整板级系统的 BRAM 为 10 RAMB36+1 RAMB18（含 ROM/ILA），不能与裸核心直接作面积收益比较。
**V2c 的 100 MHz Setup 失败（WNS=-3.397 ns，TNS=-1908.148 ns）**，保留原报告，未增加流水级或自主优化进行修补。
三个 50 MHz 板级实现均通过 Setup/Hold 和 bitstream DRC 门限，DRC 无 Error，保留与 V1 同类的 5 条 Debug Hub/PS7 Warning。
OOC 沿用虚拟全局时钟来源和未设置边界 I/O 延时的口径；只证明孤立内部路径，不代替板级时序。

功耗均为 vectorless 默认活动、无 SAIF、25°C/250 LFM/无散热片/typical process、Medium 置信度的工具估计。
包含器件静态功耗，动态/静态明细见 JSON 和原 power.rpt；显示值有独立舍入。边界和活动传播不同，不能根据板级较低的估计值宣称更省电。

### 关键 Setup/Hold 路径

| 版本/条件 | 最差 Setup 起点 → 终点 | 最差 Hold 起点 → 终点 |
|---|---|---|
| V2a OOC 100 MHz | `u_core/windows/s_comp_reg[0]/C` → `u_core/error_mask_reg[7]/D` | `u_core/single_shift_reg[154]/C` → `u_core/single_shift_reg[144]/D` |
| V2a OOC 50 MHz | `u_core/windows/g_pair[0].sr1_reg[8]/C` → `u_core/error_mask_reg[3]/D` | `u_core/single_shift_reg[167]/C` → `u_core/single_shift_reg[157]/D` |
| V2a 板级 50 MHz | `u_decoder/u_core/windows/g_pair[6].sr1_reg[60]/C` → `u_decoder/u_core/error_mask_reg[1]/D` | `u_bist/max_cycles_reg[3]/C` → `u_ila/inst/PROBE_PIPE.shift_probes_reg[0][101]/D` |
| V2b OOC 100 MHz | `u_core/windows/g_pair[8].sr1_reg[83]/C` → `u_core/error_mask_reg[23]/D` | `FSM_onehot_state_reg[4]/C` → `codeword_out_reg[27]/D` |
| V2b OOC 50 MHz | `u_core/scheduler/fold_reg[1]/C` → `u_core/error_mask_reg[17]/D` | `llr_buffer_reg[59]/C` → `u_sorter/magnitude_reg[11][4]/D` |
| V2b 板级 50 MHz | `u_decoder/u_core/scheduler/fold_reg[1]/C` → `u_decoder/u_core/error_mask_reg[7]/D` | `u_ila/inst/PROBE_PIPE.shift_probes_reg[0][231]/C` → `u_ila/inst/ila_core_inst/shifted_data_in_reg[7][231]_srl8/D` |
| V2c OOC 100 MHz | `u_sorter/g_stage[4].g_register[31].stage_data_reg[4][31][15]/C` → `u_sorter/g_stage[5].g_register[5].stage_data_reg[5][5][9]/D` | `u_sorter/g_stage[1].g_register[28].stage_data_reg[1][28][16]/C` → `u_sorter/g_stage[2].g_register[31].stage_data_reg[2][31][16]/D` |
| V2c OOC 50 MHz | `u_sorter/g_stage[4].g_register[7].stage_data_reg[4][7][15]/C` → `u_sorter/g_stage[5].g_register[14].stage_data_reg[5][14][0]/D` | `u_sorter/g_input[30].g_valid.stage_data_reg[0][30][18]/C` → `u_sorter/g_stage[1].g_register[31].stage_data_reg[1][31][18]/D` |
| V2c 板级 50 MHz | `u_decoder/u_sorter/g_stage[4].g_register[9].stage_data_reg[4][9][15]/C` → `u_decoder/u_sorter/g_stage[5].g_register[14].stage_data_reg[5][14][1]/D` | `u_ila/inst/PROBE_PIPE.shift_probes_reg[0][207]/C` → `u_ila/inst/ila_core_inst/shifted_data_in_reg[7][207]_srl8/D` |

V2a/b 的关键路径位于窗口/控制到掩码寄存器；V2c 转移到 Bitonic 第 4→5 个寄存器级之间的组合比较网络。
各实验保存 critical_setup/hold、timing_summary、route_status、DRC、methodology、check_timing、power、资源层次报告和 DCP。

### 延迟和信息吞吐率

按 K=21 信息位、该 299 帧功能集平均周期 C 计算：核心最小帧间隔 C+1，BIST 为 C+3。
下面是周期与已满足时序频率的换算，不是实板流量测量。失败频率仅在 JSON 保留 nominal 字段，有效延迟和吞吐率为 null。

| 版本 | 条件 | 平均 / 最大译码延迟 us | 信息吞吐率 Mbit/s |
|---|---|---:|---:|
| V2a | OOC 100 MHz | 4.845619 / 5.690000 | 4.324887 |
| V2a | OOC 50 MHz | 9.691237 / 11.380000 | 2.162443 |
| V2a | 板级 50 MHz | 9.691237 / 11.380000 | 2.153573 |
| V2b | OOC 100 MHz | 4.706722 / 5.500000 | 4.452244 |
| V2b | OOC 50 MHz | 9.413445 / 11.000000 | 2.226122 |
| V2b | 板级 50 MHz | 9.413445 / 11.000000 | 2.216723 |
| V2c | OOC 100 MHz | 不列为可运行性能 | Setup 失败 |
| V2c | OOC 50 MHz | 1.136522 / 1.800000 | 18.157895 |
| V2c | 板级 50 MHz | 1.136522 / 1.800000 | 17.550872 |

仅测试 10 ns 与 20 ns，最高已测通过的 OOC 条件为 V2a/b 100 MHz、V2c 50 MHz，不能据此声称全局 Fmax。
原始 `same_placement_setup_estimate_mhz` 只表示同一布线拓扑的 Setup 换算，不是独立频率扫描或实板验证。

### 板级交付文件

- V2a：[实现报告](../reports/v2/v2a/board/ax7020_50mhz_01)、[BIT](../build/v2/v2a/board/ax7020_50mhz_01/ax7020_bist.bit)、[LTX](../build/v2/v2a/board/ax7020_50mhz_01/ax7020_bist.ltx)、[采集期望配置](../reports/v2/v2a/board/ax7020_50mhz_01/capture_expectations.json)。
- V2b：[实现报告](../reports/v2/v2b/board/ax7020_50mhz_01)、[BIT](../build/v2/v2b/board/ax7020_50mhz_01/ax7020_bist.bit)、[LTX](../build/v2/v2b/board/ax7020_50mhz_01/ax7020_bist.ltx)、[采集期望配置](../reports/v2/v2b/board/ax7020_50mhz_01/capture_expectations.json)。
- V2c：[实现报告](../reports/v2/v2c/board/ax7020_50mhz_01)、[BIT](../build/v2/v2c/board/ax7020_50mhz_01/ax7020_bist.bit)、[LTX](../build/v2/v2c/board/ax7020_50mhz_01/ax7020_bist.ltx)、[采集期望配置](../reports/v2/v2c/board/ax7020_50mhz_01/capture_expectations.json)。

三份 ready 文件均为 programmed=false、hardware_verified=false。本轮到 bitstream 准备结束，停止等待人工审查与后续真实上板授权。
