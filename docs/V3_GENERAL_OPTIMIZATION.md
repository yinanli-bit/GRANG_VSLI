# V3-General · 从固定四错窗口到八错 Landslide

2026-12-15 · `dev/v3-general` · 基线提交 `6cc12b4b3f658aaf6ccf81287357641938d16ee1` · Vivado 2025.1 · `xc7z020clg400-2`

**选用 L8 构建 AX7020。** 在同一组 805 帧上，原 G19 用 80,696 拍，L8 用 39,996 拍，降低 **50.44%**。100 MHz 独立实现的 LUT 从 5,707 降到 4,062，FF 从 3,149 降到 2,444。LW40 时最高可运行 HW8。代价包括跨 LW 的推测检查、高扇出列写入和部分短码的无效前缀周期。只处理固定 BCH(31,21) 时，原 V3-parallel 仍有更高的吞吐率。

[综合和布线记录](../reports/general/landslide_implementation.csv) · [逐配置结果](../reports/general/landslide_profiles.csv) · [验证记录](../reports/general/landslide_validation.json) · [原 G4/G19 实现数据](../reports/general/implementation.csv) · [原 G4/G19 逐配置数据](../reports/general/profiles.csv) · [固定 V3 数据](../reports/v3/comparison.csv)

## 1. 设计边界与瓶颈

| 功能 | 本版约定 |
|---|---|
| 配置范围 | 同一个网表可加载 n=2…64、r=1…min(n−1,16)、LW_MAX=1…40、HW_MAX=1…8。综合时仅选择展开宽度 L4 或 L8 |
| 码型 | 任意满足 $Hc^T=0$ 的二元线性码。支持零列、重复列、非系统码和不满秩检查行。软件按 $k=n-\mathrm{rank}_{GF(2)}(H)$ 折算信息吞吐率 |
| 输入 | 64 个有符号 Q5，3 位小数。`llr_in[5*i +: 5]` 对应 H 第 i 列。正数硬判 1，零判 0，−16 的幅度为 16。未启用位置忽略 |
| 查询 | Basic ORBGRAND，沿用 `ABBAS_SCHEDULE`。先零模式、再全部 n 个单错，不以 LW 限制单错。多错按 LW、HW、从最小到次大排名的字典序提交 |
| 输出 | `done` 一拍。`codeword_out[63:0]` 为原始位序完整码字，高位清零。耗尽时 `decode_fail=1` 并返回硬判决作诊断。接口不提取信息位 |
| 兼容性 | `cfg_hw` 扩为 **4 位**，ROM 头使用 [21:18]，原 [20:18] 的 1…4 均为零扩展。旧板级向量前 805 帧不变。其他译码及配置握手保持原语义 |

[顶层](../rtl/general/general_decoder.sv) 在空闲时以 `cfg_valid && cfg_ready` 接收一个配置头，优先于 start。非法头使 `cfg_error` 有效一拍并保留旧配置。随后按 `h_valid && h_ready` 写 n 个 16 位列向量，位置 0 在先，清掉 r 以上位，写入可停顿。无空拍时首次启动与配置头间隔 n+1 拍。`start && ready` 锁存输入，busy 期间不接收新事务。允许一套配置连续送帧。同步高有效复位中断当前事务并清除配置有效性。

原 G4/G19 的 [G19 50 MHz 关键路径](../reports/general/g19/ooc/clk20/critical_setup.rpt) 为 j0 到高窗口寄存器，布线 9.015 / 11.051 ns，沿途扇出可达 130。另有三个结构限制。

- 分拆状态只保存第三、第四排名，转移条件分别为三错、四错推导。换成八错后，枚举每种 HW 的专用公式难以维护。
- LW40/HW4 下 G19 在 n=15 和 64 均发射 827 批，分别只有 1732 和 4565 个合法多错。有效通道利用率为 11.02% 和 29.05%。G4 的 1751 批中还含块对齐造成的前导空位。
- 旧结构每拍由两个动态起点切出至多 38 个 16 位列，再对胜者并行查原位。最大排名仅 39，第三大排名最多 12。实际读出范围、并发需求和数据寿命均有差异。

## 2. 文献与课程依据

文献使用本地 `docs/references/` 的原始 PDF，页码按文件从 1 开始。下述四权重分组、提前提交条件和存储划分为本项目设计。未采用论文中的 ASIC 性能数字。

