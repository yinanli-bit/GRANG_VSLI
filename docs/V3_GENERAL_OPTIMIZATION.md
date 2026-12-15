# V3-General · 运行时可配置的 ORBGRAND

2026-12-14 · `dev/v3-general` · 基于 `dev/v3-optimization` 的 `fe023f6` · Vivado 2025.1 · `xc7z020clg400-2`

**AX7020 选择 G19。** 同一份硬件可以连续加载 BCH、Hamming、CRC 和任意支持范围内的二元校验矩阵。在相同 32 帧 CRC(64,48)、LW40/HW4 下，G19 相比 G4 将平均周期从 1579.219 降到 753.938，下降 52.26%。100 MHz OOC 多用 1978 LUT、543 FF，工具估计总功耗增加 4 mW。原有固定 BCH 全并行版仍然更适合只跑 BCH(31,21) 的场景。

[运行时配置](../tb/general/vectors/profiles.json) · [分组性能](../reports/general/profiles.csv) · [综合与实现](../reports/general/implementation.csv) · [板级构建凭据](../reports/general/g19/board/ax7020_50mhz/ready.json) · [固定 V3 实验](V3_OPTIMIZATION.md)

## 1. 问题与适用范围

固定 V3 的提前零检查、并行单错比较、按查询次序提交和命中后再进行逆置换均可复用。推广到任意 H 时还需处理三个问题。

1. 固定 BCH 的 31 列两两不同且非零，直接翻转匹配向量是安全的。通用 H 可有重复列，可能有多个单错同时满足校验。必须只选原查询序列中最早的一个。零列也使零模式优先级不可省略。
2. 固定 V3-parallel 展开 331 个多错候选。n=64、LW40/HW4 时有 4565 个，候选数增至 13.79 倍，校验宽度也由 10 增至最高 16 位。直接扩展会使许多校验列驱动大量异或网络。这里的倍数只描述候选数，未合成 4565 路全展开网络。
3. 固定 V3-stream 每拍处理一个预定批次，延续这个思路可以共享校验单元。对于动态边界，逐候选四次独立寻址会引入大量读选择器。本设计改成一对方向相反的连续窗口，公用低排名列，再对窗口内相邻候选做空间展开。

| 项目 | 硬件上限与运行时语义 |
|---|---|
| 校验矩阵 | 64 列 × 16 行。每次加载 n=2…64，r=1…min(16,n−1)，每列取低 r 位。允许非系统码、零列、重复列和行相关 |
| 维数与输出 | k=n−rank_GF(2)(H)，仅用于软件计算信息吞吐率。硬件输出低 n 位完整码字，高位清零。失败时输出硬判决作诊断 |
| 搜索 | LW_MAX=1…40，HW_MAX=1…4。零模式后总是检查全部 n 个单错。多错受两个上限约束，HW>n 时自然屏蔽 |
| 输入 | 64×5 bit 并行，位置 i 使用 `llr_in[5*i +: 5]`，位 0 对应第 0 列。与 V1 相同的有符号 Q5、3 位小数，正数硬判 1，零判 0，−16 的幅度为 16 |
| 固定选项 | 只支持 Basic ORBGRAND 的 `ABBAS_SCHEDULE`，不切换到 STRICT_LW。物理校验通道数 P 是综合选项，已验证 G4、G19。每版的一次仿真和同一网表中均切换了全部 21 组配置 |

这里的通用性限于通过 $Hc^T=0$ 定义的二元线性码。任意校验矩阵可以描述退化码，硬件不检查秩、距离或信息位位置。CRC 实验使用多项式余数定义的线性码，无协议初值、反射和末异或。超出上述上限的码需要改变物理设计。

## 2. 文献与课程依据

论文均使用工程 `docs/references/` 中的 PDF，页码从文件第一页开始计数。课程使用 `docs/ppt/` 的幻灯片顺序。

