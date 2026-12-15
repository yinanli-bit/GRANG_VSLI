# ORBGRAND RTL Development Plan

> 研究目标：基于 Abbas 2022 的 ORBGRAND VLSI 架构，完成可复现、可综合、可逐步优化的 SystemVerilog 译码器，并在 Zynq AX7020 上开展架构对比。
>
> 本文是开发规范与路线图。V0/V1 的已运行结果见 README 和 reports/v1。
> V1 已完成布局布线、bitstream、Program Device 与 AX7020 50 MHz 真实硬件验证（第 13 节）。
> V1 已冻结于 `81a9a5f9d25c296834e1e2e2a0f4209dd026c9fc`，基准为 [docs/V1_BASELINE.md](docs/V1_BASELINE.md)。
> 2026-12-10 正式授权并完成 V2a/b/c 的功能验证、独立综合/实现及板级 bitstream 准备；V2 未上板，等待人工审查，见第 14 节。
> 2026-12-14 授权 V3，在独立分支完成两种等价架构及最终板级文件，见 [V3 优化报告](docs/V3_OPTIMIZATION.md)。V3 尚未上板。
> V3-General 在 `dev/v3-general` 完成通用 H、运行时搜索配置、两种物理并行度对照和 G19 板级准备，见 [通用架构报告](docs/V3_GENERAL_OPTIMIZATION.md) 与第 15 节。尚未上板。
> 后续优化必须保留可比较的基准版本。

## 1. 文献与项目边界