| 资料 | 对应实现 |
|---|---|
| Duffy 等，2022，*Ordered Reliability Bits Guessing Random Additive Noise Decoding*，§III-B/C，PDF 4–6 页，式 (7)–(9)、Fig. 3–4、Algorithm 2 | 去掉严格递增的基础阶梯，将整数分拆变为非降残量。找可移动的最右项，增一并重建右侧 |
| Abbas 等，2022，*High-Throughput and Energy-Efficient VLSI Architecture for Ordered Reliability Bits GRAND*，§IV，PDF 6–9 页，Fig. 5–11 | 可载入 H、并行单错、公共补偿 syndrome、并行 XOR/判零与确定性优先选择 |
| Riaz 等，2025，*A Sub-0.8-pJ/bit Universal Soft-Detection Decoder Using ORBGRAND*，§III，PDF 4–9 页，Fig. 3、4、6 | 按需提取最小可靠性值、排序与猜测重叠，按剩余量滑动，取消无用后续工作 |
| Ji 等，2025，*Efficient ORBGRAND Implementation With Parallel Noise Sequence Generation*，§III-B、IV-C/D，PDF 4、8–10 页 | 固定前 h−2 个排名，将末对按 (+1,−1) 展开。这里在线生成全部前缀，未使用分拆种子 ROM，也未切换到 sLWO |
| [Chapter 1 Introduction](ppt/Chapter%201%20Introduction.pptx) 第 8、11–12 页 | 用数据依赖分离必须等待排序的多错和只依赖 H 的并行单错，比较 PPA |
| [Pipeline and parallel processing](ppt/Pipeline%20and%20parallel%20processing.pptx) 第 7–10、13–17、20–23 页 | 将地址、读取、校验、仲裁切开，同步传递标签。四个 LW 共享一次前缀更新，区分时钟、有效并行度和功耗 |
| [Chapter 6 Folding](ppt/Chapter%206%20Folding.pptx) 第 3–5、8 页 | 排名树跨时间共享，胜者逆置换每拍复用两路读口。用有效计数管理排名缓存的生命周期 |
| [Unfolding](ppt/Unfolding.pptx) 第 2–3 页 | 空间展开最后两项，横向每拍处理 P 个 j，按行保持逻辑依赖次序 |
| [Chapter 9 Algorithm Strength Reduction](ppt/Chapter%209%20%20Algorithm%20Strength%20Reduction%20in%20Filters%20and%20Transformations.pptx) 第 3–5 页 | 用增量减法更新剩余重量，提取公共 XOR 和斜向共享的列读地址 |
| [Retiming](ppt/Retiming.pptx) 第 3–5 页 | 检查环路寄存器依赖。保留最小值删除反馈，在单错归约之后、搜索启动之前增加一级前馈寄存，利用排序等待隐藏它。这是流水切分，未声称执行全图重定时 |

## 3. Landslide 的数学变换

### 3.1 边界与候选数

设升序排名 $1\le v_1<\cdots<v_h\le n$，$m=\sum_i v_i$，$T_h=h(h+1)/2$。设 $u_i=v_i-i$，有

$$
0\le u_1\le\dots\le u_h\le n-h,\qquad \sum_i u_i=m-T_h.
$$

$T_8=36$，$T_9=45$。因此 LW_MAX=40 时，八错覆盖所有数学上可能的 HW。取 $h_c=\min(n,HW_{\max})$，可达的上限为

$$
M=\min\left(LW_{\max},\sum_{i=0}^{h_c-1}(n-i)\right).
$$

装载 H 的前 $h_c$ 次有效写入顺便累加并饱和至配置 LW，不增加加载周期。HW_MAX=1 或 M<3 时，单错未命中即失败。n=64、LW40 下，HW 上限为 4、5、6、7、8 时，含零与单错的完整候选数分别为 4630、7232、8463、8709、8721。

### 3.2 把完整四权重组留给较大的 LW

将 3…M 划成不重叠的区间 $[L,U]$。首组为 $L=3$，$U=3+((M-3)\bmod 4)$，随后每组宽 4，令 $D=U-L$。例如 M=40 对应 3…4、5…8、…、37…40。候选密集的高 LW 可完整复用前缀。每组只为上界 U 推进一次分拆状态，各子权重 $m=U-k$，$0\le k\le D$。

### 3.3 通用前缀状态

[landslide.sv](../rtl/general/landslide.sv) 使用倒序物理槽 $x_p=v_{h-p+1}$，p 表示含当前项在内尚需分配的项数。只有 $p=h,\dots,3$ 存在于前缀，未使用槽为零。x₃ 是第三大排名。其上界由 $3x_3+3\le40$ 得到 12，故所有前缀槽只需 4 位。零表示不存在，不会在校验中当作第零列。