| 依据 | 采用的原理与本项目实现选择 |
|---|---|
| Duffy 等，2022，*Ordered Reliability Bits Guessing Random Additive Noise Decoding*，§III-B/C，PDF 4–6 页，正文 4532–4533 页式 (7)–(9)、Algorithm 2 | Basic 的排名和、固定重量后转成受限整数分拆。对 h≤4 直接解最后两个排名，免去通用 Landslide 的多层更新状态 |
| Abbas 等，2022，*High-Throughput and Energy-Efficient VLSI Architecture for Ordered Reliability Bits GRAND*，§IV-A–D，PDF 6–9 页，Fig. 5–11 | 可装载 H、并行单错、错位列 XOR/NOR 与优先选择。用可变起点的两段窗口代替固定六条 Bus，保留项目确定的并列查询次序 |
| Riaz 等，2025，*A Sub-0.8-pJ/bit Universal Soft-Detection Decoder Using ORBGRAND*，§III-A–F，PDF 4–9 页，正文 2648–2653 页，Fig. 3、4、6，Algorithm 1 | H 装载、带有效标记的最小值选择、排序与搜索重叠及多分支并行。这里选 8×8 分两拍归约，单错与多错共享选择器。未移植其专用 CRC 数据通路，未套用 ASIC 能效数字 |
| [Chapter 1 Introduction](ppt/Chapter%201%20Introduction.pptx) 第 8、11–12 页 | 用数据依赖图分离硬判决、选择、窗口和逆置换，比较面积、速度和功耗 |
| [Pipeline and parallel processing](ppt/Pipeline%20and%20parallel%20processing.pptx) 第 7–10、13–17、20–23 页 | 在前馈割集上同时寄存数据与有效标志，比较并行度与吞吐率。功耗与活动率、负载、电压、频率有关，增加流水或通道不保证省电 |
| [Chapter 6 Folding](ppt/Chapter%206%20Folding.pptx) 第 3–5、8 页 | 跨排名复用最小值树，跨整数组复用 P 个校验单元。只保留仍可能被引用的排名前缀，允许边界空操作 |
| [Unfolding](ppt/Unfolding.pptx) 第 2–3 页 | 只展开行内无依赖的候选。保留跨行的先后关系及最小值删除反馈，未假设每拍能产生一个新排名 |

## 3. 架构和时序

```mermaid
flowchart LR
  CFG["配置头 + n 列"] --> H["原位 H 存储和有效位"]
  LLR["64 个 Q5"] --> HD["硬判决 y 与幅度"]
  H --> SC["syndrome 和零检查"]
  HD --> SC
  SC --> S["全部有效单错比较"]
  H --> S
  S --> MIN["8 组局部最小值 → 全局最小值"]
  HD --> MIN
  MIN -->|单错命中| OUT["码字、失败标志、done"]
  SC -->|零命中| OUT
  MIN -->|每两拍选一个位置| R["排名 H 和原位索引"]
  H --> R
  R -->|available| ROW["整数分拆 m,a,b,j0"]
  ROW --> W["双向窗口、公共 syndrome、有效掩码"]
  R --> W
  SC --> W
  W --> X["P 路并行 XOR 和判零"]
  X --> WIN["最早窗口和最小通道"]
  R --> FIX["逆置换并纠正"]
  WIN --> FIX
  FIX --> OUT
```

### 3.1 配置与帧协议

[general_pkg.sv](../rtl/general/general_pkg.sv) 定义物理容量与列、原位下标类型。[general_decoder.sv](../rtl/general/general_decoder.sv) 包含配置接口、H、帧状态机、硬判决和纠正逻辑。所有握手在上升沿采样。

| 阶段 | 接口和行为 |
|---|---|
| 配置头 | 空闲时 `cfg_valid && cfg_ready` 接收 `cfg_n[6:0]、cfg_r[4:0]、cfg_lw[5:0]、cfg_hw[2:0]`。优先于 start。非法头使 cfg_error 脉冲一拍，保留旧配置 |
| 装载 | 合法头立即使旧配置失效。`h_valid && h_ready` 时顺序接收一列 `h_column[15:0]`，允许空拍。写完 n 列才接受帧。较短配置用 active 屏蔽旧列，写入时清掉 r 以上行 |
| 译码 | `start && ready` 锁存输入。busy 覆盖加载和译码，期间不接受下一帧或新配置。done 脉冲一拍，`codeword_out[63:0]` 与 decode_fail 保持至下一帧开始或复位 |
| 重用 | 同一 H 可连续送帧，改任一配置字段均重发头和 n 列。无空拍时从配置头到首次 start 间隔 n+1 拍。同步高有效 rst 可中断装载或搜索，复位后必须重新配置 |

原位 H 的逻辑容量为 $64\times16=1024$ bit，排名缓存最多 $39\times(16+6)=858$ bit。需要并行读出全部有效 H 列完成 $s=Hy^T$ 和单错匹配。OOC 综合映射经过优化，逻辑位数不能直接当作额外 FF 数量。

