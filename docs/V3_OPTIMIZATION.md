# V3 自主优化实验

2026-12-14 · `dev/v3-optimization` · 基于 V2 提交 `2180d015321a4ca1553d378541e195b7a2ae8d44`

## 1. 选型结论

**选用全并行版（`parallel`）作为 AX7020 构建目标，保留逐拍发射版（`stream`）作对照。** 两个版本共享精确排序器、单错旁路和输出接口，只有多比特搜索核心不同。相对同策略 V2c，在 50 MHz OOC 下，全并行版 LUT 从 8,746 降至 3,938（−54.97%），FF 从 2,765 降至 1,357（−50.92%）。固定 299 帧的平均译码周期从 56.826 降至 16.789（−70.45%），最高周期从 90 降至 23。计入一拍帧间隔，信息吞吐率从 18.158 增至 59.024 Mbit/s（3.25 倍）。

- 原始对照见 [V1 冻结报告](V1_BASELINE.md) 和 [V2 复现报告](V2_REPRODUCTION.md)。本次未重跑或改写基准。
- [跨版本对照表](../reports/v3/comparison.csv) 与 [V3 明细](../reports/v3/summary.json) 分开记录综合和布线后数据。时序不通过的频率不计有效吞吐率。[交付核对记录](../reports/v3/validation.json) 保存来源、哈希与自检状态。
- 固定 BCH(31,21)、g(x)=0x769、Q=5、FRAC_BITS=3、LW≤20、HW≤4，保留原顶层信号、同步高复位、整帧传入、busy 忽略 start、done 单拍与结果保持。搜索耗尽保留硬判决作为诊断输出。无帧间重叠。
- 与 V2b/c 共用 `ABBAS_SCHEDULE` 的精确语义。V1、V2a 使用 `STRICT_LW`，仅作硬件与工作量参照。不能把两种策略之间的差异归为纯硬件收益。

## 2. 瓶颈如何决定架构

### V2 的实测约束

V2a 沿用冒泡排序，每拍仅比较一对，共 31×30/2=465 拍。V2b 把 31 个单错提前并行，但仍要等排序。相同 299 帧中 V2b 的 57 帧单错命中均用 471 拍，V2c 用 11 拍。两者仅替换排序器，269 个非零帧合计减少 269×(465−5)=123,740 拍，与 [V2b](../reports/v2/v2b/simulation/top_01/frame_cycles.csv) 和 [V2c](../reports/v2/v2c/simulation/top_02/frame_cycles.csv) 的差值一致。V2a、V2b 在 100 MHz 的最差路径均经过窗口到错误掩码，裕量仅 0.087、0.357 ns。

V2c 将 32 路 Bitonic 的 15 层比较按 1/2/3/4/5 划分为 5 级。每个元素携带 invalid、幅度、索引和 H 列共 21 bit。100 MHz [层次报告](../reports/v2/v2c/ooc/clk10_01/utilization_hierarchical.rpt) 中排序层次占 8,455/10,016 LUT，[最差路径](../reports/v2/v2c/ooc/clk10_01/critical_setup.rpt) 跨第 4 到第 5 寄存级，19 级逻辑，13.329 ns 中有 8.045 ns 为布线，WNS=−3.397 ns。顶层一次只收一帧，排序流水线无法持续填满。

三版核心还存在相同的准备开销。多比特搜索共 18 个基础批次，加上 λ₄=1、2、3 时的 11、7、3 批，一共 39 批。V2b/c 的耗尽路径为 1 次零检查、1 次单错检查、39×2 拍 LOAD/CHECK 和 1 拍 FINISH，共 81 个核心周期。V3 选用这一查询次序，单独解决排序、批次发射和选择路径的代价。

### 课程依据

按 `docs/ppt/` 文件内幻灯片顺序，从封面第 1 页计数。下表区分课件原理与本工程的应用。