对于固定前缀，保存该处之后按最小阶梯重建后仍可分配的重量

$$
E_p=U-\sum_{q>p}x_q-px_p-T_{p-1}.
$$

初始化 $x_p=h-p+1$，所有 $E_p=U-T_h$。选择最小的可移动 p，也就是升序序列最右可移动的前缀项，条件为 $E_p\ge p$ 且 $x_p+p\le n$。将 $x_p$ 加一，所有 $3\le i\le p$ 以原值为基准并行更新

$$
x'_i=x_p+1+p-i,\qquad E'_i=E_p-p.
$$

更小的排名保持不变。提升基底时其右侧 p−1 项也须至少同步提升一级，恰好消耗 p。没有可移动项时，若 $h<h_c$ 且 $T_{h+1}\le U$ 则进入下一 HW，否则结束当前组。三角数以 $T_{h+1}=T_h+h+1$ 更新。h=2 使用空前缀及 $E_3=U-3$。

这相当于对 Landslide 末两维作空间展开，并在最后裁剪 n 的上界。对短码，生成器可能访问无法容纳末对的前缀，随后跳过。此处没有使用可变除数的 Build-mountain，也没有逐 HW 编写分拆公式。

### 3.4 紧凑末对、列复用与正确性

[landslide_search.sv](../rtl/general/landslide_search.sv) 令 $a=x_3+1$，$b=a+1+E_3$。最早可行的左移量为 $s=\max(0,b-n-D)$。从 $lo=a+s,\ hi=b-s$ 开始，第 d 个水平通道在偏移 k 上生成

$$
x_2=lo+d,\qquad x_1=hi-d-k .
$$

仅当 $k\le D$、$hi>lo+2d+k$、$hi\le n+d+k$ 有效。下一块取 $(lo+P,hi-P)$，只有它仍满足 $lo+P<n$ 且 $hi>lo+2P$ 才占用下一拍。空行不发射任何比较，必要时传递结束标志。

固定 h、前缀和 k 后，所有合法的次大排名是一个连续整数区间。比 s 更早的位置即使取最大 k 也越界，此后的各块互不重叠。每个合法元组有唯一的权重组、h、前缀、k 和 d 所在块。较小权重的合法前缀一定也满足 U 的最小阶梯条件。因此按上界生成不会漏解，越界或重复排名由有效掩码排除。

记 $S_i=H_{\pi(i)}$ 为第 i 个排名对应的 H 列，$s_c=Hy^T$，其中 y 是硬判决。公共校验项为