### 3.2 重复列、按需精确排序与重叠

对任意错误位置集合 E，$H(y\oplus e)^T=s\oplus\bigoplus_{i\in E}H_i$。先判断 $s=0$，再形成 $M_i=active_i\land(H_i=s)$。如果有匹配列，只在 M 中取 $(|LLR_i|,i)$ 的最小项。该项正是全排序中最先出现的匹配位置，所以重复列不会导致同时翻转多位。例如列 0、4、7 均为 1，若幅度依次为 9、2、1，则取 7。后两者同为 1 时取 4。

[rank_selector.sv](../rtl/general/rank_selector.sv) 比较 12 位无符号键 `{invalid, magnitude[4:0], original_index[5:0]}`。LOCAL 并行执行 8 次八选一，GLOBAL 对 8 个局部最小值再取最小，输出下标并删除该项。单错最多取一次。无单错时，以 active 初始化候选集合，依次把获选原始位置和 H 列写入排名表。每次从仍有效的集合中取精确最小值，归纳可知产生的前缀与稳定全排序一致。

对多错，排名从 1 开始，LW 为 m 时最大排名不超过 m−1。整帧仅需 $\min(n,LW_{\max}-1)$ 项，最多 39。`available` 达到 $\min(n,m-1)$ 就可发射该 m 的窗口，无须等完整前缀。命中后取消后续选择，允许已经在途的项写入当前帧缓存。下一帧 available 清零。单错覆盖全部 n 位，不受 39 项前缀限制。

### 3.3 有界整数分拆与物理窗口

设严格递增排名为 $v_1<\dots<v_h$，令 $u_i=v_i-i$。则

$$
0\le u_1\le\dots\le u_h\le n-h,\qquad
\sum u_i=m-\frac{h(h+1)}{2}.
$$

对 h=2、3、4，固定最小的 h−2 项即可解余下两项。以下按降序记 $\lambda_1,\ldots,\lambda_h$，令 $a=\lambda_4$、$b=\lambda_3$，缺项为 0。二错 a=b=0，三错 a=0、b>0，四错 0<a<b。设 $t=m-a-b$，$j=\lambda_2$，则 $\lambda_1=t-j$，合法区间为

$$
\max(b+1,t-n)\le j\le\left\lfloor(t-1)/2\right\rfloor.
$$

给定 m、h 后依次递增 a、b、j，保持 Golden 的次序。任一合法分拆唯一确定这三个量，反向代入也必有不同且有效的排名。窗口之间按 j 的不相交区间分块，故无重叠。[partition_rows.sv](../rtl/general/partition_rows.sv) 由下界直接判断转移。

- 第一块 $j_0=1+P\lfloor b/P\rfloor$。若 $t>2(j_0+P)$，下一块仍有可能有效，令 $j_0$ 加 P。
- 新 b 至少需要 $(b+1)+(b+2)+(b+3)+a$，即 $m\ge a+3b+6$，且允许三错。
- 新 a 至少需要 $(a+1)+(a+2)+(a+3)+(a+4)$，即 $m\ge4a+10$，且允许四错。转移时 b 取旧 a+2。否则进入 m+1。m 从 3 开始，到 LW_MAX 为止。

[row_search.sv](../rtl/general/row_search.sv) 的 $S_j$ 是排名 j 对应的校验列，$S_0=0$。共用 $s'=s\oplus S_a\oplus S_b$，令 $q=t-j_0$。通道 $d=0,\dots,P-1$ 仅比较

$$
s'=S_{j_0+d}\oplus S_{q-d},\qquad
j_0+d>b,\quad q>j_0+2d,\quad q\le n+d .
$$

窗口寄存器前分别选择升序、降序连续切片，寄存器后是固定抽头。第一拍发射并锁存数据、掩码、排名和末批标志，下一拍判零，可同时接收下一窗口。最早命中或末批到达时阻止更年轻窗口进入检查级，寄存命中向量，再按最小 d 编码，仅获胜的排名做逆置换。末批无命中则报告耗尽。窗口读地址仍需动态选择，避免的是每个候选独立寻址四个排名。

### 3.4 周期口径

