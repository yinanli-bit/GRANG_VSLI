# V0 / V1 设计记录

## 论文阅读与实现边界

完整阅读项目根目录 DEVELOPMENT.md 和本地 Abbas et al. 2022 论文，
IEEE TVLSI 30(6), pp.681–693，DOI 10.1109/TVLSI.2022.3153605，包含附录证明和参考文献。
原文在 `docs/references/`，受版权限制由 .gitignore 排除，不复制到提交产物。

- Section I–II：GRAND 的合法码字检查利用线性关系 `H*(hard XOR error)^T=0`。
  ORBGRAND 按可靠性排名和 logistic weight 建立候选顺序。本项目使用 Basic ORBGRAND，
  不将截断 LW/HW 搜索或排名近似描述为精确 ML。
- Section III：LW 和分拆大小 P 决定搜索规模；λ 各部分互异且大于零。
  由 `P*a+P*(P-1)/2` 可直接得到最小和界，V1 用此界和 λ₁ 残差构造串行扫描。
- Section IV-A–C、Fig.5–10：阅读并核对三组 syndrome 窗口、HW=2/3 固定连接及 P>3 时间复用。
  图中红色零是禁用连接。此结构属于 V2，本次没有创建该硬件。
- Section IV-D、Fig.11：保留前端硬判决/排序、可替换核心、后端索引映射的模块边界。
  原文在排序后提前检查全部单比特候选；V1 主基准保持 DEVELOPMENT.md 的 STRICT_LW。
  软件提供单独 ABBAS_SCHEDULE，并显式定义同批命中优先级。
- Section V、Table I、Fig.12–14：论文的 n=128、65 nm ASIC、Bitonic/分段排序及吞吐/能耗数据
  有特定工艺和统计条件。本次 n=31 串行 FPGA 核心不与其作绝对面积、时序或功耗对比。
- Section VI 和附录：确认论文总结及 λ 最大值界的推导；本次迭代器不需要运行时除法。

## BCH 与独立参考

GF(2⁵) 的 α 用 `x^5+x^2+1` 定义，α¹…α⁴ 的二进制共轭根乘积给出 0x769。
Python 用多项式长除法编码和生成 H，测试再用 LFSR 递推核对每一列，并验证 H 秩为 10。
全部 HW≤4 非零错误 syndrome 非零，确认至少设计距离 5 的必要性质。
小码型 Hamming(7,4) 对全部 128 个接收字，在两种排序、两种策略下与全体 16 个合法码字的独立选优核对。

Golden 候选由 `itertools.combinations` 枚举后排序，未复用 RTL 的分拆计数器逻辑。
Golden 对每个完整候选码字重新求 syndrome，RTL 用初始 sc 与排序 H 列 XOR，计算结构相互独立。
成功比较针对算法定义的首个合法码字；失败输出按照接口比较硬判决，不将其视作有效码字。

## 数据通路与模块契约

`llr_buffer -> hard_decision -> syndrome_calc -> sorter -> core -> word_generator -> output registers`。
初始 sc 为零时在 CHECK 状态直接输出，排序器不启动。

| 模块 | 接受/消费条件 | 输出有效与保持 |
|---|---|---|
| top | `!busy && start` 的时钟沿 | done 一拍，结果到下一次接受或复位 |
| sorter | `!busy && start` | done 时 ind/H 有效；在下一次加载前保持 |
| iterator | 空闲 start 启动；`valid && ready` 消费 | 背压时 valid/LW/HW/ranks 稳定，结束 done 一拍 |
| core | `!busy && start` | 输入 sc 锁存，sorted_h 由调用者保持；done/fail/mask 到下一次接受或复位 |

所有时序模块均使用同步高有效 reset。排序器数据寄存器不需要复位：只有完成后输出才有效，
每次启动会加载全部幅度、index、H 列；复位只取消控制状态。
top/core 的公共结果寄存器会复位。

LLR 幅度和 H 列以扁平总线连接模块，最低槽位为 rank=1 或原始位置 0。
核心 error_mask 的 bit j 对应 rank=j+1，word_generator 用 `ind[j]` 得到实际翻转位置。
它使用排序掩码和排列，不依赖候选的 HW，因此后续核心无需改变后端格式。

## 串行分拆与控制

迭代器状态为 IDLE/ZERO/SCAN。ZERO 输出 `(LW=0,HW=0,ranks=0)`。
SCAN 按 LW 从 1 到 20，HW 从 1 到 4；λ₂ 最快变化，λ₃、λ₄ 为外层计数。
λ₁=LW−λ₂−λ₃−λ₄（按 HW 使能），仅在 λ₁>λ₂ 且排名合法时 valid。
HW=3/4 的最小和界决定外层推进，扫描过程中允许空拍。
不扫描 2³¹ 个掩码，不使用组合候选 ROM，不在组合逻辑内执行软件式查找。

8 位有符号 residual 覆盖 −93..31；8 位无符号最小和界覆盖最大 `4*31+6=130`。
rank 转 0-based 下标在明确的 5 位减法中完成，避免不必要的 32 位动态索引算术。
for 循环中的 int 仅为静态展开下标/比较控制。

core 状态为 IDLE/LAUNCH/SEARCH。IDLE 清结果并锁存 sc；LAUNCH 对零 sc 直接结束，
否则启动迭代器。SEARCH 消费零模式但不重复计非零查询，随后每个 valid 候选做一次 syndrome 校验。
命中立即结束；iter_done 后才报告失败。core 空闲时同步复位其内部迭代器，清除提前命中遗留状态。
每次查询数是初始零模式 1 加实际非零 check_valid 事件；统计逻辑仅在 TB。

## 周期边界

以顶层接受上升沿为 t=0，非零 syndrome 的首个候选命中路径如下：

| 上升沿 | 动作 |
|---:|---|
| 0 | 锁存 LLR，进入 CHECK |
| 1 | 非零 sc，排序器加载全部数据 |
| 2..466 | 465 次相邻比较 |
| 467 | 顶层观察 sort_done |
| 468 | 核心接受 sc |
| 469 | 核心启动迭代器 |
| 470 | 消费迭代器零模式 |
| 471 | 检查首个非零候选，核心命中 |
| 472 | 顶层寄存结果并输出 done |

零 syndrome 在 t=1 完成。最后候选命中在 t=986 完成；耗尽还需迭代器边界退出和完成握手，t=990 完成。
这些周期已由实际 XSim TB 和导出的 VCD 核对。无背压相邻候选间隔 1..4 拍。
原论文的 time step 与该串行 RTL 的时钟周期不作等同。

## 综合口径与审查

V1 固定源码列表为 scripts/rtl.f；保留该串行目录作为后续对比基线。
本次在 Vivado 2025.1 上使用暂定 `xc7z020clg400-2`、10 ns 时钟进行 OOC 综合。
这里只建立未布局布线的资源/时序参考，不添加 PS7 或板级 I/O 解决系统集成 DRC。
最终实测资源和诊断见 README 和 reports/v1/synthesis；任何负 WNS、未约束 I/O 或 OOC 时钟限制均保留。
当前停在 V0/V1，V2 以及后续所有优化等待用户审查后另行开展。