| 课件与页码 | 对应原理 | 本次应用 |
|---|---|---|
| [Chapter 1 Introduction](ppt/Chapter%201%20Introduction.pptx) 第 11–12 页 | 数据依赖、DFG 的优先约束 | 单错比较只依赖 sc 和固定 H，推迟排序到确实需要多错时 |
| [Chapter 6 Folding](ppt/Chapter%206%20Folding.pptx) 第 3–5、8 页 | 功能单元分时复用、折叠顺序和数据生命周期 | 让 30 个邻接比较交换单元复用 16 轮，键寄存器只保留当前轮结果 |
| [Pipeline and parallel processing](ppt/Pipeline%20and%20parallel%20processing.pptx) 第 5、7–10、12 页 | 前馈割集、流水延迟及细粒度划分 | 逐拍版对齐窗口与 m、a，截断 XOR/NOR 到优先编码路径。全并行版分开寄存命中、组内结果和最终掩码 |
| [Unfolding](ppt/Unfolding.pptx) 第 2–3 页 | 展开提高并行度，同时保留优先约束 | 将有界的独立多错校验空间展开，用固定次序的选择树恢复串行首次命中语义 |
| [Pipeline and parallel processing](ppt/Pipeline%20and%20parallel%20processing.pptx) 第 17、20、22–23 页 | 区分时钟与有效处理间隔、功耗与电压条件 | 分别报告频率、物理比较数和帧间隔，固定器件电压，不假设降压收益 |

此处使用有限集合的空间展开，未把带提前退出的控制环直接套成线性滤波器。新增寄存器会改变周期数，不能归为只移动原有延迟的纯重定时。

## 3. 数据通路与等价性

```mermaid
flowchart LR
  IN["start · 155 bit LLR"] --> BUF["整帧寄存"]
  BUF --> HD["硬判决和 sc"]
  HD -->|sc = 0| OUT["输出寄存器"]
  HD --> S["31 个固定 H 列并行比较"]
  S -->|单错| FIX["原位置翻转"]
  FIX --> OUT
  S -->|无单错| SORT["精确奇偶排序 16 拍"]
  BUF -->|幅度| SORT
  SORT -->|索引| H["生成排序 H 并寄存"]
  H --> CORE["多错搜索，filelist 二选一"]
  HD -->|sc| CORE
  SORT -->|索引| BACK["还原排列，纠错或保留硬判决"]
  CORE -->|排名掩码和失败标志| BACK
  HD -->|硬判决| BACK
  BACK --> OUT
```

### 公共前端

[顶层](../rtl/v3/orbgrand_top.sv) 中，令硬判决为 y，sc=Hyᵀ。单错翻转 i 后校验为 sc ⊕ Hᵢ。固定 BCH 的 31 列全非零且互异，任一 sc 至多等于其中一列。提前在原始位序比较即可直接异或该 one-hot 向量，任意可靠性排列都给出同一翻转。零模式优先，所有 31 个单错仍先于多错。若换成含重复列的 H，这个论证不成立。

[奇偶移位排序器](../rtl/v3/odd_even_sorter.sv) 每拍先比较 (0,1)、(2,3)…(28,29)，再比较 (1,2)、(3,4)…(29,30)。31 路奇偶交换网络需要 31 个相位，作为 16 轮两相位折叠，最后一个额外相位不会改变已排序序列。每轮 15+15 个物理比较器，比较键为 10 bit 无符号 `{abs(LLR), original_index}`。原始索引唯一，平局确定，保留 −16 的幅度 16。完整排序 31 项，无填充、截断或近似。

Hᵢ 仅由索引决定。用编译期固定的 `h_column(i)` 形成常量，按最终索引取列，在排序完成后由顶层锁存。排序寄存器内不传递 10 bit 的 H。相对 32 路 Bitonic 的 240 个比较交换位置，折叠降低了比较器实例数，但排序从 5 拍变为 16 拍，不能用比较器个数直接推算 LUT。

### 逐拍发射版

[stream/multi_search.sv](../rtl/v3/stream/multi_search.sv) 只读复用 V2 的 `syndrome_windows`、`xor_bus_array`、`abbas_priority_encoder`。每拍装入一个 (m,a) 窗口，下一拍校验该窗口，同时预装下一批。判决结束时同时寄存命中向量和对应的 m、a，再做二维优先编码。`finish` 阻止较晚窗口进入有效校验，最后一批无命中也只产生一次 done。同步复位清空所有有效位。