- C 是 start 接受沿到 done 置位沿的间隔。零命中 1 拍，非零且无单错又禁用多错时 2 拍，单错命中 5 拍。805 帧中三类分别为 71、28、266 帧，余下 440 帧进入多错。
- 多错从两拍前置检查进入发射，等待足够前缀，最后经历末窗口检查、优先编码、结果交接、纠正。可写作 $C=6+B+W$，B 为实际进入检查的窗口数，W 为发射首窗口前或两个已检查窗口之间的等待拍数。CSV 中 `stalls` 直接采样 `running && !issue`，可能包含命中当拍被取消的下一窗口等待，此时比 W 多 1。不能用参考查询数代替周期。
- `queries` 是串行参考中首个成功序号或耗尽总数，含零。`physical` 包含零、实际进入的全部单错比较、完整获胜窗口内的有效通道。空窗口占用周期，禁用通道和被冲刷的预取不计作有效检查。二者都不能表示实际开关次数。
- 已配置且连续发帧时最短启动间隔为 C+1。以 MHz 计 f，平均延迟为 $\bar C/f$ μs，信息吞吐率为 $kf/(\bar C+1)$ Mbit/s，码字吞吐率将 k 换为 n。每 F 帧重载一次时，分母另加 $(n+1)/F$。这些是含预期译码失败在内的处理能力，未扣除无效载荷或误纠正。

## 4. 验证证据

[核验记录](../reports/general/validation.json) 包含模型输入哈希、板级仿真终态和 LTX 探针宽度。重新生成的 6 个 Golden 文件与归档逐字节一致。原始 XDC 与板级构建副本的有效内容一致，副本末尾多一个空行。

[Python 向量生成器](../model/general_vectors.py) 复用 [combinations 枚举与逐码字校验](../model/orbgrand.py)，固定种子 `0x640410`。独立 Golden 对完全排序后的每个错误模式重新计算码字 syndrome，不复用 RTL 的分拆状态机或窗口。通用比较只取完整码字、首个命中排名、序号及失败标志。原 299 帧额外核对固定 V3 的原始期望文件。未启用的 LLR 填入 +15、未启用的行填 1，以检测旧状态和错误屏蔽。

| 项目 | 实际结果 |
|---|---|
| [Python](../reports/general/python_tests.txt) | 24 项通过，含矩阵秩、分拆闭式枚举、重复列与平局优先级 |
| Verilator | [G4](../reports/general/g4/lint.txt)、[G19](../reports/general/g19/lint.txt)、[板级](../reports/general/g19/lint_board.txt) 无 Error。保留未使用信号或参数、复位链声明初始化的警告。ILA 探针在综合后连接 |
| [G4 窗口](../reports/general/g4/simulation/rows_01/rows.csv)、[G19 窗口](../reports/general/g19/simulation/rows_01/rows.csv) | 每版 11 组，17576 个多错元组全部按序匹配。用排名作列标签并强制搜尽，检查窗口抽头、公共项和虚假命中。独立测试每三拍放行一个排名，其周期不同于整机 |
| [G4 定向](../reports/general/g4/simulation/priority_01/simulate.txt)、[G19 定向](../reports/general/g19/simulation/priority_01/simulate.txt) | LW5 同窗 (4,1) 先于 (3,2)。LW11 的 (10,1) 先于 (6,5)，在 G4 跨窗口、G19 同窗。另测全零 H 的零模式优先 |
| [G4 RTL](../reports/general/g4/simulation/top_02/frames.csv)、[G19 RTL](../reports/general/g19/simulation/top_02/frames.csv) | 各 805 帧通过，含 328 帧预期耗尽。覆盖重加载、列写空拍、非法配置、忙时输入、复位中断、连续帧、幅度平局、最后一次查询命中 |
| [G4 网表](../reports/general/g4/simulation/netlist_01/comparison.json)、[G19 网表](../reports/general/g19/simulation/netlist_01/comparison.json) | 各从 100 MHz 的 routed.dcp 导出 funcsim，XSim 回放 1550 字 ROM 中的配置及全部帧，逐帧比对期望码字和失败位，805 个周期数与各自 RTL 全相同。未加 SDF，时序另依据 STA |
| [G19 板级 BIST](../reports/general/g19/simulation/bist_01/simulate.txt) | 仿真覆盖首次启动、装载中及搜索中按键复位，完整运行 805 帧通过，0 自检失败、0 超时。没有实板或 ILA 实测数据 |

