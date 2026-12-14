# V2a 核心 RTL 速查笔记

> Abbas 2022 架构复现：保留 V1 的冒泡排序与 STRICT_LW 查询顺序，将逐候选校验改为固定互连的批次并行校验。

## 1. 核心思想：硬件固连，内容更新

- SR1、SR2、SR3 的物理槽位及 XOR Bus 连线固定不变。
- 每次 LOAD，根据 `lw` 和 `fold` 从稳定的 `sorted_h` 中选择数据，更新三个寄存器窗口及 `s_comp`。
- 每个槽位存放的是按可靠性排名重排后的 H 矩阵列 `s_x`（10 bit），而非排名 x 本身。
- **空间并行**：同一批次的多条 Bus、多个 Lane 同时校验。
- **时间复用**：改变寄存器内容，使用同一套 XOR 阵列处理不同批次。

当前 RTL 的 SR1/2/3 采用并行重新装载，而非逐槽移位，因此窗口前仍有动态 MUX；XOR 阵列内部则为固定连接。

## 2. Batch、Bus、Lane

| 概念 | 含义 |
|---|---|
| Batch | 一次 LOAD 所对应的全部多比特候选，由 `(lw, fold)` 确定 |
| Bus | Batch 内的一组固定互连校验通路，共 6 条（RTL 编号 0~5） |
| Lane | Bus 内负责校验单个候选的硬件单元 |

**一次 LOAD，六条 Bus 同时获得所需数据；一次 CHECK，所有有效 Lane 同时完成校验。** 不是每条 Bus 分别 LOAD。

以 LW=20 为例：

| fold | 候选类型 | 有效 Lane 数 |
|---:|---|---:|
| 0 | HW=2/3 | 33（各 Bus：9、8、6、5、3、2） |
| 1 | HW=4，λ₄=1 | 14 |
| 2 | HW=4，λ₄=2 | 7 |
| 3 | HW=4，λ₄=3 | 2 |

4 个 Batch 共检查 56 个多比特候选，消耗 8 拍（假设无提前命中）；另有 1 拍 SINGLE。

## 3. 同一物理 Lane，处理不同候选

令 m=lw，a=fold，物理槽位 l、j、b 从 1 开始：

```text
SR1[l] = s_(m-3a-l)    l=1..12
SR2[j] = s_(j+a)       j=1..12
SR3[b] = s_(b+a)       b=1..5

s_comp = sc            a=0
s_comp = sc XOR s_a    a>0
```

- Bus 0（HW2）：连接 SR1[j]、SR2[j]；仅 a=0 有效。
- Bus b（b=1..5，HW3/4）：固定连接 SR1[j+b]、SR2[j]、SR3[b]。
- 校验结果再与 `s_comp` 异或并判零；命中必须同时满足 `lane_valid`。

例：LW=20，固定物理连接 SR1[3]、SR2[2]、SR3[1]：

| fold | SR1[3] | SR2[2] | SR3[1] | 对应分拆 |
|---:|---|---|---|---|
| 0 | s₁₇ | s₂ | s₁ | (17,2,1) |
| 1 | s₁₄ | s₃ | s₂ | (14,3,2,1) |
| 2 | s₁₁ | s₄ | s₃ | (11,4,3,2) |
| 3 | s₈ | s₅ | s₄ | (8,5,4,3) |

物理连线始终不变，只改变其中的数据；fold>0 时还通过 s_comp 加入 s_a。

## 4. LOAD → CHECK 为什么需要两拍？

```text
Scheduler：确定 lw、fold
    ↓ LOAD：load_windows=1
同一上升沿：SR1、SR2、SR3、s_comp 全部写入
    ↓ CHECK：check_batch=1
固定 XOR → NOR 判零 → 二维优先编码器
    ↓ 下一上升沿
命中：保存 error_mask、done=1、返回 IDLE
未命中：安排下一 Batch，或进入下一 LW / FINISH
```

**注意时钟沿：** 刚进入 LOAD 时，窗口仍然是旧数据；LOAD 结束的上升沿才完成装载，同时进入 CHECK。CHECK 结束的上升沿才采纳校验结果。

`syndrome_windows.sv` 的 `for (genvar slot=...)` 在 elaboration 阶段展开硬件，不是软件逐次循环。各槽位的 `always_ff` 在同一个上升沿并行更新。因此一次 LOAD 即可装载全部窗口，而不是每个槽位占一拍。

## 5. Scheduler 与 Core 的配合

状态：`IDLE → ZERO → SINGLE → LOAD → CHECK`，搜索耗尽后 `FINISH → IDLE`。

| 信号 | 作用 |
|---|---|
| `lw` / `fold` | 决定当前检查哪一批 |
| `check_zero` / `check_single` | 零模式 / 当前 LW 的单比特校验 |
| `load_windows` | 窗口寄存器写使能 |
| `check_batch` | 当前批次的组合校验结果可以被采纳 |
| `advance_lw` | LW 增加时，`single_shift` 同步右移 10 bit |
| `check_hit` / `stop` | 命中反馈，调度器提前返回 IDLE |
| `exhausted` | 搜索耗尽，核心报告失败 |
| `busy` / `done` | 正在搜索 / 核心完成脉冲 |

CHECK 未命中时：若还有 HW4 批次（下一个 a 满足 `4a+6 <= lw`），则 fold++ 并返回 LOAD；否则若未达到 LW_MAX，则 LW++、fold=0，回到 SINGLE；全部耗尽后进入 FINISH。LW=1、2 没有多比特候选，SINGLE 后直接增加 LW。

`array_hit` 是组合逻辑输出，在 LOAD 时也可能为 1（旧窗口与新参数不匹配）。**只有 `check_batch && array_hit` 才是真正的批次命中。**

`single_shift` 是 V2a 专用的真实移位寄存器，与 SR1/2/3 的并行重新装载不同。ZERO、SINGLE 不需要 LOAD 窗口。

## 6. 文件对应关系

| 文件 | 职责 |
|---|---|
| `partition_scheduler.sv` | 决定何时检查、装载及下一批参数 |
| `syndrome_windows.sv` | 按照参数并行装载窗口 |
| `xor_bus_array.sv` | 固定互连，并行校验 |
| `abbas_priority_encoder.sv` | 选最小命中 Bus，再选该 Bus 最小 j，恢复排序坐标掩码 |
| `decoder_core_abbas.sv` | 集成模块、命中反馈、锁存输出 |

> 记住：Scheduler 决定检查什么，Windows 准备数据，Array 并行计算，Core 决定是否结束。当前实现每个多比特 Batch 占 LOAD+CHECK 两拍；未来研究窗口装载及任务重叠时再考虑优化。