设批号 B 从 1 开始。第 1 拍装入，第 2 至 B+1 拍依次检查，第 B+2 拍返回结果。最坏 41 拍。物理窗口已预取但被取消的批次不计入有效检查。39 批与 V2c 顺序相同，全部 299 帧的有效检查数逐帧一致。多错阶段 6,934 个有效批次共检查 56,462 个候选，以每批最多 33 条实际连接计算，利用率为 24.68%。72 是接口槽位数，包含静态禁用项。

### 全并行版

[parallel/multi_search.sv](../rtl/v3/parallel/multi_search.sv) 固定展开所有 331 条多错连接。记 m=LW，a 为四错时最小排名，b 为第三物理槽，j 为第二物理槽。按 (m,a,b,j) 递增生成以下降序排名。

| 条件 | 排名 | 数量 |
|---|---|---:|
| a=b=0 | (m−j, j) | 90 |
| a=0，b>0 | (m−j−b, j, b) | 147 |
| a>0，b>0 | (m−3a−j−b, j+a, b+a, a) | 94 |

约束 j>b 且 m>4a+2j+b 保证严格降序。反向由最小排名和其余排名唯一恢复 a、b、j。每个 m 先二错、再三错、再按最小排名升序处理四错，与 Golden 的后缀顺序相同。由于至少还有一个排名 ≥1，多错最大排名为 19。硬连线只引用这些 H 列，31 位输出掩码的高 12 位补零。这里仍完成了完整排序并比较全部单错。

`connections()` 只在 elaboration 求值，固定每条 XOR 的源和每个胜者的掩码，无候选地址或可编程调度存储器。对第 k 项，命中位为 `hit[k] = (sc XOR ⨁ H_sorted[r−1] == 0)`，其中 r 遍历该项的排名。每组 16 条，20 个整组加最后 11 条。组内和组间分别用 `x & (−x)` 取最低置位，零输入产生零。组顺序和组内顺序都是连续的，得到的全局最小 k 恰好对应串行第一命中。空结果拉高 decode_fail。

```mermaid
flowchart LR
  H["固定排名 H 和 sc"] --> A["331 路 XOR 与零检测"]
  A --> R["命中寄存器"]
  R --> G["21 组局部优先选择"]
  G --> W["组命中与 19 bit 掩码寄存器"]
  W --> P["全局优先与掩码合并"]
  P --> M["结果寄存器"]
```

多错核心只接受顶层一次启动脉冲，父模块在完成前保持输入。顶层接受为边沿 0。零模式边沿 1 完成，单错边沿 2 完成。其余帧在边沿 2 启动排序、18 完成排序、19 锁存 H、20 启动核心。全并行版在 20 锁存命中，21 锁存各组结果，22 得到核心 done，23 输出。逐拍发射版整帧耗时 23+B。两种内部局部握手均由顶层串行调度，不另外保留一套多余的零/单错检查。

## 4. 功能验证与逐帧统计

[Python 21 项测试](../reports/v3/python_tests.txt) 全部通过。原 [Golden](../model/orbgrand.py) 的组合枚举和多项式运算保持独立。[V3 向量生成](../model/v3_vectors.py) 读取冻结输入，以 Golden 重新计算输出、命中排名、查询序号及板级 ROM，检查与 V2c 的三份对应文件逐行一致。额外测试种子为 0x33AB。重复生成的所有向量 SHA-256 一致，见 [清单](../tb/v3/vectors/manifest.json)。