初次 [G4 top_01](../reports/general/g4/simulation/top_01/simulate.txt) 在 20 ns 因测试台释放复位的同一仿真时刻立即读取组合 `cfg_ready` 而失败。只调整测试台的采样时刻，保留失败记录及其旧测试台哈希。正式数据取两版 `top_02`。

| 全部 805 帧 | 参考查询合计 | 有效物理检查合计 | 多错窗口数 | 总周期 | 平均 / 最大周期 |
|---|---:|---:|---:|---:|---:|
| G4 | 359218 | 362621 | 137938 | 145660 | 180.944 / 1765 |
| G19 | 359218 | 362706 | 72137 | 80696 | 100.243 / 841 |

统计脚本再按 Golden 元组分组计算每帧应计入的物理检查数，并核对逐帧数据。组间帧数和输入分布不同，混合平均值仅用于回归。Hamming(7,4) 对置换列遍历全部 128 个硬判决。行相关例的 n=7、r=3、实际秩为 2，故 k=5。`last64` 在第 4630 次参考查询纠正成功，前一帧 `stress64` 在同一序号耗尽。最后重装 BCH 并复测 8 帧。

## 5. Vivado 实现与关键路径

[OOC 脚本](../scripts/general/ooc.tcl) 在综合前加入周期约束及 `HD.CLK_SRC BUFGCTRL_X0Y0`，每个周期单独执行 synth、opt、place、route，最多两个线程。每次只综合一种 P。资源、Setup/Hold、功耗及关键路径均可由 [implementation.csv](../reports/general/implementation.csv) 回查 [G4](../reports/general/g4/ooc/) 和 [G19](../reports/general/g19/ooc/) 的原始报告。

### 5.1 综合估计和布线后静态时序

G4 综合 3763 LUT、2606 FF，G19 综合 5751 LUT、3149 FF。两版在 20、10、9、8 ns 下的综合 WNS 分别为 +11.653、+1.653、+0.653、−0.347 ns，WHS 均 +0.229 ns。8 ns 的综合 TNS 为 −8.665 ns。所有核心 OOC 均为 0 BRAM、0 DSP。下表只列布线后结果，各行 THS 和路由错误数为 0。

| 版本 | 约束 MHz | LUT / FF | WNS / TNS ns | WHS ns | 总 / 动态功耗 W | Setup 数据路径 / 布线 ns |
|---|---:|---:|---:|---:|---:|---:|
| G4 | 50 | 3729 / 2606 | +9.483 / 0 | +0.153 | 0.111 / 0.009 | 10.366 / 6.474 |
| G4 | 100 | 3729 / 2606 | +0.495 / 0 | +0.155 | 0.120 / 0.018 | 9.355 / 5.736 |
| G4 | 111.111 | 3732 / 2606 | +0.212 / 0 | +0.150 | 0.122 / 0.020 | 8.720 / 5.391 |
| G4 | 125 | 3749 / 2606 | −0.207 / −4.323 | +0.103 | 0.125 / 0.022 | 8.175 / 4.855 |
| G19 | 50 | 5708 / 3149 | +8.884 / 0 | +0.148 | 0.113 / 0.010 | 11.051 / 9.015 |
| G19 | 100 | 5707 / 3149 | +0.595 / 0 | +0.151 | 0.124 / 0.021 | 9.349 / 5.767 |
| G19 | 111.111 | 5720 / 3149 | +0.239 / 0 | +0.133 | 0.127 / 0.024 | 8.716 / 6.594 |
| G19 | 125 | 5721 / 3149 | −0.252 / −4.264 | +0.085 | 0.130 / 0.027 | 8.115 / 4.818 |

两版最高已测通过的 OOC 频点均为 **111.111 MHz（9 ns）**，按原 299 帧换算的信息吞吐率分别为 22.763、32.433 Mbit/s。G19 在 9 ns 下的最差路径从 b 寄存器到 high_window。两版在 125 MHz 均未满足 Setup，未将该频点折算为有效吞吐率。离散的独立实现不能证明绝对 Fmax。OOC 没有外部 I/O 延迟预算和分区引脚位置，Vivado 报告 `Route 35-198`，结论限于受约束的内部路径。功耗为 Vivado 默认活动率、无 SAIF 的 vectorless 估计，按报告精度取整。没有板上功耗数据，不能用这些估计推断每个码型的实测能耗。

### 5.2 剩余瓶颈与并行度