- **主要硬件参考**：S. M. Abbas et al., *High-Throughput and Energy-Efficient VLSI Architecture for Ordered Reliability Bits GRAND*, IEEE TVLSI, 2022, DOI: [10.1109/TVLSI.2022.3153605](https://doi.org/10.1109/TVLSI.2022.3153605)。重点 Section III、IV、V，Fig.5–11。
- **算法参考**：K. R. Duffy et al., *Ordered Reliability Bits Guessing Random Additive Noise Decoding*, IEEE TSP, 2022。V0–V3 主要实现 Basic ORBGRAND，不实现多段拟合。
- **VLSI 方法**：Parhi 教材中的流水线、重定时、并行处理、展开、折叠、算法强度缩减。
- 开发环境：Windows + VS Code + Codex + Python；已有 Vivado 2025.1。最终面向 AX7020（具体 part/package/speed grade 以实际开发板为准）。
- 当前不做 AXI、PS、DMA、UART、嵌入式软件、复杂构建系统或 UVM。译码器 RTL 不依赖厂商 IP，测试代码不进入综合文件列表。
  2026-12-09 授权的板级阶段仅在 board/ 增加 ROM 自检、PL I/O 和 ILA，ILA 不进入核心 OOC 实验。
- 这是一项缩小规模的论文架构复现，非原论文 128 bit、65 nm ASIC 的逐项复刻。

## 2. 初始规格与统一约定

| 参数 | 默认值 | 说明 |
|---|---:|---|
| N | 31 | BCH(31,21) |
| K | 21 | 信息位 |
| R | 10 | N-K，syndrome 位宽 |
| Q | 5 | 有符号 LLR 位宽 |
| FRAC_BITS | 3 | 初始量化小数位数 |
| LW_MAX | 20 | 最大 logistic weight |
| HW_MAX | 4 | 最大 Hamming weight；区别于物理并行度 |
| H | 固定 | 后续可选扩展为运行时加载 |
| 时钟/复位 | 单时钟、同步高有效 reset | 统一到所有时序模块 |

### 2.1 BCH 与位序

选择二进制 primitive narrow-sense BCH(31,21)，设计距离 5。以 GF(2^5) 本原多项式 `x^5+x^2+1`（0x25）为例，根为 α^1…α^4，生成多项式为：

`g(x) = x^10+x^9+x^8+x^6+x^5+x^3+1`（0x769）。

系统编码：`c(x)=u(x)x^10 + rem(u(x)x^10,g(x))`。软件与 RTL 约定 `codeword[i]` 对应 x^i 系数（i=0…30），信息位为 `codeword[30:10]`。

可构造 H 的第 i 列为 `x^i mod g(x)` 的 10 bit 系数向量，syndrome 的 bit t 对应 x^t。该 H 与上述编码相容，且低 10 列为单位阵。Golden Model 必须独立验证生成多项式、编码和 H 的秩与校验关系；不要直接采用未经确认的网上矩阵。

### 2.2 LLR 与索引

采用 LLR = ln(P(y|1)/P(y|0)) 的符号约定：LLR > 0 判 1，否则判 0；零判 0。BPSK: 0→−1，1→+1。
采用 5 bit 二补码定点数，初始小数位数为 3；软件量化（四舍五入规则须写清楚）饱和到 [-16,15] 的整数编码。绝对值输出使用 5 bit **无符号** 幅度，正确表示 abs(-16)=16，避免有符号溢出。

- `i` / `ind`：原始位置采用 0-based。
- `rank` / λ：算法可靠性排名采用 1-based；越小越不可靠。
- `s_rank = H[:, ind[rank-1]]`：按可靠性重排的校验矩阵列，宽度 R，绝非整数排名本身。
- 数组槽位可以 0-based，但公式仍保持 1-based；在模块边界明确转换。
- 精确排序按 `(abs(LLR), original_index)` 升序，平局取原始索引较小者；交换时保留索引与列向量的对应关系。

### 2.3 搜索策略（必须明确，不混为同一种算法）

**STRICT_LW（主基准）**：
1. 零错误检查。
2. 候选按 `(LW, HW, λ_P, λ_{P-1}, …, λ_2)` 升序排列，λ_1>λ_2>…>λ_P≥1。
3. 仅搜索 LW≤LW_MAX、HW≤HW_MAX、λ_1≤N 的候选，选择第一个合法码字。

**ABBAS_SCHEDULE（复现对照）**：
1. 零错误检查。
2. 按论文 IV-D，提前检查全部 N 个 HW=1 的候选，若多个命中则选可靠性排名最小者（明确的工程约定）。
3. 再按 STRICT_LW 中的多比特候选顺序搜索；对同一 LW，HW=2 优先于 HW=3，以适配并行 bus。
4. 其单比特搜索不限于 LW_MAX，这是与 STRICT_LW 不同的调度；两种策略可能给出不同译码结果。论文未公开完整 tie-break RTL，本项目采用确定性规则，不宣称逐 bit 等同作者私有实现。

V0 为两种策略提供独立参考，V1 默认 STRICT_LW，V2 优先实现 STRICT_LW 等价并行版本，再实现 ABBAS_SCHEDULE 对照配置（可使用独立 wrapper/编译期参数，而非复杂动态模式）。性能对比必须使用相同搜索策略与参数；不同策略单独比较 FER。

零 syndrome 不等于一定恢复了原始发送码字；搜索耗尽应输出失败状态而不是假装译码成功。

## 3. 项目目录（建议）

```text
orbgrand/
├── DEVELOPMENT.md          # 本文
├── README.md               # 运行方法、已验证结果
├── docs/
│   ├── references/         # 本地论文 PDF（受版权许可限制，不公开提交）
│   └── design_notes.md
├── model/
│   ├── bch.py
│   ├── orbgrand.py
│   ├── generate_vectors.py
│   └── test_model.py
├── rtl/
│   ├── common/
│   │   ├── bch_config_pkg.sv
│   │   ├── hard_decision.sv
│   │   ├── syndrome_calc.sv
│   │   ├── reliability_sorter.sv
│   │   └── word_generator.sv
│   ├── serial/
│   │   ├── partition_iterator.sv
│   │   └── decoder_core_serial.sv
│   ├── abbas/              # V2 时创建
│   │   ├── partition_scheduler.sv
│   │   ├── syndrome_windows.sv
│   │   ├── xor_bus_array.sv
│   │   ├── priority_encoder.sv
│   │   └── decoder_core_abbas.sv
│   └── orbgrand_top.sv
├── tb/
│   ├── tb_partition_iterator.sv
│   ├── tb_orbgrand.sv
│   └── vectors/
├── scripts/
│   └── rtl.f               # RTL 编译顺序；各版本按需使用独立 filelist
└── .gitignore
```

V0/V1 阶段只创建实际使用的文件；无需提前填满 V2 目录。不要为每一个 XOR、MUX 或计数器创建无意义的小模块。顶层负责控制与连接，独立模块对应可独立验证、后续可替换的硬件功能。保留基准代码，不在原地覆盖掉对照架构。

## 4. 顶层接口与公共数据流

初版使用整帧并行输入（这是内部实验接口，不代表板级 I/O）。推荐扁平向量形式方便 Vivado 集成：

```systemverilog
input  logic           clk;
input  logic           rst;
input  logic           start;
input  logic [N*Q-1:0] llr_in;   // 第 i 个 LLR: llr_in[i*Q +: Q]
output logic           busy;
output logic           done;
output logic           decode_fail;
output logic [N-1:0]   codeword_out;
output logic [K-1:0]   message_out;
```

- 只在空闲且 start=1 的上升沿接受一帧并锁存；busy 期间不接受新帧。
- done 为单周期脉冲；结果及失败标记保持至下一次接受新帧或复位。
- 成功返回修正后的合法码字和系统信息位；搜索耗尽时 decode_fail=1，保留硬判决向量作为诊断输出（不得当成有效译码）。
- 单帧串行事务：暂不重叠多帧。初始 syndrome 为零时直接完成，无需排序。
- 查询计数、译码周期数用于 TB 或轻量可选调试信号，避免为测量引入额外的综合开销。

公共前端：硬判决→初始 syndrome；必要时精确排序并生成 ind 和 sorted_H；核心输入 sc、sorted_H，返回 hit/fail 与排序坐标的错误掩码或翻转索引；公共后端还原原始位置并纠错。

```mermaid
flowchart TD
    IN[LLR buffer] --> HD[Hard decision]
    HD --> SC[Initial syndrome]
    SC --> Z{sc == 0?}
    Z -->|yes| OUT[Word generator / output]
    Z -->|no| SORT[Exact reliability sorter]
    IN --> SORT
    H[Fixed H columns] --> SC
    H --> SORT
    SORT --> CORE[Replaceable decoder core]
    SC --> CORE
    CORE --> OUT
    HD --> OUT
    SORT --> OUT
```

V1/V2 共享前端、后端和接口；核心可通过编译期参数或独立顶层选择，不能将两个核心同时综合为基准。

## 5. V0：软件 Golden Model（第一步）

1. 只用 Python 标准库完成 GF(2) 多项式余数、BCH 系统编码、H 列生成、syndrome、硬判决与可靠性排序。可选 NumPy 用于后续大规模 Monte Carlo，不是基本功能依赖。
2. 使用 `itertools.combinations` 独立枚举所有满足限制的候选，排序得到 Golden 查询序列。不要复制 RTL 迭代器的实现逻辑作为唯一参考。
3. 实现两种搜索策略、返回码字/信息位/命中候选/失败/查询数，并用全体码字的穷举或小码型参考验证基本性质。对 n=31 的完整 ML 比较不是当前必需。
4. 导出可供 SystemVerilog `$readmemh` 读取的十六进制向量及对应预期结果；文件位序、行格式、随机种子、生成命令写入 README。随机测试不依赖外部服务。
5. 验证 H 的秩为 10、编码输出 syndrome=0；逐列校验和直接多项式余数校验一致。

已通过独立组合枚举核对的确定性检查点（N=31）：

| 参数 | 合法候选数 |
|---|---:|
| STRICT_LW，LW≤20，HW≤4（含零模式） | 352 |
| HW=0 / 1 / 2 / 3 / 4 | 1 / 20 / 90 / 147 / 94 |
| ABBAS_SCHEDULE（含全部 31 个单比特候选） | 363 |
| m=20，HW=2 | 9 |
| m=20，HW=3 | 24 |
| m=20，HW=4 | 23 |

这些是**候选集合大小**，不是最坏译码时钟周期数。包括排序、窗口准备、控制和输出的周期由实际实现测量。

## 6. V1：串行 RTL Baseline（已冻结）

- 精确排序器先选容易实现和验证的逐轮比较/选择排序结构。暂不复制原论文 Bitonic 排序网络。
- 运行时整数分拆迭代器采用有界计数器/FSM，按既定顺序输出互异、合法的排名；不扫描 `2^N` 全部错误模式、不依赖巨大组合 ROM。先求清晰正确，不追求生成阶段每拍都有候选。
- 每次最多验证一个候选，直接计算 `sc ^ s[λ1] ^ ... ^ s[λP]`，再做零值检测。
- 验证 sc=0 快速路径、候选顺序、搜索边界、输出接口与 Golden Model 一致。
- 先独立测试迭代器的完整候选序列，再测试 decoder core 与全链路；不要让排序错误和分拆错误混在一起。

### V1 完成标准

- 复现 V0 的全部有向测试与固定随机种子测试。
- 分拆枚举无遗漏、无重复、无非法排名，逐项匹配 352 个参考候选。
- 每帧 codeword、message、decode_fail 与参考结果一致（对失败帧按接口定义比较）。
- 使用可用 HDL 工具完成编译、lint 和功能仿真；工具不可用时如实说明未运行，不能声明通过。
- 记录实际候选生成间隔与时钟周期。V1 暂不声称一个候选必然每周期生成。
- 保留 V1 可独立构建版本。V0/V1 完成后暂停，审阅代码与波形再开始 V2。

## 7. V2：Abbas 2022 并行 Decoder Core

原论文 Section IV、Fig.5–11 的主架构。目标：复现数据窗口、固定连接、并行 syndrome 检查、二维优先选择和 P>3 的时间复用，而不是直接将所有分拆做成 ROM。

V2a/b/c 已在独立分支实现并完成本轮软件/RTL/物理实验，详细论文对应、工程约定和当前限制见 [V2_REPRODUCTION.md](docs/V2_REPRODUCTION.md)。
这次授权只做缩小规模的作者架构复现；自主 VLSI 优化仍留给 V3/V4。

### 7.1 固定连接

数学采用 1-based 地址：

- `SR1[l] = s_(m-l)`，逆序窗口。
- `SR2[j] = s_j`，正序窗口。
- `SR3[b] = s_b`。
- P=2：`check = sc XOR SR1[j] XOR SR2[j]`。
- P=3：`check = sc XOR SR1[j+b] XOR SR2[j] XOR SR3[b]`。
- P>3：`check = s_comp XOR SR1[j+b] XOR SR2[j] XOR SR3[b]`。

每个 s 是 R bit 校验矩阵列，j、b、l 是固定物理槽位，rank 是算法可靠性排名，ind 是原始位置。用 `genvar`/`generate` 实现常数连接。不要在每条 lane 中引入动态地址 MUX。

### 7.2 时间复用

对 P>3，Controller 固定 λ4…λP：

`a=λ4; T=sum(λ4…λP); s_comp=sc XOR s_λ4 XOR … XOR s_λP`

窗口映射（我们的延伸推导）：

```text
SR1[l] = s_(m-T-2a-l)
SR2[j] = s_(j+a)
SR3[b] = s_(b+a)
l      = j+b
```

对于 P=4、m=20，三个任务分别固定 λ4=1、2、3。对 m=20 的有效候选数检查：

| Bus | HW | λ3（未折叠时） | 有效候选数 |
|---|---:|---:|---:|
| 1 | 2 | — | 9 |
| 2 | 3 | 1 | 8 |
| 3 | 3 | 2 | 6 |
| 4 | 3 | 3 | 5 |
| 5 | 3 | 4 | 3 |
| 6 | 3 | 5 | 2 |

| Fig.9 时间步 | λ4 | 有效候选数 |
|---|---:|---:|
| 1 | 1 | 14 |
| 2 | 2 | 7 |
| 3 | 3 | 2 |

m=20 时核心示例含 12、12、5 个 syndrome 槽位。参数化物理阵列按 LW_MAX 和支持范围决定，不能在运行时改变物理规模。对每个 m 验证窗口容量、边界、有效 lane 与完整枚举一致。

论文图中的红色 0 指禁用连接，不应将零数据当成有效 syndrome 检查。计算 `hit = lane_valid && (check == '0)`；有效性仅检查真实算法约束。二维编码器在同一批命中中按查询顺序选择最优先候选，并将当前 m/a/T 与 lane 地址对应到真实翻转排名。若 HW2 与 HW3 同时检查，HW2 优先。

先实现单独的窗口/阵列 TB，覆盖 Fig.5、6、9，再实现控制器和顶层。窗口加载是否能与校验同拍完成需要由 RTL 时序验证；论文的一个 time step 不能未经验证直接当作本实现的一个周期。

### 7.3 复现边界

- V2a：保持前端与 V1 完全相同，验证 STRICT_LW 等价，隔离核心并行收益。
- V2b：实现 Abbas 全部单比特提前检查（与对应 Golden Model 比较）。
- V2c：替换前端为精确 Bitonic 排序器；N=31 时可补一个无效输入到 32，保证无效项永远排在有效项之后，不能仅用可能冲突的最大幅度常数。
- 论文原实现采用 65 nm ASIC、n=128、量化 5 bit；核心无流水线。454 MHz、42.5 Gb/s（高 SNR 平均值）与 9.3 µs 最坏延迟为论文基准设置下报告值，不能用作 FPGA 的目标保证。

## 8. V3 自主优化与 V4 预留

V3 基于 `2180d01`，采用完整 ABBAS_SCHEDULE，顶层协议和量化参数不变。按新授权以实测瓶颈决定实验组合。下表的 V3a/b/c 为原研究方向，不代表三组已完成的实验。实际构建目标为 `stream` 与 `parallel`，共用精确 31 项奇偶排序和原位单错旁路。V4 未启动。

| 版本 | 方向 | 必须验证 |
|---|---|---|
| V3a | XOR/NOR/优先编码流水线、重定时 | 候选及元数据同步、提前终止、Fmax 与平均周期 |
| V3b | XOR 公共子表达式、平衡 XOR 树、扇出/互连优化 | 实际 LUT/布线时序，非单纯理论 XOR 数 |
| V3c | 2/3/4 索引核心、lane 折叠/时分复用 | 面积与最坏延迟、候选利用率 |
| V4a | 精确 top-L 部分排序（STRICT_LW 中 L=min(N,LW_MAX)） | 等价候选顺序、FER 不变 |
| V4b | 分段近似排序、改进噪声模式生成或 LUT 调度 | FER/BER 与面积、吞吐率重新对比 |

延伸阅读：Condo 2022（固定延迟与 LUT 调度）、Ji 2025（并行噪声序列生成）、Riaz 2025（JSSC 实际芯片、排序与译码重叠）。不要求立即复现。

## 9. SystemVerilog 编码原则

- 采用清晰层次和少量必要模块；模块/文件同名，`snake_case` 信号、`UPPER_CASE` 参数。
- 时序用 `always_ff` 非阻塞赋值，组合用 `always_comb` 或 `assign`；避免 latch、多驱动、意外符号扩展与截断。
- 常量可用 `localparam`、`package`；位宽由合理参数决定。限制参数范围并在 README 记录，不为从未计划支持的特殊配置堆叠运行时兜底。
- **严谨但不做过度防御式编程**：不引入多余异常分支、重复检查、泛型框架、巨型 FSM 或无意义包装层。只保留算法有效性、握手、复位、计数边界等必要逻辑；非法输入/不变量优先在 TB 中用断言检查。
- 可综合 RTL 禁止延时、动态数组、队列、文件 I/O、不可综合的软件式搜索；必要常量表可离线生成。TB 可使用仿真专用功能。
- 不添加不存在的功能，不为消除 lint 报警随意禁用检查；明确解释有意的位宽、符号和警告。
- 关键公式、位序和数据窗口映射用简短注释，避免逐行解释显然的语句。
- 先实现可测试的最小版本，不提前优化。不承诺无依据的综合、时序或仿真结果。

## 10. 验证与工具流程

### 10.1 必测场景

无错误、单比特错误、低可靠性双/三/四比特候选、LLR 零与最小负数、相同幅度、非连续原始位置、多个 syndrome 命中、无匹配搜索耗尽、最后一个合法候选命中、busy 期间 start、连续帧、复位中断。可构造合法 syndrome/排序列来单测核心，完整系统使用真实 BCH H。

注意：多比特候选被搜到不保证恢复真实码字；TB 的逐帧一致性是与指定算法参考输出比较，BER/FER 则与发送码字比较。

### 10.2 在 VS Code 内开发和测试

推荐扩展（不必同时安装多个提供 HDL 补全的扩展）：
- [Verilog-HDL/SystemVerilog](https://marketplace.visualstudio.com/items?itemName=mshr-h.veriloghdl)：编辑、语法高亮、lint 工具接入。
- [Verible](https://marketplace.visualstudio.com/items?itemName=CHIPSAlliance.verible)：可选语言服务、格式化/风格检查。
- [Verilog/SystemVerilog Tools](https://marketplace.visualstudio.com/items?itemName=AndrewNolte.vscode-system-verilog)：主 HDL 扩展的备选，按需要选用。

扩展本身不能代替仿真器。优先复用已经安装的 Vivado Simulator；若有 WSL2，可选 Verilator 做快速 lint 和仿真。无需为 V0 安装额外 EDA。VS Code 与 Vivado 使用同一份 RTL 文件。

V0 运行测试（从项目根目录）：

```powershell
python -m unittest discover -s model -p "test_*.py"
```

在 Vivado 2025.1 环境 PATH 已正确设置时，可调用独立工具；以下为示意，文件列表由实际项目生成：

```powershell
xvlog -sv <ordered RTL source files> tb/tb_orbgrand.sv
xelab work.tb_orbgrand -s orbgrand_sim
xsim orbgrand_sim -R
```

参考 [AMD UG900 2025.1](https://docs.amd.com/r/2025.1-English/ug900-vivado-logic-simulation/Vivado-Simulator-Quick-Reference-Guide)。

Verilator 可选 lint（已安装且 `rtl.f` 已生成后）：

```bash
verilator --lint-only --sv -Wall --top-module orbgrand_top -f scripts/rtl.f
```

### 10.3 何时进入 Vivado

- V0：Python 验证，无需打开 Vivado GUI。
- V1 各模块：尽早做 compile/lint 和小规模仿真，可从 VS Code 终端调用现有 XSim；不要积累到完整项目才编译。
- V1 全链路通过：正式在 Vivado 建立 RTL/TB file set，跑 behavioral simulation，检查关键波形；完成第一次综合与资源报告，形成可追溯 baseline。
- V2 核心/顶层通过：使用与 V1 一致的器件、约束、参数和工具版本运行综合/实现。
- V3/V4：按优化点单独修改，使用一致 test vectors、时钟约束、实现策略与统计口径评估。
- PS/PL 联合系统放在最终核心架构确定之后。本次提前建立可复用的 PL 独立测试平台，核心 RTL 保持不变。

## 11. 性能记录与公平对比

每个版本保留编译/仿真日志、随机种子、版本号、Vivado 时钟约束、报告、架构说明。建议记录：

| 指标 | 口径 |
|---|---|
| LUT / FF / BRAM / DSP | 相同器件和综合/实现阶段 |
| 时序 | WNS、TNS、关键路径；通过约束扫描确认可达 Fmax |
| 周期数 | 从接受 start 到 done 的时钟间隔，分别统计平均/最坏/分位数 |
| 候选数量 | 逻辑候选数与物理检查数量分开记录 |
| 吞吐率 | 单帧非重叠时 k/平均帧处理间隔；多帧时用稳态完成率 |
| FER / BER | 相同编码、调制、噪声、量化、搜索边界与足够样本 |
| 功耗/能量 | 一致活动条件与工具估计方法；注明非实测 |
| 有效 lane 利用率 | 有效候选检查数/可用 lane 时间槽 |

等价优化必须先通过 Golden Model；改变搜索顺序、阈值、近似排序的设计则单独评估 FER，不混为硬件加速。不得直接与 65 nm ASIC 数据做资源或功耗的绝对对比。

## 12. 当前任务与验收

- [x] 建立最小项目目录、README、RTL 文件清单。
- [x] V0：完成 BCH、两种查询策略与独立穷举参考；测试及向量生成通过。
- [x] V1a：整数分拆迭代器独立验证。
- [x] V1b：串行 syndrome 校验与控制器。
- [x] V1c：前端排序、顶层及自检 TB。
- [x] 运行可用工具，记录实际命令、通过/失败与未验证项。
- [x] 完成 100/50 MHz 独立 OOC 实现与独立频率扫描。
- [x] 完成 PL ROM 自检、故障注入及带 ILA 的 50 MHz 板级实现和 bitstream。
- [x] 完成 Program Device 和真实 ILA CSV/VCD 验证，299 帧全部通过。
- [x] 整理 V1 冻结基线、真实证据、Git 忽略规则及最终变更清单。
- [x] V0/V1 已人工审查冻结，并正式授权 V2。
- [x] V2a：独立窗口/阵列/控制器、核心及 STRICT_LW 整机验证。
- [x] V2b：全部单比特提前并行检查，对 ABBAS_SCHEDULE 验证。
- [x] V2c：五级精确非分段 Bitonic、无效填充、完整参考架构验证。
- [x] 三个目标独立执行 50/100 MHz OOC 综合及布局布线；保留 V2c 100 MHz 失败结果。
- [x] 复用原 PL 平台，完成三个 50 MHz 板级仿真、bitstream 及独立采集期望配置。
- [x] V3 逐拍发射和全并行多错核，独立 Golden、RTL、布线后功能网表及板级 BIST 仿真。
- [x] V3 两版 50/100 MHz OOC，最终全并行版附加 8/6.5 ns 独立实现，AX7020 50 MHz bitstream 和 LTX。
- [ ] V2、V3 实板验证等待另行授权。当前停在 V3 审查，未进入 V4 或 PS+PL。

**开发原则：先保证正确性，再验证论文核心，最后基于真实瓶颈优化。**

## 13. V1 布局布线与 AX7020 PL 独立验证（2026-12-09）

本阶段由用户单独授权，保持 V1 译码器、算法、量化、搜索策略不变；不进行 VLSI 架构优化，
不开发 V2 或 PS+PL 联合系统，不提交或推送 Git。原始 V1 报告不覆盖。

### 13.1 独立 OOC 实验

- `scripts/implementation.tcl` / `run_impl.py`：在新实验目录中重新综合、opt/place/route，保存 synthesized/placed/routed DCP。
- `scripts/implementation_reports.tcl`：统一输出资源、Setup/Hold summary、关键路径、route status、DRC、methodology、check_timing、vectorless power。
- 10 ns 与 20 ns 是独立实现，约束在综合前加入；扫描实验同样使用独立目录、同一源码和默认实现指令。
- OOC 端口时钟使用明确的 `HD.CLK_SRC` 虚拟全局缓冲位置。数据端口不分配板级管脚，也不编造边界 I/O 时序预算。
  只将寄存器间时序作为核心评估；OOC 外部接口/时钟模型与真实板级时钟树有区别。
- 频率扫描的结论是特定工具/器件/约束及单次布局结果下的已测试范围，不宣称全局最优 Fmax。
- 吞吐率以 K=21 信息位计算，明确区分译码器最小帧间隔与 ROM 自检平台的额外握手周期。
- 功耗为工具估计，保留其默认活动、环境和置信度报告；不等同实测功耗。

### 13.2 板级测试平台

```mermaid
flowchart LR
    CLK[U18 50 MHz] --> TEST[ROM / 自检 FSM / 周期与结果计数]
    KEY[KEY1 N15] --> SYNC[两级同步复位]
    SYNC --> TEST
    TEST -->|LLR/start/reset| DUT[未修改的 orbgrand_top]
    DUT -->|busy/done/fail/word/message| TEST
    TEST --> LED[低有效 LED1..4]
    TEST --> ILA[综合网表插入 ILA]
    DUT --> ILA
```

- `board/` 与核心 RTL 分离；内部 299×208-bit 同步 ROM 由现有 Golden 向量打包，不生成新算法期望。
- 每帧比较完整结果，138 帧预期 decode_fail 也应通过；另外计入实际 decode_fail 数，不能混作硬件错误数。
- 周期计数只覆盖译码器的接受 start 到输出 done；ROM/FSM 帧间开销单独记录。
- 超时标记为测试失败并停止，保持结果便于观察；按 KEY1 可清零、取消当前事务并重跑。
- 正常最终结果为 frames=299、passed=299、failed=0、decode_failures=138、timeouts=0。
- 官方教程依据：芯片第 28/31/94 页，PL 时钟第 36–37 页，PL LED/KEY 第 58–60 页，
  LVCMOS33 第 34/103–104 页，JTAG 第 33–35/114–115 页，ILA 第 115–122 页。
  详细引脚表及 GUI 步骤见 `board/README.md`，不猜测外设参数。
- 板级系统直接使用板载 50 MHz，20 ns 约束，使用同步高有效内部 reset；ILA 与 BIST 同一自由运行时钟域。

### 13.3 下载与验收

- `board/tb_ax7020.sv` 验证真实 V1、ROM 顺序、结果比较、独立时间戳、自动启动和复位恢复。
- `board/tb_bist_faults.sv` 验证错误结果/错误 decode_fail/超时都能被平台发现。
- `board/build.tcl` / `scripts/run_board.py` 创建工程并完成带 ILA 的板级实现。
  只有 20 ns Setup/Hold 满足、无 routing error、无阻止 bitstream 的 DRC Error，才生成下载文件。
- `board/program.tcl` / `scripts/program_board.py` 先检查构建文件哈希与门限，再发现器件、下载和保存 ILA 捕获。
- 必须分别记录 simulation passed、bitstream generated、device programmed、hardware verified 四种状态。
  没有 JTAG 目标或缺少硬件采样时保留阻塞原因，不能宣称实际板上通过。
- 原报告快照与受保护文件哈希在 `reports/v1_impl/baseline_snapshot/`；新增核心报告在 `reports/v1_impl/`，板级报告在 `reports/board/`。
- 实现结果见 `reports/v1_impl/summary.json`，真实上板结果见 `reports/board/hardware/jtag_20261209_225608/`。
  统一冻结口径见 [docs/V1_BASELINE.md](docs/V1_BASELINE.md)，完成后停止等待人工审查。

本次结果：100 MHz OOC WNS/WHS=0.072/0.156 ns，50 MHz OOC=8.443/0.139 ns；
独立扫描最高已测通过为 105.263 MHz（9.5 ns），111.111 MHz（9 ns）失败。
50 MHz 完整板级系统含 ROM/BIST/ILA，WNS/WHS=8.568/0.042 ns，全部可布线网络完成、bitstream DRC 无 Error，
`.bit/.ltx/routed.dcp` 已生成。原四组 V1 自检及板级自检/故障注入通过。
早期仅交付文件的延期记录保持不变；随后已完成 Program Device 和实际板上验证，当前状态以 22:56 的真实采集为准。

### 13.4 AX7020 上板环境及 JTAG 调试记录

- 开发环境：Windows、Vivado 2025.1、ALINX AX7020（XC7Z020）。
- 实际开发板 J13 跳帽保持 SD Card 启动模式，由于亚克力保护板限制，未切换至 JTAG 启动模式。
- 实验确认：SD Card 启动模式不影响本项目通过 USB-JTAG 对 PL 进行 bitstream 下载及 ILA 调试，无需修改 RTL、XDC 或实现脚本，也无需制作 SD 卡启动镜像。
- 初次连接失败的原因：
  1. SW1 电源开关未打开，开发板未正常供电。
  2. Windows 将板载 FT232H 下载器绑定至 Efinix libusbK 驱动，导致 Vivado 无法识别 JTAG Target。
- 解决方法：打开 SW1 电源开关，安装 Vivado Cable Drivers，并通过设备管理器将对应下载器驱动切换至 FTDI USB Serial Converter 2.12.36.20。
- 修复后成功完成 JTAG 硬件识别、Program Device 和 ILA 数据采集。
- V1 在板载 50 MHz 时钟下完成 299 帧硬件自检，全部与独立 Python Golden 的期望结果一致；
  138 帧预期译码失败、0 帧硬件测试失败、0 次超时，最大 990 周期、累计 218452 周期。
- 真实 [CSV](reports/board/hardware/jtag_20261209_225608/hardware_capture.csv)、
  [VCD](reports/board/hardware/jtag_20261209_225608/hardware_capture.vcd)、下载日志和成功状态均存在。
  CSV 的 1024 个终态采样通过只读检查；并非仅凭截图确认，也未将仿真文件作为硬件采集。

### 13.5 V1 冻结口径与后续比较边界

| 项目 | 冻结结论 |
|---|---|
| 原 100 MHz 综合 | LUT/FF=2635/914；WNS=-0.303 ns，仅为未布局的 Setup 估计 |
| 100 MHz OOC 实现 | LUT/FF=2599/914；WNS/WHS=0.072/0.156 ns |
| 50 MHz OOC 实现 | LUT/FF=2597/914；WNS/WHS=8.443/0.139 ns |
| 最高已通过 OOC 扫描点 | 105.263 MHz / 9.5 ns；111.111 MHz / 9 ns 失败，未作板上超频验证 |
| 50 MHz 完整板级实现 | LUT/FF=4372/4330，BRAM36 等效=10.5，DSP=0；WNS/WHS=8.568/0.042 ns |
| 实板验证 | 50 MHz，299 帧全部通过；Program Device、CSV/VCD 采集和解析成功 |
| 平均/最大译码周期 | 730.608696 / 990；平均/最大时间 14.612174 / 19.8 us（50 MHz） |
| 信息吞吐率 | 50 MHz 核心最小帧间隔换算 1.435193 Mbit/s；BIST 3 拍开销换算 1.431281 Mbit/s |
| 功耗 | 50 MHz OOC/板级 vectorless 估计 0.126/0.124 W，非板卡电源实测 |

关键路径、测试条件、证据链接、下载产物哈希及后续公平比较规则详见 [V1_BASELINE.md](docs/V1_BASELINE.md)。
本轮不重跑构建或下载，不修改 RTL、模型、测试向量、约束、脚本或已验证架构，不覆盖历史报告；
只更新文档、归档规则并新增冻结核对记录。开始整理时已有的 RTL 注释/格式、笔记和学习实验保留，单列供人工审查。
真实硬件 VCD 加入 Git 忽略例外；大型 build/、DCP、bit、LTX 等仍为可重建的本地产物。
本节为 V1 冻结时的历史记录：当时未开发 V2 或 PS+PL，未自动提交或推送。
V1 随后已由用户冻结；V2 新授权与交付记录见第 14 节。

## 14. V2 作者架构复现交付（2026-12-10）

授权范围为按第 7 节复现 Abbas 作者架构，不开展自主 VLSI 优化。工作分支 `dev/v2-abbas`，基于冻结提交 `81a9a5f9d25c296834e1e2e2a0f4209dd026c9fc`；V1 源码、向量、约束、报告及实板证据保留。

### 14.1 实现与独立验证

- V2a 新增三组真实寄存器窗口、六 Bus 固定 XOR/NOR、二维优先编码和控制器，保持 STRICT_LW 与原冒泡排序器。
- V2b 独立保留源码，在零模式后同时检查全部 31 个单比特，随后递增 LW，按 ABBAS_SCHEDULE 比较。
- V2c 复用 V2b 非流水核心，集成按 Section V-C 划分的五级精确 Bitonic；31 补齐到 32，显式 invalid bit，列和索引共同交换。
- 三份 filelist 分别选择当前核心和排序器，不同时综合多个备用架构。所有结果在 reports/v2、build/v2 和 tb/v2/vectors。
- 17 项 Python 测试、624 组阵列向量、控制器完整序列、各版本 1155 个核心用例、299 帧整机与板级 BIST 自检已实际通过。
- 完整候选 352/363；LW=20 六 Bus 为 9/8/6/5/3/2，HW4 时间步为 14/7/2；最大成功参考查询序号 352/363、耗尽数量和多命中优先均已覆盖。
- LOAD 与 CHECK 分拍是工程约定，核心判决路径无附加流水；逻辑窗口映射和与论文的适配差异见 [V2_REPRODUCTION.md](docs/V2_REPRODUCTION.md)。

| 版本 | 平均 / 最大整机周期 | 累计周期 | 预期失败 | 板级 50 MHz WNS/WHS ns |
|---|---:|---:|---:|---:|
| V2a | 484.561873 / 569 | 144884 | 138 | 7.025/0.038 |
| V2b | 470.672241 / 550 | 140731 | 134 | 7.484/0.053 |
| V2c | 56.826087 / 90 | 16991 | 134 | 3.013/0.050 |

### 14.2 实验、板级准备与停止边界

各版本已执行 50/100 MHz OOC 综合和 opt/place/route，分别记录资源、Setup/Hold、关键路径、估计功耗、周期、延迟及吞吐率。
V2a/b 两种约束通过；V2c 100 MHz routed WNS=-3.397 ns、TNS=-1908.148 ns，50 MHz 通过。失败未通过额外流水或其他 V3 优化修补。
最高已测通过的 OOC 条件为 V2a/b 100 MHz、V2c 50 MHz，未作更细频率扫描或实板超频。功耗为 vectorless 工具估计，吞吐率为固定功能集周期换算。

原 board/ RTL 平台直接复用，板级 XDC 在新 build 中使用副本，ROM 来自各版本独立 Golden。
三个 50 MHz 完整系统均通过 Setup/Hold、零 routing error、bitstream DRC 无 Error 的门限，bit/LTX/DCP 和版本化采集期望配置均已生成。
V2b/c 的预期 decode_fail=134；验收不再引用 V1 固定的 138。采集解析器只有人工夹具单元测试，不能作为硬件验证。

**本轮未 Program Device、未采集 V2 实板数据、未修改设备配置。** 代码与实验交付后停止，等待人工审查和另行授权上板。
未提交、推送或合并至 main，未进入 V3/V4、PS+PL 或其他功能。完整结果和限制见 README、docs/V2_REPRODUCTION.md 与 reports/v2/validation.json。

## 15. V3-General 运行时配置与验证边界

从固定 V3 的 `fe023f6` 派生。原有版本按各自接口和向量继续保留。通用版本独立使用 `rtl/general`、`scripts/general`、`tb/general`、`board/general`、`build/general` 和 `reports/general`。

- `general_decoder` 沿用 Q5、硬判决与 ABBAS_SCHEDULE。空闲时先接收一个配置头，再按原始位序写 n 列 H。每套配置可连续译多帧。复位后须重新配置。统一检查完整码字与失败位，信息维数按 n−rank(H) 计算。
- G4/G19 版本在 `6cc12b4` 保留完整历史，原 805 帧作为回归基准。2026-12-15 在相同分支替换搜索逻辑，不进入 V4。
- 当前 n=2…64、r=1…min(n−1,16)、LW_MAX=1…40、HW_MAX=1…8。`cfg_hw` 为 4 位，测试 ROM 头使用 [21:18]。零模式后仍检查全部单错。重复 H 列在匹配集合内按幅度及原始位置取最小。
- 保留两拍一项的精确 `rank_selector`，多错按剩余重量通用滑动。相邻四个 LW 共用前缀，L4/L8 分别展开 4/8 个末对起点。先遇到较大 LW 的命中须延迟到高优先级候选检查完成。胜者每拍逆置换两个排名。
- 验证包括 26 项 Python 测试、两版各 22 组共 51496 项完整多错比较、定向优先级、877 帧 RTL 和 100 MHz 布线后功能网表。两版 OOC 均通过 50、100、111.111 MHz，125 MHz 未收敛。
- 交付 L8 的 `split_50mhz` 板级工程。BIST 自动载入 31 组配置，仿真 877 帧均符合期望，359 帧预期译码失败。板级 ROM 分离短命令和帧数据，保留原始序列进行独立核对。已生成 BIT/LTX，未上板。设计、实测、复现及限制见 [V3_GENERAL_OPTIMIZATION.md](docs/V3_GENERAL_OPTIMIZATION.md)。