| 实验 | 覆盖与结果 | 证据 |
|---|---|---|
| Verilator 5.047 | 两版 0 Error，逐拍 9 条、并行 6 条空接或未使用警告 | [逐拍](../reports/v3/stream/lint.txt) · [并行](../reports/v3/parallel/lint.txt) |
| 共享排序器 | 1,355 组全索引和 H 列精确比较，含 299 帧、32 组逆序二值块与 1,024 组随机幅度。16 个轮次复位恢复通过 | [XSim](../reports/v3/stream/simulation/sort_01/simulate.txt) |
| 多错核心 | 每版 1,486 组通过。原 1,155 组 sc/H 改按多错后缀求期望，另为 331 个排名掩码各构造一次首次命中。共 799 次耗尽、644 次唯一命中、43 次多命中 | [逐拍](../reports/v3/stream/simulation/multi_01) · [并行](../reports/v3/parallel/simulation/multi_01) |
| 整机 RTL | 各 299 帧通过，忙时 start、输入扰动、最短间隔连续帧、结果保持、逐拍中止耗尽帧再恢复、成功码字独立多项式余数检查均通过 | [逐拍](../reports/v3/stream/simulation/top_01) · [并行](../reports/v3/parallel/simulation/top_01) |
| 100 MHz OOC 布线后功能网表 | 从各自 routed.dcp 导出 funcsim，使用 UNISIM 库，仅经顶层端口测试。每版 299 帧输出符合 Golden，周期逐帧与 RTL 一致。未回标 SDF | [逐拍](../reports/v3/stream/simulation/netlist_01/comparison.json) · [并行](../reports/v3/parallel/simulation/netlist_01/comparison.json) |
| AX7020 BIST 行为仿真 | 各 299/299 通过，134 个预期 decode_fail，0 测试失败、0 超时。检查上电启动、KEY1 中断重跑、计数和 LED | [逐拍](../reports/v3/stream/simulation/bist_01/simulate.txt) · [并行](../reports/v3/parallel/simulation/bist_01/simulate.txt) |

多错 TB 按串行次序检查逐拍版每个有效 lane 的 hit，禁用 lane 不得命中；全并行版一次比较全部 331 个 hit。Python 另核对 39 批展开顺序，并覆盖 54,946 组有序位置对（含同位置）下的两级选择。RTL 仿真没有穷举全部 155 位输入。这里验证的是同一算法的输出一致性，不把 decode_fail 比例当作 FER，未改变排序、量化或搜索规则。

### 从接受 start 到 done 的整帧周期

| 版本 | 策略 | 平均 | 最大 | 总计 | 预期失败 |
|---|---|---:|---:|---:|---:|
| V1 | STRICT_LW | 730.609 | 990 | 218452 | 138 |
| V2a | STRICT_LW | 484.562 | 569 | 144884 | 138 |
| V2b | ABBAS_SCHEDULE | 470.672 | 550 | 140731 | 134 |
| V2c | ABBAS_SCHEDULE | 56.826 | 90 | 16991 | 134 |
| V3 逐拍 | ABBAS_SCHEDULE | 39.980 | 62 | 11954 | 134 |
| V3 全并行 | ABBAS_SCHEDULE | 16.789 | 23 | 5020 | 134 |

| 帧类型 | 帧数 | V2c 总拍数 | V3 逐拍总拍数 | V3 全并行总拍数 |
|---|---:|---:|---:|---:|
| 零模式 | 30 | 30 | 30 | 30 |
| 单错命中 | 57 | 627 | 114 | 114 |
| 多错命中 | 78 | 4274 | 3502 | 1794 |
| 搜索耗尽 | 134 | 12060 | 8308 | 3082 |

V3 逐拍和全并行的 P50/P95 分别为 55/62、23/23。全并行版比 V2c 快 263 帧、相同 31 帧、慢 5 帧。原因是 V2c 对第 B 批命中的多错帧只需 11+2B 拍，B≤5 时少于 23 拍。逐拍版快 251 帧、相同 33 帧、慢 15 帧。全并行版的总节省中，8,978 拍来自 134 帧耗尽。样本包含定向极端情形，不能外推到任何信噪比的实际吞吐率。

三者串行参考查询序号之和均为 63,044。V2c 与逐拍版有效物理检查总数均为 65,100，全并行版为 78,810，即 30×1+57×32+212×363。物理数计入同批低优先级项，不表示逻辑翻转次数。详见 [逐拍帧统计](../reports/v3/stream/simulation/top_01/frame_cycles.csv) 和 [全并行帧统计](../reports/v3/parallel/simulation/top_01/frame_cycles.csv)。

## 5. Vivado 实现与横向比较

Windows，Vivado 2025.1 Build 6140274，`xc7z020clg400-2`，各点从 RTL 重新综合，单独执行默认 opt/place/route，主 Tcl 设 `general.maxThreads=2`。OOC 在综合前加入周期及 `HD.CLK_SRC=BUFGCTRL_X0Y0`，V1 100 MHz 只取 `ooc_10ns_constrained`。边界端口未指定真实 I/O 延时和分区引脚，保留 Route 35-198 等警告。OOC 只用于比较内部寄存器路径。板级另建工程。