- 100 MHz 两版最差路径均从 `local_min_reg` 经过全局八选一和下标译码返回 `remaining_reg`，共 12 级逻辑。G19 的 [关键路径](../reports/general/g19/ooc/clk10/critical_setup.rpt) 为 3.582 ns 逻辑加 5.767 ns 布线。125 MHz 同样受此反馈路径限制。增加校验通道不能加速这个环。
- G19 的 [50 MHz 最差路径](../reports/general/g19/ooc/clk20/critical_setup.rpt) 从 j0 到 high_window，布线占 81.58%，路径上可见扇出 88、75、130 的网。共享地址减小独立读端口需求，同时让一组控制信号驱动更多选择器。此处报告的是该路径上的扇出，不代表全芯片最大值。
- 100 MHz 的 [G4](../reports/general/g4/ooc/clk10/utilization_hierarchical.rpt) 和 [G19](../reports/general/g19/ooc/clk10/utilization_hierarchical.rpt) 中，row_search 连同下级从 1269 LUT / 226 FF 增到 3219 LUT / 769 FF，选择器从 2072 / 156 变为 2099 / 156。整体 LUT 增加 53.04%，FF 增加 20.84%。Vivado 有跨层优化，不能把某个子层的 LUT 数直接解释成纯调度逻辑的面积。

## 6. 性能、通用性代价及规模变化

### 6.1 固定 BCH(31,21) 公平对照

同一器件、Q5、原有 299 帧、LW20/HW4，均采用 ABBAS_SCHEDULE。各版 134 帧预期失败。旧版结果来自 [冻结的对照表](../reports/v3/comparison.csv)。V1 使用 STRICT_LW，其 138 帧预期失败属于不同策略，不并入此表。功耗列为 50 / 100 MHz OOC 总功耗估计。最大周期是这组输入的观测值。

| 核心 | 50 MHz LUT / FF | 平均 / 最大周期 | 50 MHz 平均延迟 μs | 50 / 100 MHz 信息吞吐率 Mbit/s | 功耗 W |
|---|---:|---:|---:|---:|---:|
| V2c | 8746 / 2765 | 56.826 / 90 | 1.137 | 18.158 / 未收敛 | 0.150 / 0.204 |
| V3-stream | 4605 / 1137 | 39.980 / 62 | 0.800 | 25.622 / 51.245 | 0.145 / 0.190 |
| V3-parallel | 3938 / 1357 | 16.789 / 23 | 0.336 | 59.024 / 118.049 | 0.119 / 0.136 |
| G4 | 3729 / 2606 | 101.505 / 173 | 2.030 | 10.243 / 20.487 | 0.111 / 0.120 |
| G19 | 5708 / 3149 | 70.943 / 118 | 1.419 | 14.595 / 29.190 | 0.113 / 0.124 |

- 两版通用核心在该组的参考查询均为 63044。G4 共检查 64652 个有效候选、30350 拍，G19 为 64701 个、21212 拍。G19 的 9138 拍差额与多错窗口从 27073 减到 17935 的差额相等。
- 对比 V3-parallel，在相同 100 MHz 下 G19 多 1769 LUT（+44.92%）和 1792 FF（+132.06%），BCH 平均周期为其 4.23 倍。G4 的 LUT 可减少 5.31%，FF 增加 92.04%。这些是整机差值，包含可加载 H、宽度和规模增加、选择器、窗口及调度变化，不能归因于 H 存储单项。
- 原 V3-parallel 的 331 个多错候选固定连线一次并行判断，且单错不需仲裁。G19 在该码上搜尽要扫 104 个窗口，单错还要在匹配集合里取最小。固定业务无需为通用性承担这些开销。

### 6.2 固定码长，改变搜索边界

令 H 的第 i 列为 $x^i\bmod(x^{16}+x^{12}+x^5+1)$，i 从 0 到 63，实际秩 16。四组均使用相同 32 帧，含定向帧和均匀随机量化值。表中候选数含零与全部单错，延迟和吞吐按 50 MHz OOC 换算。

| LW / HW | 候选上限 | 预期失败 | G4 / G19 平均周期 | G4 / G19 平均延迟 μs | G4 / G19 信息吞吐率 Mbit/s |
|---|---:|---:|---:|---:|---:|
| 20 / 4 | 396 | 29 | 157.125 / 107.281 | 3.143 / 2.146 | 15.178 / 22.165 |
| 40 / 2 | 445 | 28 | 116.594 / 78.031 | 2.332 / 1.561 | 20.409 / 30.368 |
| 40 / 3 | 1906 | 28 | 591.469 / 246.750 | 11.829 / 4.935 | 4.051 / 9.687 |
| 40 / 4 | 4630 | 28 | 1579.219 / 753.938 | 31.584 / 15.079 | 1.519 / 3.179 |

