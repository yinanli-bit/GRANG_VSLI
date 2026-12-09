# V1 实现实验索引

正式 OOC 比较：`ooc_10ns_constrained`、`ooc_20ns`。
独立扫描：`ooc_scan_8ns`、`ooc_scan_9ns`、`ooc_scan_9p5ns`。
最高已测通过点为 9.5 ns；9 ns 和 8 ns 失败。各目录保存实际完整日志和报告，未覆盖原 V1 结果。
`summary.json/csv` 根据这些报告生成；`clock_scan.png` 只画 8–10 ns 的正式独立实验。

`ooc_10ns` 是初始流程检查，综合之后才加入时钟，不用于正式频率比较。
`baseline_snapshot` 保存任务开始时的 V1 报告和 47 个受保护文件的哈希。
`regression_20261209` 保存原四组 V1 自检在新目录中的实际回归结果。
`flow_snapshot` 保存正式 OOC 报告所使用的 Tcl 版本。

最终板级构建：`reports/board/implementation/ax7020_50mhz_ila`，下载文件在对应 `build/board/ax7020_50mhz_ila`。
它复制了源哈希匹配的 `ax7020_50mhz_release` 综合工程，再正确保存独立 debug XDC，完成 ILA、opt/place/route 和 bitgen。
`build_script_used.tcl` 保留本次执行版本；当前脚本另外提供同接口核心的 RTL 文件列表选择。

板级 XDC 的当前字节哈希与构建前 provenance 不同，原记录保持不变。
已从 synthesized_no_ila.dcp 和 routed.dcp 提取 file:1 的原约束，与当前 XDC 逐行核对一致；
引脚、电平、20 ns 时钟及两类 false path 均一致，差异属于文本格式。
提取结果在最终板级报告的 `constraints_from_dcp.xdc`，复核记录见 [validation_platform.json](validation_platform.json)。
`--from-project` 仍严格检查字节哈希；遇到这类格式差异应省略该选项，从源码重新综合。

板级早期诊断目录 `ax7020_50mhz`、`ax7020_50mhz_final`、`ax7020_50mhz_saved`、
`ax7020_50mhz_project`、`ax7020_50mhz_release` 保留了 ILA 保存上下文、约束保存参数等工具失败记录。
只有 `ax7020_50mhz_ila/ready_to_program.json` 表示通过时序/DRC/bitstream 门限。

板级行为仿真最终结果在 `reports/board/simulation/tb_ax7020_filelist`（与此前 reusable 用例相同，显式选择 V1 文件列表），
故障注入结果在 `tb_bist_faults`。更早的 `tb_ax7020` / `tb_ax7020_reset_debug` 是复位等待方式的 TB 诊断，
不应作为最终通过结果。`tb_ax7020_final` / `tb_ax7020_reusable` 也有已通过记录。

Hardware Manager 发现分支实际执行过，目标数量为零；随后用户选择本轮仅交付文件和流程。
没有执行 Program Device，未采集实板 ILA，未宣称实板验证通过。