`C` 为整帧平均周期，`f` 取已收敛目标频率（MHz）。平均译码延迟为 `C/f` µs，信息吞吐率按 OOC `21f/(C+1)`、板级 BIST `21f/(C+3)` Mbit/s 换算。计入所有测试帧的输入信息位，仅表示处理速率，不保证这些信息位成功恢复。功耗来自 report_power 的 vectorless 估计，typical、环境 25 °C、250 LFM、无散热片、Medium 置信度，含器件静态功耗，无 SAIF、无板上功耗测量。

### 5.1 OOC 综合估计

| 版本 | 周期 ns | LUT / FF | WNS / TNS ns | WHS / THS ns |
|---|---:|---:|---:|---:|
| 逐拍 | 20 | 4627 / 1137 | 11.561 / 0 | 0.263 / 0 |
| 逐拍 | 10 | 4627 / 1137 | 1.561 / 0 | 0.263 / 0 |
| 全并行 | 20 | 3958 / 1357 | 14.353 / 0 | 0.263 / 0 |
| 全并行 | 10 | 3958 / 1357 | 4.353 / 0 | 0.263 / 0 |
| 全并行 | 8 | 3958 / 1357 | 2.353 / 0 | 0.263 / 0 |
| 全并行 | 6.5 | 3958 / 1357 | 0.853 / 0 | 0.263 / 0 |

综合和 OOC 实现的 V3 BRAM、DSP 均为 0。全并行核只使用排名 1…19 的 H，保留统一 31 列输入，综合提示高位无负载。另有排序器内部寄存器裁剪提示，保留原始日志并用两份 10 ns 布线后功能网表回归。综合时序仅为估计。

### 5.2 OOC 布线后结果

| 版本 | MHz | LUT / FF | WNS / WHS ns | 平均 / 最大 µs | Mbit/s | 估计 W |
|---|---:|---:|---:|---:|---:|---:|
| V1 | 50 | 2597 / 914 | 8.443 / 0.139 | 14.612 / 19.800 | 1.435 | 0.126 |
| V2a | 50 | 4991 / 1421 | 7.686 / 0.066 | 9.691 / 11.380 | 2.162 | 0.142 |
| V2b | 50 | 4890 / 1106 | 6.843 / 0.140 | 9.413 / 11.000 | 2.226 | 0.122 |
| V2c | 50 | 8746 / 2765 | 3.071 / 0.074 | 1.137 / 1.800 | 18.158 | 0.150 |
| [逐拍](../reports/v3/stream/ooc/clk20) | 50 | 4605 / 1137 | 8.657 / 0.086 | 0.800 / 1.240 | 25.622 | 0.145 |
| [全并行](../reports/v3/parallel/ooc/clk20) | 50 | 3938 / 1357 | 11.144 / 0.096 | 0.336 / 0.460 | 59.024 | 0.119 |
| V1 | 100 | 2599 / 914 | 0.072 / 0.156 | 7.306 / 9.900 | 2.870 | 0.149 |
| V2a | 100 | 5051 / 1421 | 0.087 / 0.131 | 4.846 / 5.690 | 4.325 | 0.187 |
| V2b | 100 | 4924 / 1106 | 0.357 / 0.152 | 4.707 / 5.500 | 4.452 | 0.141 |
| V2c | 100 | 10016 / 2765 | −3.397 / 0.108 | Setup 失败 | — | 0.204 |
| [逐拍](../reports/v3/stream/ooc/clk10) | 100 | 4607 / 1137 | 0.588 / 0.117 | 0.400 / 0.620 | 51.245 | 0.190 |
| [全并行](../reports/v3/parallel/ooc/clk10) | 100 | 3938 / 1357 | 2.393 / 0.126 | 0.168 / 0.230 | 118.049 | 0.136 |
| [全并行](../reports/v3/parallel/ooc/clk8) | 125 | 3934 / 1357 | 0.986 / 0.098 | 0.134 / 0.184 | 147.561 | 0.145 |
| [全并行](../reports/v3/parallel/ooc/clk6p5) | 153.846 | 3956 / 1357 | 0.267 / 0.116 | 0.1091 / 0.1495 | 181.613 | 0.155 |