候选更多时也可能更快。LW40/HW2 的 380 个多错候选在 G19 仅需 38 个窗口，LW20/HW4 的 331 个却要 104 个窗口。HW2 搜尽时 G19 的 86 拍中有 42 拍在等前缀。HW4 搜尽时只等 8 拍，827 个窗口成为主要开销。随着 h 增加，固定最小排名的组合数迅速上升。更大边界并未在这批输入中持续降低耗尽数，样本没有信道模型或发送真值，不能据此估计 BER、FER 或编码增益。

### 6.3 固定 LW40/HW4，改变 n

使用十行 H，列 i 为第 `i mod 10` 个单位向量，硬判决仅前十位为 1。初始 syndrome 有十个 1，四次及以内翻转无法清零，因而每个长度都必定搜尽。每个长度使用一帧构造输入以隔离提前终止的影响。

| n | 合法多错数 | 含零与单错 | G4 / G19 检查窗口 | G4 / G19 周期 | G4 / G19 通道利用率 |
|---:|---:|---:|---:|---:|---:|
| 15 | 1732 | 1748 | 1751 / 827 | 1765 / 841 | 24.73% / 11.02% |
| 31 | 4488 | 4520 | 1751 / 827 | 1765 / 841 | 64.08% / 28.56% |
| 47 | 4565 | 4613 | 1751 / 827 | 1765 / 841 | 65.18% / 29.05% |
| 64 | 4565 | 4630 | 1751 / 827 | 1765 / 841 | 65.18% / 29.05% |

利用率为合法多错数除以 $P\times B$。m≤40 时最多引用排名 39，因此 n≥39 后多错集合不再随码长增长。较短码只屏蔽越界通道，整行无效仍会发射，节省了边界跳转逻辑，却浪费周期。另一个满秩稠密矩阵 (47,35)、LW32/HW4 的 32 帧中有 15 帧耗尽，平均周期 601.250 / 331.375，50 MHz 信息吞吐率 2.906 / 5.265 Mbit/s。

**选择依据。** G19 覆盖 LW40 下最大的 j=19，一行至多一拍发射。它相对 G4 的物理宽度为 4.75 倍，最大 CRC 配置的平均周期加速仅 2.09 倍，小码 Hamming(7,4) 则均为 4.5 拍。考虑目标器件的资源余量和大搜索边界的延迟，板级采用 G19。若面积优先，G4 保留了相同的配置范围和译码结果。尚存的短码空窗口、最小值反馈和宽窗口选通信号布线开销均可从上述数据直接观察。

## 7. AX7020 板级准备

[单独的板级顶层](../board/general/ax7020_general.sv) 与 [构建 Tcl](../scripts/general/board.tcl) 使用原 [引脚约束](../board/ax7020.xdc) 的副本。教程 V1.01 PDF 第 36–37 页给出 U18 的 50 MHz 时钟，第 58–60 页给出 N15 低有效按键和 M14、M15、K16、J16 低有效 LED，第 34、103–104 页为 LVCMOS33 的依据。板级设计的配置来自预置 ROM，通用核心有运行时接口，当前板级外壳没有主机写配置通道。