$$
s'=s_c\oplus\bigoplus_{p=3}^{h} S_{x_p},\qquad
hit_{k,d}=valid_{k,d}\land(s'=S_{lo+d}\oplus S_{hi-d-k}).
$$

每个前缀只求一次公共项。低侧只依赖 d，高侧只依赖 d+k。因此 4P 个通道共用 P 个低侧、P+3 个高侧和至多 6 个前缀读地址。L8 的 32 个候选最多用 25 个列地址。按三类地址分为 64×16、64×16 和 16×16 的逻辑阵列，广播写入，Vivado 按读口复制为分布式 RAM。16 深度的前缀阵列只写排名 1…15。每帧由 available 限定有效范围，无需清空阵列。

### 3.5 启动与提交

```mermaid
flowchart LR
  CFG["运行时头和 n 列 H"] --> H["原位列、行掩码与 M"]
  Y["64 × Q5"] --> HARD["硬判决和幅度"]
  H --> SC["零校验及全部单错"]
  HARD --> SC
  SC -->|零命中| OUT["完整码字及失败位"]
  SC --> MIN["原精确 8×8 最小值树"]
  HARD --> MIN
  MIN -->|匹配集合取一个| OUT
  MIN -->|每两拍一个排名| BANK["低侧、高侧、前缀列存储"]
  H --> BANK
  SC -->|寄存启动| GEN["分组 Landslide"]
  BANK -->|available| GEN
  GEN --> BLOCK["按 n 裁剪并分块"]
  BLOCK --> TAP["共享列读取与公共 XOR"]
  BANK --> TAP
  TAP --> MATCH["4 × P 判零"]
  MATCH --> ARB["按 LW、批次、通道提交"]
  ARB -->|取消后续排序| MIN
  ARB --> FIX["每拍逆映射两个排名"]
  MIN -->|原始位置表| FIX
  FIX --> OUT
```

- [rank_selector.sv](../rtl/general/rank_selector.sv) 保持基线源码不变。单错匹配集合非空时只在其中取一次最小的 $(|LLR_i|,i)$，包括重复列时也只翻转一个位置。否则每两拍删除全局最小项并输出一个原始位置，最多取 $\min(n,M-1)$ 项。零模式优先。单错检查不受多错排序前缀限制。
- 零命中 1 拍，单错命中 5 拍，无多错且单错未命中 2 拍。多错启动在单错归约后寄存一拍，排序器同时开始 LOCAL、GLOBAL。`available` 达到 $\min(n,U-1)$ 即可推进该权重组。后续排序与当前组搜索重叠，完成后取消排序。
- 依次寄存裁剪范围和前缀、读出列及有效掩码、比较结果与标签，然后仲裁。长行每拍发射一块，`more` 保持下一前缀。结束时冲刷未提交的年轻批次。搜索耗尽直接返回硬判决。多错成功复用两个原位读口，每拍翻转至多两位，用 $\lceil h/2\rceil$ 拍完成。
- 组内按较大 k、较早批次、较小 d 判优。同 k 的首个命中保留，较大 k 可以取代旧结果。只有命中组内最小 LW 或到达组末才允许提交。不同组严格递增。例如末个定向帧先遇到 LW9 的 (1,8)，后来的 LW7 三错 (1,2,4) 才是正确选择。只按物理时间早停会给出另一合法码字。

## 4. 功能验证

[独立 Python 模型](../model/orbgrand.py) 仍用 combinations 枚举、独立排序，再对每个候选码字重新算 syndrome。对重量 h，最大排名不超过 $LW_{\max}-T_{h-1}$。先用该上界限制组合池，避免构造 $\binom{64}{8}$ 个组合。[单元测试](../model/test_general.py) 再用递归定和枚举交叉验证。Golden 不调用 RTL 的剩余量转移或分组逻辑。

[生成器](../model/general_vectors.py) 固定随机种子 `0x640410`。原 21 组、805 帧完整保留，新增 10 组、72 帧。原程序尾部的 STOP 移到最后。新增样本含 HW5…8 的最小重量、各自最后一项命中及再多一错的耗尽，LW35/36 的八错边界，同一 CRC 输入扩展到 HW8，短码及跨 LW 竞争。CRC 列为 $x^i\bmod(x^{16}+x^{12}+x^5+1)$，无协议初值、反射或末异或。

| 证据 | 实际结果 |
|---|---|
| [Python](../reports/general/landslide_tests.txt) | 26 项通过，含完整分拆对照、列秩、优先级、板级双 ROM 重组 |
| [L4 lint](../reports/general/l4/lint.txt)、[L8 lint](../reports/general/l8/lint.txt)、[板级 lint](../reports/general/l8/lint_split.txt) | Verilator 无 Error。保留选择器未使用的键高位、板级调试端口、共享测试参数和复位链初始化警告 |
| [L4 分拆](../reports/general/l4/simulation/final_rows/rows.csv)、[L8 分拆](../reports/general/l8/simulation/final_rows/rows.csv) | 各 22 组，51,496 个多错候选。列值写成排名标签，强制未命中。按 LW 独立游标逐项检查完整性、顺序和有效性。每 3 拍放行一列，独立测试周期不代表整机周期 |
| [定向仲裁](../reports/general/l8/simulation/final_priority/simulate.txt) | 两版均通过同 LW 多命中、跨水平块、全零 H 的零模式优先。整机最后两帧另外检查同批和跨批较小 LW 后到 |
| [L4 RTL](../reports/general/l4/simulation/final_top/frames.csv)、[L8 RTL](../reports/general/l8/simulation/final_top/frames.csv) | 每版 31 组 877 帧对比通过，359 帧预期译码耗尽。原 805 帧仍为 328 帧耗尽。覆盖 H 写入空拍、非法 n、HW=9 拒绝、连续帧、忙时干扰、平局、装载及搜索复位 |
| [L4 网表](../reports/general/l4/simulation/netlist/comparison.json)、[L8 网表](../reports/general/l8/simulation/netlist/comparison.json) | 分别从 100 MHz OOC 布线后 DCP 导出功能网表，XSim 对照 877 帧完整码字及失败位，逐帧周期与 RTL 相同。无 SDF，时序取自 STA |
| [板级 BIST](../reports/general/l8/simulation/split_bist/simulate.txt) | 行为级仿真 877 帧全部符合预期，0 自检失败、0 超时。未进行实板验证 |

`queries` 是 Golden 的串行获胜序号或耗尽总数。`physical` 统计零、已检查的全体单错、提交到判定级的有效多错通道，含同一组内为保证顺序而额外检查的候选，排除无效通道及冲刷的在途批次。`batches` 只计含有效多错的批次。`stalls` 是生成器运行且排名未就绪的采样数，可能与末块工作重叠。上述数量不能直接相加作为时延。[汇总脚本](../scripts/general/summarize.py) 按 Golden 合法元组集合重新分组，独立核对物理检查数及完整搜索批次。

| 输入 | 核心 | 串行查询总数 | 有效检查总数 | 多错批次 | 总周期 | 最大周期 |
|---|---|---:|---:|---:|---:|---:|
| 原 805 帧 | G4 | 359218 | 362621 | 137938 | 145660 | 1765 |
| 原 805 帧 | G19 | 359218 | 362706 | 72137 | 80696 | 841 |
| 原 805 帧 | L4 | 359218 | 371220 | 34533 | 49132 | 450 |
| 原 805 帧 | L8 | 359218 | 371297 | 24661 | 39996 | 315 |
| 全 877 帧 | L4 | 679849 | 694544 | 69085 | 85246 | 967 |
| 全 877 帧 | L8 | 679849 | 694627 | 50407 | 67347 | 730 |

## 5. 实验和方案选择

### 5.1 分步实现，100 MHz OOC

每个实验在综合前设置时钟及 `HD.CLK_SRC BUFGCTRL_X0Y0`，最多两个线程，各自运行 synth、opt、place、route。表中为布线后数据。中间实验只保留测量证据，当前工作树只维护最终的一套 RTL。`l4`、`l8` 分别使用 P=4、8，实际并行比较器数为 16、32。旧 G4、G19 的比较器数分别为 4、19。

| 版本 / 实验前缀 | LUT / FF | WNS / WHS ns | 总功耗 W | 原 805 帧周期 | 全 877 帧周期 |
|---|---:|---:|---:|---:|---:|
| L4 单数组 `clk` | 6339 / 3357 | +0.356 / +0.087 | 0.122 | 54704 | 97293 |
| L4 分库存储 `ram` | 3658 / 2279 | +0.209 / +0.093 | 0.123 | 54704 | 97293 |
| L4 末端对齐 `final` | 3661 / 2280 | +0.162 / +0.107 | 0.122 | 49132 | 85246 |
| L8 单数组 `clk` | 7298 / 3524 | −0.235 / +0.105 | 0.124 | 43610 | 75645 |
| L8 分库存储 `ram` | 4059 / 2443 | +0.189 / +0.078 | 0.122 | 43610 | 75645 |
| L8 末端对齐 `final` | 4062 / 2444 | +0.393 / +0.069 | 0.125 | 39996 | 67347 |

1. [首轮综合日志](../reports/general/l8/ooc/clk10/vivado.txt) 出现 Synth 8-4767。单个多读口数组未能映射为分布式 RAM，展开为寄存器和 MUX，L8 最差路径从 sc 到列寄存器的复位端，100 MHz 未收敛。仅声明 ram_style 不能保证推断成功。
2. [拆成三类读口](../reports/general/l8/ooc/ram10/utilization_hierarchical.rpt) 后，另将零排名处理改为屏蔽，检查计数的延迟掩码移到 TB，缩窄获胜标签。L8 的 LUT 降低 44.38%，FF 降低 30.68%，逐帧周期不变。100 MHz 最差路径转到 sc 经过单错归约至生成器 upper，布线占 7.276 / 9.745 ns。
3. [末端对齐并寄存启动](../reports/general/l8/ooc/final10/critical_setup.rpt) 后，L8 的 877 帧总周期再降低 10.97%。在 n=64、LW40/HW8 下，批次数由 825 降至 697。启动新增的寄存器被排序等待覆盖。最终 [L8 层次报告](../reports/general/l8/ooc/final10/utilization_hierarchical.rpt) 给出搜索模块 2003 LUT、635 FF，其中生成器 279 LUT、79 FF。全核心 506 个 LUT 用于存储，含搜索模块 490 和原位映射 16。

### 5.2 独立周期扫描

综合后 L4 为 3732 LUT、2280 FF，L8 为 4151 LUT、2444 FF。两者在 20、10、9、8 ns 的综合 WNS 为 +11.862、+1.862、+0.862、−0.138 ns，WHS 均 +0.249 ns。8 ns 综合 TNS 为 −8.133 ns。最终 OOC 的 BRAM、DSP、布线错误及 THS 均为零。

| 核心 | MHz | 布线后 LUT / FF | WNS / TNS ns | WHS ns | 总 / 动态功耗 W | 数据路径 / 布线 ns |
|---|---:|---:|---:|---:|---:|---:|
| L4 | 50 | 3660 / 2280 | +9.242 / 0 | +0.109 | 0.112 / 0.010 | 10.641 / 7.168 |
| L4 | 100 | 3661 / 2280 | +0.162 / 0 | +0.107 | 0.122 / 0.019 | 9.685 / 6.358 |
| L4 | 111.111 | 3667 / 2280 | +0.074 / 0 | +0.102 | 0.125 / 0.022 | 8.810 / 5.560 |
| L4 | 125 | 3681 / 2280 | −0.312 / −6.860 | +0.104 | 0.127 / 0.025 | 8.177 / 4.915 |
| L8 | 50 | 4061 / 2444 | +9.036 / 0 | +0.094 | 0.114 / 0.011 | 10.732 / 9.959 |
| L8 | 100 | 4062 / 2444 | +0.393 / 0 | +0.069 | 0.125 / 0.022 | 9.505 / 5.927 |
| L8 | 111.111 | 4067 / 2444 | +0.507 / 0 | +0.074 | 0.128 / 0.025 | 8.343 / 5.236 |
| L8 | 125 | 4089 / 2444 | −0.259 / −2.168 | +0.087 | 0.131 / 0.028 | 8.196 / 4.950 |

两版最高已测通过 **111.111 MHz**。各频点独立实现，布局变化会影响裕量，不能把它解释为精确 Fmax。125 MHz 的两条最差路径均为 `local_min_reg → remaining_reg`，跨越 12 级组合逻辑。100 MHz 也受该反馈限制。L8 在 50 MHz 单独实现中的最差路径是配置状态到 capacity 的使能，布线占 9.959 ns。OOC 未设外部输入输出延迟和分区引脚位置，`Route 35-198` 限制端口路径分析，比较仅针对内部约束。

功耗采用 Vivado 默认活动率的 vectorless 估计，未导入 SAIF。L8 的 100 MHz 估计值较 G19 高 1 mW。这个差值不能证明真实功耗有显著变化，也不能从中推出单码型实测能耗。

### 5.3 相同码型与边界的公平比较

C 是 start 接受沿到 done 置位沿的间隔。复用当前配置、连续输入且不跨帧重叠时，最短启动间隔 C+1。以 MHz 计 f，平均延迟为 $\bar C/f$ μs，信息处理吞吐率为 $kf/(\bar C+1)$ Mbit/s，码字吞吐率把 k 换为 n。每 F 帧重装一次配置时分母增加 $(n+1)/F$。统计包含耗尽帧。未基于信道和真实发送字测量 BER、FER 或有效载荷吞吐率。

**原 BCH(31,21) 的 299 帧。** 相同 Q5、LW20/HW4、ABBAS_SCHEDULE、134 帧预期失败。表中硬件指标均取 100 MHz OOC，50 MHz 一列只给该频点下的吞吐率。

| 核心 | LUT / FF | WNS / WHS ns | 平均 / 最大周期 | 平均延迟 μs | 50 / 100 MHz Mbit/s | 功耗 W |
|---|---:|---:|---:|---:|---:|---:|
| V3-parallel | 3938 / 1357 | +2.393 / +0.126 | 16.789 / 23 | 0.168 | 59.024 / 118.049 | 0.136 |
| V3-stream | 4607 / 1137 | +0.588 / +0.117 | 39.980 / 62 | 0.400 | 25.622 / 51.245 | 0.190 |
| G4 | 3729 / 2606 | +0.495 / 0.155 | 101.505 / 173 | 1.015 | 10.243 / 20.487 | 0.120 |
| G19 | 5707 / 3149 | +0.595 / 0.151 | 70.943 / 118 | 0.709 | 14.595 / 29.190 | 0.124 |
| L4 | 3661 / 2280 | +0.162 / 0.107 | 45.478 / 70 | 0.455 | 22.591 / 45.182 | 0.122 |
| L8 | 4062 / 2444 | +0.393 / 0.069 | 41.341 / 63 | 0.413 | 24.799 / 49.597 | 0.125 |

L8 比 G19 少 28.82% LUT、22.39% FF、41.73% 平均周期。相比 V3-parallel 多 124 LUT、1087 FF，平均周期约为其 2.46 倍。固定全并行版将 331 个多错候选一次展开，单错又有列唯一性保证。通用实现保留可写 H、精确仲裁、排名表和迭代控制，不能把整机资源差值单独算作 H 的代价。

**CRC(64,48) 固定 32 帧。** 用同一批 64 位输入改变配置，HW8 只比较支持它的两版。另列随机满秩 (47,35) 的 32 帧。吞吐率按 100 MHz OOC 换算。

| 码长和 LW/HW | 预期失败 | G4 / G19 平均周期 | L4 / L8 平均周期 | L4 / L8 信息吞吐率 Mbit/s |
|---|---:|---:|---:|---:|
| 64，20/4 | 29 | 157.125 / 107.281 | 61.969 / 55.625 | 76.228 / 84.768 |
| 64，40/2 | 28 | 116.594 / 78.031 | 81.688 / 79.875 | 58.050 / 59.351 |
| 64，40/3 | 28 | 591.469 / 246.750 | 167.750 / 120.188 | 28.444 / 39.608 |
| 64，40/4 | 28 | 1579.219 / 753.938 | 402.281 / 281.406 | 11.902 / 16.997 |
| 64，40/8 | 26 | 不支持 | 829.500 / 626.406 | 5.780 / 7.651 |
| 47，32/4 | 15 | 601.250 / 331.375 | 179.938 / 137.688 | 19.344 / 25.237 |

在 CRC LW40/HW4 上，L8 相比 G19 减少 62.67% 周期。但 HW2 时平均增加 1.844 拍。原因是权重组等待到 U−1 个排名，少量的双错窗口无法覆盖每两拍一项的排序延迟。HW8 将多错集合从 4565 增至 8656，前缀数和短行数也增加。32 帧中耗尽数从 28 到 26，仅代表这组输入。

### 5.4 有效并行度和短码开销

完整搜尽时的利用率为合法多错数除以实际发射批次及物理比较器数的乘积。旧版为 G4/G19 的 4/19 路，新版为 L4/L8 的 16/32 路。空前缀在新设计中不占用比较批次，但占用生成器时钟。

| n，LW/HW | 多错数 | G4 / G19 批次 | L4 / L8 批次 | G19 / L4 / L8 利用率 |
|---|---:|---:|---:|---:|
| 31，20/4 | 331 | 159 / 104 | 40 / 32 | 16.75% / 51.72% / 32.32% |
| 64，40/4 | 4565 | 1751 / 827 | 420 / 284 | 29.05% / 67.93% / 50.23% |
| 64，40/8 | 8656 | 不支持 | 935 / 697 | — / 57.86% / 38.81% |

保留原十行重复单位列构造，硬判决仅前十位为 1，四次翻转不能清空 syndrome。固定 LW40/HW4，n=15、31、47、64 的 G19 均为 841 拍，L8 依次为 **258、310、313、313** 拍。n≥39 后多错排名集合不再扩大。n=15 有 22 个跳过的前缀。更极端的 n=9、LW40/HW8 测试有 248 个跳过前缀、184 个有效批次。该架构在短码且上限过宽时仍有明显扫描成本。L4 的利用率较高，L8 的绝对批次数较少。

### 5.5 适用范围与最终选择

对于可切换码型和宽搜索边界，L8 比 L4 在 100 MHz 下多 401 LUT、164 FF 和约 3 mW 估计功耗。原 805 帧总周期从 49,132 降至 39,996，且 AX7020 有足够容量，因此板级选择 L8。面积最优先时可选 L4。对固定 BCH 的吞吐率需求仍应评估 V3-parallel。

增加 HW 对应增加剩余量状态槽和公共 XOR 输入，无须为每种 HW 再推一条分拆方程。若将 LW 提高到 45 或以上，须同步审查 HW 容量、排名和余量位宽、前缀列地址、优先标签、配置格式与超时上界。当前通用性止于表列范围。除短码前缀外，排序反馈、列写入的高扇出和末行通道空闲仍是限制。

## 6. AX7020 板级验证准备

[板级 RTL](../board/general/ax7020_general.sv) 从 ROM 自动加载全部 31 组配置。通用译码器有运行时握手，板级外壳只内置测试序列，没有外部主机配置通道。沿用 [原 AX7020 XDC](../board/ax7020.xdc) 副本，教程 V1.01 第 36–37 页的 U18、50 MHz，第 58–60 页的 N15 低有效 KEY1 和 M14、M15、K16、J16 低有效 LED，第 34、103–104 页的 LVCMOS33。LED 依次表示运行、完成、通过、失败。

最初 2105×387 bit 命令 ROM 超出 2048 字深度，1228 个非帧命令只需短字。最终采用 2105×24 bit 控制 ROM，保存 2 位操作码和最多 22 位参数，另用 877×385 bit 数据 ROM 只保存 LLR、期望码字及失败位。FETCH 按 PC 和已完成帧数同步并行读取，两版 BIST 逐帧周期相同。

| 50 MHz，含 ILA | LUT / FF | BRAM36 等效 / DSP | WNS / WHS ns | 总功耗 W |
|---|---:|---:|---:|---:|
| [原通用 G19，805 帧](../reports/general/g19/board/ax7020_50mhz/utilization.rpt) | 7528 / 6737 | 29.5 / 0 | +8.707 / +0.059 | 0.131 |
| [L8 单 ROM，877 帧](../reports/general/l8/board/ax7020_50mhz/utilization.rpt) | 5878 / 6426 | 51 / 0 | +7.864 / +0.052 | 0.134 |
| [L8 双 ROM，877 帧](../reports/general/l8/board/split_50mhz/utilization.rpt) | 5881 / 6033 | 22 / 0 | +8.656 / +0.057 | 0.130 |

双 ROM 节省 29 块等效 BRAM，最终 14 块用于 BIST，8 块用于 ILA。布线后占用器件 LUT 11.05%、FF 5.67%、BRAM 15.71%。TNS/THS 均为零，无路由错误。[最差 Setup](../reports/general/l8/board/split_50mhz/critical_setup.rpt) 从选择器 position 到低侧 RAM 数据输入，10.841 ns 中布线占 9.763 ns。最差 Hold 在 ILA 采样存储器。[bitstream DRC](../reports/general/l8/board/split_50mhz/bitstream_drc.rpt) 无 Error，保留 PDCN-1569、RTSTAT-10、ZPS7-1 警告。[方法学报告](../reports/general/l8/board/split_50mhz/methodology.rpt) 另列 LUTAR-1、SYNTH-6、XDCB-5。

ILA 深度 1024，输入寄存一级。control、counts、cycles、actual、expected 分别为 16、45、80、65、65 位。可在 complete 或 bad 触发查看终态。仿真预期为 configs=31、frames=passed=877、failed=0、decode_failures=359、无超时、last=27、max=730、total=67347，`led_n=4'b1001`。首个配置头到停机 $67347+3\times877+2\times1227=72432$ 拍，即 1.44864 ms。当前 BIST 配置计数为 5 位，31 组已到上限，扩展向量时需调整对应计数与探针。

**交付为 split_50mhz，未执行 Program Device，未进行实板采集。** [工程](../build/general/l8/board/split_50mhz/general.xpr) · [BIT](../build/general/l8/board/split_50mhz/general.bit) · [LTX](../build/general/l8/board/split_50mhz/general.ltx) · [产物 SHA-256](../reports/general/l8/board/split_50mhz/ready.json)。构建文件和 WDB 在本地 `build/`，由 Git 忽略。

## 7. 复现与归档

在项目根目录、Vivado 2025.1 和 Python 3.11 环境运行。实验名不得重用，以下用 `repeat` 前缀。归档的 `final10` 使用 10 ns，其他后缀同理。`summarize.py` 按本文固定的归档目录核对，只有保留原始本地构建时才加 `--artifacts`。

```powershell
python -m model.general_vectors
python -m unittest discover -s model -p "test_*.py" -v
foreach ($d in 'l4','l8') {
    $p = $d.Substring(1)
    wsl -e verilator --lint-only --sv -Wall -Wno-fatal "-GLANES=$p" --top-module general_decoder -f scripts/general/rtl.f
    python scripts/general/run.py $d rows repeat_rows
    python scripts/general/run.py $d priority repeat_priority
    python scripts/general/run.py $d top repeat_top
    foreach ($t in 20,10,9,8) {
        python scripts/general/run.py $d ooc "repeat$t" --period $t
    }
    python scripts/general/netlist.py $d repeat10 repeat_netlist --rtl repeat_top
}
python scripts/general/run.py l8 bist repeat_bist
python scripts/general/run.py l8 board repeat_board
python scripts/general/summarize.py --artifacts
```

原 `partition_rows.sv`、`row_search.sv` 和旧版专用构建选择已移除。旧实现可由 `6cc12b4` 恢复，历史报告仍在 `reports/general/g4`、`g19`。当前 [filelist](../scripts/general/rtl.f) 只引用一套实现。`reports/general/l4`、`l8` 归档最终四频点、网表、仿真及 100 MHz 中间试验，首版与双 ROM 的板级报告分开保存。中间试验输入哈希对应当时源码，不能用最终 RTL 逐项复现。额外中间扫描和重复的模块自检原始日志存放于本地 `build/general/` 的对应 `trial_reports` 目录。