所有通过点 TNS/THS 均为 0，V2c 100 MHz 的 TNS=−1908.148 ns。V3 逐拍最高已测通过 100 MHz，全并行 153.846 MHz，未继续缩短周期。 最高已测通过点依赖具体约束和这一次布局布线，不能据此确定全局 Fmax 或宣称板上超频。

### 5.3 最差 Setup 路径与取舍

| 实验 | 起点 → 终点 | 含义 |
|---|---|---|
| 逐拍 50 MHz | a[0] → windows.sr1[114] | 折叠排名控制窗口装载 |
| 逐拍 100 MHz | hits[0] → error_mask[1] | 编码和动态排名还原，14 级逻辑 |
| 全并行 50 MHz | sc[7] → keys[18][9].CE | 单错旁路控制排序启动 |
| 全并行 100 MHz | sorted_h[78] → hits[136] | 两级 LUT，7.501 ns 数据路径中布线 6.806 ns（90.73%） |
| 全并行 125 MHz | keys[25][1] → keys[24][6] | 两相邻接比较反馈，6.877 ns 中布线 4.049 ns |
| 全并行 153.846 MHz | keys[4][3] → keys[6][7] | 两相邻接比较反馈，9 级逻辑，数据路径 6.081 ns |

全并行版的 100 MHz [关键路径](../reports/v3/parallel/ooc/clk10/critical_setup.rpt) 说明，直接展开消除了运行时窗口选择，却增加了 H 列和 sc 的扇出。更紧约束下关键路径会迁移到排序器。完整 Setup/Hold 端点和 Fmax 单次布线估计保存在 JSON，各实验目录含 timing_summary、critical_setup/hold、utilization、route_status、DRC、methodology、check_timing 和 power 原件。

在相同 50 MHz 目标下，逐拍版比全并行版少 220 FF，却多用 667 LUT。逐拍版的 [层次报告](../reports/v3/stream/ooc/clk20/utilization_hierarchical.rpt) 将 2,656 LUT 归入动态窗口，接近全并行版 [整个多错核心](../reports/v3/parallel/ooc/clk20/utilization_hierarchical.rpt) 的 2,516 LUT。常量连接、综合裁剪与跨层次合并使候选数不能直接换算面积。两版共享排序 RTL，层次归属仍受下游使用的列数影响。全并行版在此规模下胜出，搜索范围增大时并行连接数与扇出会增加，不能假设仍有相同收益。

功耗也有代价。逐拍版 100 MHz 估计为 0.190 W，高于同频 V2b 的 0.141 W。全并行版 50 MHz OOC 总估计较 V2c 低 0.031 W，但完整板级估计高 0.007 W。全并行版会检查更多候选，vectorless 无法反映这批帧的真实活动概率，因此只依据同条件资源、时序和周期选择方案，不宣称实际节能比例。


## 6. AX7020 板级准备

复用 [板级 BIST](../board/README.md)、原 ROM 接口、ILA 探针和 [XDC](../board/ax7020.xdc) 的构建副本。PL 直接使用 U18 的 50 MHz，N15 为低有效 KEY1，M14/M15/K16/J16 为低有效 LED，均为 LVCMOS33。已核对 [时钟](../reports/v3/parallel/board/ax7020_50mhz/clocks.rpt) 与 [I/O](../reports/v3/parallel/board/ax7020_50mhz/io.rpt)。工程没有 PS、AXI 或嵌入式软件。

| 完整系统 50 MHz | LUT / FF | WNS / WHS ns | 平均 / 最大 µs | BIST Mbit/s | 估计 W |
|---|---:|---:|---:|---:|---:|
| V1 | 4372 / 4330 | 8.568 / 0.042 | 14.612 / 19.800 | 1.431 | 0.124 |
| V2a | 6770 / 4837 | 7.025 / 0.038 | 9.691 / 11.380 | 2.154 | 0.127 |
| V2b | 6666 / 4522 | 7.484 / 0.053 | 9.413 / 11.000 | 2.217 | 0.127 |
| V2c | 10521 / 6181 | 3.013 / 0.050 | 1.137 / 1.800 | 17.551 | 0.119 |
| V3 全并行 | 5707 / 4773 | 11.751 / 0.048 | 0.336 / 0.460 | 53.059 | 0.126 |