- ROM 为 1550×387 bit。高两位 00 表示配置头，01 为 H 列，10 为帧，11 停机。帧含 320 位 LLR 与 65 位期望值 `{decode_fail,codeword}`。FETCH、SEND、WAIT_RESULT、HALT 顺序工作，超时、配置拒绝或比较失败单独判错。LED[0…3] 依次表示运行、完成、通过、失败。
- 板级综合插入 ILA 前为 5885 LUT、3421 FF、21.5 BRAM36 等效。含 ILA 的[布线结果](../reports/general/g19/board/ax7020_50mhz/utilization.rpt)为 **7528 LUT、6737 FF、29.5 BRAM36 等效、0 DSP**，分别占器件 14.15%、6.33%、21.07%、0%。[层次报告](../reports/general/g19/board/ax7020_50mhz/utilization_hierarchical.rpt) 中译码器为 5749 LUT、3149 FF、0 BRAM，ILA 为 8 BRAM36。
- 20 ns 下 WNS/WHS 为 +8.707/+0.059 ns，TNS/THS 为 0，routing errors 为 0。最差 [Setup](../reports/general/g19/board/ax7020_50mhz/critical_setup.rpt) 从分拆控制到 high_window，11.277 ns 中布线占 9.062 ns。最差 Hold 位于 ILA 存储路径。总功耗估计 0.131 W，动态 0.023 W。
- [bitstream DRC](../reports/general/g19/board/ax7020_50mhz/bitstream_drc.rpt) 无阻塞错误，有 PDCN-1569 三项、RTSTAT-10 和 ZPS7-1 各一项 Warning。[方法学报告](../reports/general/g19/board/ax7020_50mhz/methodology.rpt) 另列 LUTAR-1、SYNTH-6、XDCB-5。内部无未约束端点，按键同步首级和 LED 采用原 XDC 例外。未引入 PS。
- ILA 深度 1024、输入寄存一级，依次观察 control 16 位、counts 45 位、cycles 80 位、actual 和 expected 各 65 位。深度不足以覆盖整轮，后续可在 complete 或 bad 触发查看终态。仿真预期为 configs=21、frames=passed=805、failed=0、decode_failures=328、无超时、last=42、max=841、total=80696，`led_n=4'b1001`。板级相邻帧启动间隔为 C+3。首配置头握手至停机共 $80696+3\times805+2\times744=84599$ 拍，即 1.69198 ms，含重新配置开销。
- 本机构建目录提供 [工程](../build/general/g19/board/ax7020_50mhz/general.xpr)、[BIT](../build/general/g19/board/ax7020_50mhz/general.bit)、[LTX](../build/general/g19/board/ax7020_50mhz/general.ltx) 与 routed.dcp。二进制及波形按现有规则由 Git 忽略。BIT、LTX、DCP 的 SHA-256 见 [ready.json](../reports/general/g19/board/ax7020_50mhz/ready.json)。**未执行 Program Device，未采集真实波形，以上自检计数均来自仿真。**

## 8. 复现与归档

从项目根目录执行，使用 Windows Python 3.11、Vivado 2025.1 和 WSL Verilator。`run.py` 与 `netlist.py` 拒绝复用既有实验目录。以下复跑命令使用新名字，重复执行时需另选名称。`summarize.py` 固定核验本文的归档实验名，默认可在只含源码和报告的工作树中运行。本地有原产物时加 `--artifacts` 核对哈希。

```powershell
python -m unittest discover -s model -p "test_*.py" -v
python -m model.general_vectors
foreach ($d in 'g4','g19') {
    $p = $d.Substring(1)
    wsl -e verilator --lint-only --sv -Wall -Wno-fatal "-GLANES=$p" --top-module general_decoder -f scripts/general/rtl.f
    python scripts/general/run.py $d rows rows_repeat
    python scripts/general/run.py $d top top_repeat
    foreach ($period in 20,10,9,8) {
        python scripts/general/run.py $d ooc "clk$($period)_repeat" --period $period
    }
    python scripts/general/netlist.py $d clk10_repeat netlist_repeat --rtl top_repeat
}
python scripts/general/run.py g19 bist bist_repeat
python scripts/general/run.py g19 board board_repeat
python scripts/general/summarize.py --artifacts
```

定向优先级测试不读 ROM，可在独立目录直接运行 XSim。

```powershell
$root = (Get-Location).Path
$rtl = Get-Content scripts/general/rtl.f | ForEach-Object { Join-Path $root $_ }
foreach ($p in 4,19) {
    $dir = New-Item -ItemType Directory -Path "build/general/g$p/simulation/priority_repeat"
    Push-Location $dir.FullName
    try {
        xvlog -sv -d "LANES=$p" @rtl "$root/tb/general/tb_priority.sv"
        xelab --debug typical --mt off work.tb_priority -s tb_priority
        xsim tb_priority -R
    } finally {
        Pop-Location
    }
}
```

`reports/general/{g4,g19}/simulation/` 保存 XSim 编译、展开、运行日志和逐帧或逐组 CSV。行为级 WDB 位于相应的 `build/general/` 目录。`ooc/clk20、clk10、clk9、clk8` 各自保留约束、输入哈希、综合及布线报告。板级单独归档在 `g19/board/ax7020_50mhz`。在其他工作树中重新构建的二进制随环境和时间戳可能变化，必须使用同次构建的 BIT 与 LTX。
