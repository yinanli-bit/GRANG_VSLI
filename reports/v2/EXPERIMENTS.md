# V2 实验索引

基于冻结提交 `81a9a5f9d25c296834e1e2e2a0f4209dd026c9fc`，工作分支 `dev/v2-abbas`。
V1 文件保护清单为 [v1_protected_sha256.json](v1_protected_sha256.json)，未改写 V1 报告或实板证据。

## 正式功能结果

| 范围 | 实验/日志 |
|---|---|
| Python | [python_tests_final.txt](python_tests_final.txt)：17 项实际通过 |
| 窗口、阵列、二维编码 | [v2a/simulation/array_01](v2a/simulation/array_01)：624 组；Fig.5/6/9 计数一致 |
| V2a 控制器 | [scheduler_02](v2a/simulation/scheduler_02)：100 步完整序列、stop/reset/restart |
| V2b 控制器（V2c 共用） | [scheduler_01](v2b/simulation/scheduler_01)：81 步完整序列 |
| 核心 | 各版本 simulation/core_01：各 1155 例；耗尽与最后候选命中、掩码优先级及协议通过 |
| V2a 整机 | [top_02](v2a/simulation/top_02)：299 帧，STRICT_LW；使用当前顶层文件路径重新编译 |
| V2b 整机 | [top_01](v2b/simulation/top_01)：299 帧，ABBAS_SCHEDULE |
| V2c 排序器 | [sorter_02](v2c/simulation/sorter_02)：299 帧，5 拍、填充与逐级复位；附 sorter_trace.csv |
| V2c 整机 | [top_02](v2c/simulation/top_02)：最终连线层次的 299 帧验证 |
| 板级自检仿真 | V2a/b 的 simulation/board_01、V2c 的 simulation/board_02：299 帧、独立时间戳、自动启动与复位恢复 |
| RTL lint | V2a/b 为 lint_verified.txt，V2c 为 lint_final_02.txt；无 Error，未关闭检查 |

core_trace.csv/core_cycles.csv/frame_cycles.csv/board_cycles.csv 来自实际 XSim TB。
waveforms/ PNG 根据这些原始 CSV 绘制，完整 WDB 保留在 build/v2 对应仿真目录；均不是实板采样。

## 正式物理实验

各版本均有独立的 `ooc/clk10_01`、`ooc/clk20_01` 和 `board/ax7020_50mhz_01`。
每份 filelist 只选一个核心及一个排序器；报告含输入 SHA-256，DCP/bit/LTX 位于对应 build/v2 目录。

- 6 个 OOC 实验均实际完成综合、opt/place/route；V2c 的 10 ns Setup 失败，其余通过相应 Setup/Hold。
- 3 个 20 ns 板级系统均通过时序/路由/bitstream DRC 门限并生成 bit/LTX。
- `ready_to_program.json` 保存实际产物哈希，`capture_expectations.json` 是未来上板所需的预期计数配置。
- 所有 V2 的 programmed/hardware_verified 均为 false；本轮未调用 Hardware Manager 或 Program Device。

综合与 routed 指标分别保存在 [summary.json](summary.json)、[summary.csv](summary.csv)，完整说明见 [V2_REPRODUCTION.md](../../docs/V2_REPRODUCTION.md)。
最终保护、源码对应、真实执行结果及 Git 审查记录见 [validation.json](validation.json)。

## 保留的早期诊断

- `v2a_python.txt` 是最初 PowerShell stderr/Tee 重定向的包装诊断；Python 测试本身显示 OK，标准子进程重跑记录在 `v2a_python_verified.txt` 和最终 17 项日志。
- V2a `scheduler_01` 的 Python 调度期望漏掉小 LW 的基准批次，修正后 `scheduler_02` 通过；未修改 Golden 的 combinations 算法。
- V2a `top_01` 使用早期顶层文件名，重命名以匹配模块名后 `top_02` 和板级仿真重新编译通过。
- V2c `lint_verified.txt` 保留 padding 无效分支越界/数组层次的 lint 诊断；编译期分开 padding、拆开组合层连线后不再报告这些问题。
  `lint_final.txt` 的未命名 generate 提示在最终加标签后消除，最终为 `lint_final_02.txt`。
- V2c `sorter_01`、`top_01`、`board_01` 为早期已通过的功能实验；后续最终层次/波形实验另建目录保存。

所有早期日志保留，不能用这些目录替换上述正式数据。没有由截图或人工夹具生成真实硬件成功记录。