均含 ROM/BIST/ILA，BRAM36 等效 10.5，DSP 为 0。V3 板级最差 Setup 为控制状态到第 199 号命中寄存器的 CE，最差 Hold 位于 Debug Hub。TNS/THS 均为零，[9,571 条可布线网络全部完成](../reports/v3/parallel/board/ax7020_50mhz/route_status.rpt)。[bitstream DRC](../reports/v3/parallel/board/ax7020_50mhz/bitstream_drc.rpt) 无 Error，保留 PDCN-1569 ×3、RTSTAT-10 ×1、ZPS7-1 ×1 五条 Warning。未放宽门限。只有全并行版执行板级物理构建。

- [板级原始报告](../reports/v3/parallel/board/ax7020_50mhz) · [构建状态及 SHA-256](../reports/v3/parallel/board/ax7020_50mhz/ready_to_program.json)
- 本地 [Vivado 工程](../build/v3/parallel/board/ax7020_50mhz/ax7020_bist.xpr) · [bitstream](../build/v3/parallel/board/ax7020_50mhz/ax7020_bist.bit) · [配套 LTX](../build/v3/parallel/board/ax7020_50mhz/ax7020_bist.ltx) · [布线后 DCP](../build/v3/parallel/board/ax7020_50mhz/routed.dcp)。`build/` 由 Git 忽略，使用下节命令可重建。
- [未来采集的预期值](../reports/v3/parallel/board/ax7020_50mhz/capture_expectations.json) 来自仿真和 Golden。末帧索引 298，299 帧通过、134 帧预期译码失败、0 测试失败、0 超时，末帧和最大均为 23 周期，累计 5,020 周期。

**V3 未执行 Program Device，未连接硬件或采集 ILA，尚无实板验证结果。** 上表吞吐率均为周期换算。V1 的真实采集记录不作为 V2 或 V3 证据。

## 7. 复现

在 V3 工作树根目录的 PowerShell 运行。依赖 Python 3.11、Vivado/XSim 2025.1、WSL Verilator。每个实验的 `build/v3` 与 `reports/v3` 子目录必须是新目录，避免覆盖归档。以下使用本次实验名，适用于空输出目录。已有结果时给物理实验使用新名称。仿真名称可将 `_01` 换成 `_02`，同时给网表脚本传 `--rtl top_02`，给汇总脚本传 `--suffix 02`。

```powershell
python -m unittest discover -s model -p "test_*.py" -v
python -m model.v3_vectors
python scripts/v3/run.py stream sort sort_01
foreach ($d in "stream","parallel") {
    wsl -e verilator --lint-only --sv -Wall -Wno-fatal --top-module orbgrand_top -f "scripts/v3/$d.f"
    python scripts/v3/run.py $d multi multi_01
    python scripts/v3/run.py $d top top_01
    python scripts/v3/run.py $d bist bist_01
    python scripts/v3/run.py $d ooc clk10 --period 10
    python scripts/v3/run.py $d ooc clk20 --period 20
    python scripts/v3/netlist.py $d clk10 netlist_01
}
python scripts/v3/run.py parallel ooc clk8 --period 8
python scripts/v3/run.py parallel ooc clk6p5 --period 6.5
python scripts/v3/run.py parallel board ax7020_50mhz
python scripts/v3/summarize.py
```

[逐拍 filelist](../scripts/v3/stream.f) 与 [全并行 filelist](../scripts/v3/parallel.f) 各选择一个 `multi_search`。独立 [运行入口](../scripts/v3/run.py)、[OOC Tcl](../scripts/v3/ooc.tcl) 和 [板级 Tcl](../scripts/v3/board_build.tcl) 复用原报告过程和自检平台，仿真在新目录写 CSV 和 WDB。板级流程在生成 bitstream 后结束。`provenance.json` 保存输入文件哈希；[汇总程序](../scripts/v3/summarize.py) 只读历史报告，按 V3 逐帧 CSV 重新计算延迟及吞吐率，核对 BIST、网表与 RTL 周期，输出汇总和预期值。

本阶段到板级文件准备为止。未实施 V4 的部分排序、近似排序或新查询策略，未合并 main。
