# V1 串行 ORBGRAND 冻结基线

状态：开发验证已完成，冻结资料待人工审查和提交。真实硬件验证完成于 **2026-12-09 22:56:29（UTC+8）**。
本轮仅整理文档、归档规则及核对记录，没有修改译码器、算法、向量、约束、构建脚本或硬件架构。
本文件是后续 VLSI 优化的统一对比基准；不授权开发 V2 或 PS+PL 系统。

## 1. 固定条件与验证状态

| 条件 | V1 基准 |
|---|---|
| 算法 | Basic ORBGRAND，STRICT_LW，串行候选校验 |
| 编码 | BCH(31,21)，R=10，g(x)=0x769，GF 本原多项式 0x25 |
| 量化 | Q=5，FRAC_BITS=3，整数编码 -16..15；正 LLR 判 1，零判 0 |
| 搜索 | LW_MAX=20，HW_MAX=4；352 个候选，包含零模式 |
| 排序 | 精确 `(abs(LLR), original_index)` 升序，顺序冒泡排序 |
| 工具/器件 | Vivado/XSim 2025.1 Build 6140274；xc7z020clg400-2 |
| 实现 | 独立实验目录，默认 opt/place/route 指令，最多两线程 |
| 板级 | ALINX AX7020，PL 单端 50 MHz，U18；约束 20 ns |
| 样本 | 原有 299 帧固定向量；43 帧有向、256 帧固定种子随机，种子 0x202231 |
| 板级平台 | 同步 ROM、BIST、计数器、KEY1 复位、LED、ILA；无 PS/AXI/嵌入式程序 |

独立 Python 同时支持 ABBAS_SCHEDULE，但该策略不属于本表的 V1 RTL 基准。299 帧是功能验证集，不能作为指定 Eb/N0 的 FER/BER 统计。

| 阶段 | 已完成结果与证据 |
|---|---|
| Python Golden | 10 项测试通过；[原结果](../reports/v1/python_tests.txt)、[回归](../reports/board/python_model_regression.txt) |
| RTL 仿真 | 四组原 V1 XSim 自检通过；[回归目录](../reports/v1_impl/regression_20261209) |
| ROM / 板级仿真 | 独立软件重译码 299 条 ROM 记录通过；实际译码器 BIST、复位恢复及故障注入通过；[ROM 核对](../reports/board/rom_check.json)、[BIST](../reports/board/simulation/tb_ax7020_filelist/simulate.txt)、[故障注入](../reports/board/simulation/tb_bist_faults/simulate.txt) |
| 综合 | 原 V1 综合完成，100 MHz Setup 估计未达标；[报告](../reports/v1/synthesis) |
| 布局布线 | 核心 100/50 MHz、9.5 ns 扫描及完整板级 50 MHz 均完成并满足相应 Setup/Hold；见第 2 节 |
| bitstream | 带 ILA 的 ax7020_50mhz_ila 构建成功；[实现日志](../reports/board/implementation/ax7020_50mhz_ila/vivado.txt) |
| Program Device | `PROGRAM_DEVICE_SUCCEEDED device=xc7z020_1`；[真实下载日志](../reports/board/hardware/jtag_20261209_225608/vivado.txt) |
| 真实硬件验证 | 50 MHz，299 帧全部通过，CSV/VCD 和成功状态均已保存；见第 5 节 |

## 2. 综合与布局布线性能

| 实验/阶段 | MHz / ns | LUT | FF | BRAM36 等效 | DSP | WNS / TNS (ns) | WHS / THS (ns) |
|---|---:|---:|---:|---:|---:|---:|---:|
| 原 V1 综合 | 100 / 10 | 2635 | 914 | 0 | 0 | -0.303 / -9.452 | 未报告完整 Hold |
| 核心 OOC 布局布线 | 100 / 10 | 2599 | 914 | 0 | 0 | 0.072 / 0 | 0.156 / 0 |
| 核心 OOC 布局布线 | 50 / 20 | 2597 | 914 | 0 | 0 | 8.443 / 0 | 0.139 / 0 |
| 核心独立扫描，失败 | 125 / 8 | 2633 | 914 | 0 | 0 | -0.731 / -24.348 | 0.115 / 0 |
| 核心独立扫描，失败 | 111.111 / 9 | 2624 | 914 | 0 | 0 | -0.321 / -7.478 | 0.124 / 0 |
| 核心独立扫描，通过 | 105.263 / 9.5 | 2607 | 914 | 0 | 0 | 0.276 / 0 | 0.116 / 0 |
| 完整板级布局布线，含 ROM/BIST/ILA | 50 / 20 | 4372 | 4330 | 10.5 | 0 | 8.568 / 0 | 0.042 / 0 |

对应报告：

- [原综合](../reports/v1/synthesis)、[100 MHz OOC](../reports/v1_impl/ooc_10ns_constrained)、[50 MHz OOC](../reports/v1_impl/ooc_20ns)。
- 独立扫描：[8 ns](../reports/v1_impl/ooc_scan_8ns)、[9 ns](../reports/v1_impl/ooc_scan_9ns)、[9.5 ns](../reports/v1_impl/ooc_scan_9p5ns)。
- [完整板级实现](../reports/board/implementation/ax7020_50mhz_ila)、[报告汇总 JSON](../reports/v1_impl/summary.json)、[CSV](../reports/v1_impl/summary.csv)。

最高已验证的 **OOC 实现频率是 105.263 MHz**，9.0–9.5 ns 未继续细扫，不宣称全局最优 Fmax。
**真实板上验证频率是 50 MHz**，没有在板上验证 100 MHz 或 105.263 MHz。
原综合的负 WNS 是未布局估计，不能与后来通过的 routed 时序混为同一阶段。
100 MHz 布线结果按 `1000/(10-0.072)` 得到约 100.73 MHz 的同布局 Setup 估计，也不替代独立扫描结论。

OOC 时钟采用 `HD.CLK_SRC=BUFGCTRL_X0Y0` 的虚拟父级来源，不分配数据 I/O 引脚和边界延时；结论限于内部寄存器路径。
原有边界延时/PartPin 提示保留。初始 `ooc_10ns` 在综合后才加入时钟，不纳入正式比较。
`study_v1_10ns` 是已有的辅助学习实验，结果没有替换正式基线。

板级资源包括 10 个 RAMB36、1 个 RAMB18 和 ILA/Debug Hub 开销；不能把其资源与孤立核心直接作优化比例比较。
板级 7777 个可布线网络全部完成、routing errors=0、未约束内部端点=0。
[bitstream DRC](../reports/board/implementation/ax7020_50mhz_ila/bitstream_drc.rpt) 无 Error，保留 5 条 Warning：
3 条 Debug Hub PDCN-1569、1 条 RTSTAT-10、1 条 Zynq ZPS7-1，未通过降级检查放行。

## 3. 关键路径与功耗估计

下列名称为实际网表路径；C 是源寄存器时钟引脚，CE/D 是目的使能/数据引脚。

| 实验 | 最差 Setup 路径 | 最差 Hold 路径 |
|---|---|---|
| 原 10 ns 综合 | `u_core/u_iterator/lambda4_reg[4]/C` → `u_core/error_mask_reg[0]/CE` | 原报告无完整 Hold |
| 10 ns OOC routed | `u_core/u_iterator/lambda4_reg[3]/C` → `u_core/error_mask_reg[15]/CE` | `FSM_onehot_state_reg[0]/C` → `decode_fail_reg/D` |
| 20 ns OOC routed | `u_core/u_iterator/lambda4_reg[3]/C` → `u_core/error_mask_reg[17]/CE` | `llr_buffer_reg[109]/C` → `u_sorter/magnitude_reg[21][4]/D` |
| 9.5 ns OOC routed | `u_core/u_iterator/lambda3_reg[3]/C` → `u_core/error_mask_reg[12]/CE` | `u_core/decode_fail_reg/C` → `codeword_out_reg[29]/D` |
| 20 ns 完整板级 routed | `u_decoder/u_core/u_iterator/lambda4_reg[3]/C` → `u_decoder/u_core/error_mask_reg[16]/CE` | `u_bist/total_cycles_reg[13]/C` → `u_bist/total_cycles_reg[16]/D` |

原综合 Setup 数据路径 10.092 ns、14 级逻辑；板级 routed Setup 数据路径 10.922 ns、16 级逻辑，Hold 数据路径 0.410 ns。
数据路径延时不等于 WNS，时序还包括时钟路径、器件要求和不确定度。
具体路径证据：[原综合](../reports/v1/synthesis/timing_synth.rpt)、[板级 Setup](../reports/board/implementation/ax7020_50mhz_ila/critical_setup.rpt)、
[板级 Hold](../reports/board/implementation/ax7020_50mhz_ila/critical_hold.rpt)；OOC 各目录也保存 critical_setup/hold 报告。

| Routed 实验 | 总片上功耗 (W) | 动态 (W) | 静态 (W) |
|---|---:|---:|---:|
| 100 MHz OOC | 0.149 | 0.046 | 0.103 |
| 50 MHz OOC | 0.126 | 0.023 | 0.103 |
| 105.263 MHz OOC | 0.152 | 0.049 | 0.103 |
| 50 MHz 完整板级 | 0.124 | 0.018 | 0.107 |

均为 Vivado vectorless 默认活动估计，未使用真实 SAIF；环境为 25°C、250 LFM、无散热片、typical process，置信度 Medium。
显示值独立舍入，板级动态与静态相加可与总数相差 0.001 W。
板级估计低于裸 OOC 不能说明增加 BIST/ILA 更省电，两个边界的活动传播不同。
原综合未归档同口径功耗，真实上板也未做板卡电源测量。功耗原表见各实验 power.rpt，包括[板级报告](../reports/board/implementation/ax7020_50mhz_ila/power.rpt)。

## 4. 周期、延迟与信息吞吐率

周期定义为译码器接受 start 的上升沿到 done 上升沿的间隔；不把候选数量当作周期数量。

| 指标 | RTL 仿真 | 真实 ILA |
|---|---:|---:|
| 统计帧数 | 299 | 299 |
| 最小 / 最大周期 | 1 / 990 | 未采集逐帧最小值 / 990 |
| 累计周期 | 218452 | 218452 |
| 平均周期 | 730.608696 | 218452/299 = 730.608696 |
| 中位数 / P95 | 892 / 990 | 终态计数不提供分位数 |
| 排序器周期 | 465 | 终态采样未单独观测 |

仿真逐帧数据：[frame_cycles.csv](../reports/v1/tb_orbgrand/frame_cycles.csv)；独立板级 TB 的[逐帧计数](../reports/board/simulation/tb_ax7020_filelist/board_cycles.csv)与原结果逐项一致。

按 K=21 信息位计算，`平均周期 C=218452/299`：

- 核心最早在 done 后一拍接受下一帧，平均帧间隔为 `C+1`，吞吐率 `21*f/(C+1)`。
- BIST 的 ROM/比较握手使平均帧间隔为 `C+3`，吞吐率 `21*f/(C+3)`。

| 条件 | 平均 / 最大译码延迟 (us) | 信息吞吐率 (Mbit/s) | 依据 |
|---|---:|---:|---|
| 100 MHz 核心 | 7.306087 / 9.9 | 2.870387 | 仿真周期 + 通过时序的 OOC 频率，C+1 换算 |
| 105.263 MHz 核心 | 6.940783 / 9.405 | 3.021460 | 仿真周期 + 9.5 ns OOC 扫描，C+1 换算 |
| 50 MHz 核心 | 14.612174 / 19.8 | 1.435193 | 仿真/硬件累计周期，C+1 换算 |
| 50 MHz BIST 系统 | 14.612174 / 19.8 | 1.431281 | 实际 ILA 周期 + 仿真已核对的 C+3 握手换算 |

这些是该固定功能集下的信息吞吐率换算，没有外部数据流吞吐率或整轮墙钟时间测量。
失败的 8/9 ns 扫描不计为可实现吞吐率；均值不代表某个 SNR 的平均性能。

## 5. 真实硬件证据

成功运行目录：[reports/board/hardware/jtag_20261209_225608](../reports/board/hardware/jtag_20261209_225608)。

| 原始文件 | 证据 |
|---|---|
| [vivado.txt](../reports/board/hardware/jtag_20261209_225608/vivado.txt) | 识别 `arm_dap_0 xc7z020_1`、Program Device 成功、设备有 1 个 ILA、22:56:29 触发、上传并导出 CSV/VCD |
| [status.json](../reports/board/hardware/jtag_20261209_225608/status.json) | `programmed=true`、`hardware_verified=true`，包含真实终态统计 |
| [hardware_capture.csv](../reports/board/hardware/jtag_20261209_225608/hardware_capture.csv) | 1024 个终态采样、HEX radix 行、五条调试总线 |
| [hardware_capture.vcd](../reports/board/hardware/jtag_20261209_225608/hardware_capture.vcd) | Vivado 版本/采集时间头和相同五条总线的终态值 |

冻结整理时实际执行只读命令：

```powershell
python scripts/check_hardware_capture.py reports/board/hardware/jtag_20261209_225608/hardware_capture.csv
```

检查结果：`hardware_verified=true`，`terminal_samples=1024`。
此外独立解包 CSV 及 VCD，核对全部终态总线和以下计数一致，复核记录见 [validation.json](../reports/v1_freeze/validation.json)。

| 实际 ILA 字段 | 值 |
|---|---:|
| 最后帧索引 / 完成帧数 | 298 / 299 |
| 通过 / 硬件测试失败 | 299 / 0 |
| 预期译码失败 / 超时 | 138 / 0 |
| 最后帧周期 / 最大周期 | 990 / 990 |
| 累计周期 | 218452 |
| debug_control | 0x670：complete=1、all_passed=1、failure=0、timed_out=0 |
| 最后实际结果 / 期望结果 | 均为 0x15f87b2fc3d995 |

完整 `{decode_fail,message,codeword}` 与 Golden 一致才计为通过，因此 138 帧预期搜索失败不属于硬件测试失败。
1024 个采样都在整轮运行结束后，不能据此声称保存了 299 帧的动态波形。
VCD 只保留变化，终态总线不变使文件仅 772 字节；不能用其时间编号推算整轮运行时间。
本次有真实 CSV/VCD 和日志，证据不是截图替代，也没有由软件夹具生成硬件证据。

原始采集 SHA-256：

```text
hardware_capture.csv  aa61472129e74239a881bb9f3a24368da345b897f2ed885d193f95c175caa59f
hardware_capture.vcd  bd113911fc8342b866a08a62879f5cead1a1027359c025bf054795e8aca62b3b
```

## 6. 板卡连接与调试记录

引脚、电平及教程页码见 [board/README.md](../board/README.md)：U18 为实际 50 MHz，KEY1=N15，LED1..4=M14/M15/K16/J16，LVCMOS33、LED 低有效。

- **J13 保持 SD Card 启动模式**，因亚克力保护板限制未改动；实际 USB-JTAG 下载 PL 和 ILA 调试均成功，不需要切换至 JTAG 启动模式或制作 SD 卡镜像。
- 初次未发现目标的现场原因：SW1 未打开，以及 FT232H 下载器被 Windows 绑定至 Efinix libusbK 驱动。
- 打开 SW1、安装 Vivado Cable Drivers，在设备管理器切换为 **FTDI USB Serial Converter 2.12.36.20** 后解决。
- 21:13–21:46 的失败日志保留；[22:01 探测](../reports/board/hardware/jtag_20261209_220107/vivado.txt)成功，22:56 完成下载及采集。

跳帽、供电及驱动状态来自用户现场调试记录；成功识别和采集另有原始日志支持。本轮未重新连接、下载或改变设备驱动。
本实验为 PL JTAG 易失性配置，没有 PS 软件、AXI/Vitis、SD/Flash 启动镜像或掉电保持验证。

## 7. 构建身份与历史记录

实际下载构建为 `build/board/ax7020_50mhz_ila/`。冻结时本地文件哈希与原 [ready_to_program.json](../reports/board/implementation/ax7020_50mhz_ila/ready_to_program.json) 一致：

```text
ax7020_bist.bit  a5816dff8ce011fe0983bf69ec4db09e1eaedf1f3c5cff64e8946334707d18ad
ax7020_bist.ltx  f697a6a3efb0891f36e42f41a40169aeaa3dfb6b78a8b7344fe395ed269a615a
routed.dcp      7958c7d64a1792beefafebd9806c1781fa70912d5ede6a3423271338ea09ec13
```

该 ready 文件的 false 硬件字段是下载前快照；`user_deferred.json`、14:59 的 `validation_platform.json` 和旧实验索引也是早期历史。
保持这些文件原样，最终硬件状态取第 5 节的 22:56 真实运行，不改写旧报告以制造全程成功的历史。
原实现源文件身份保存在板级 provenance；原始 V1 报告及保护清单保存在 baseline_snapshot。
板级 XDC 曾有文本格式哈希差异，前期已核对综合与 routed DCP 中保存的约束逐行一致，见[历史核对](../reports/v1_impl/validation_platform.json)。

冻结整理起点 HEAD 为 `2fca5e1`。工作区原有五个 RTL 文件的注释/格式改动、`rtl/serial/note.md` 笔记、DEVELOPMENT 补充及学习实验均保留。
去除注释和空白后的 RTL 内容与该 HEAD 一致，HEAD 对应的源哈希与已验证板级构建相符；这属于源码归档检查，不替代原有仿真或硬件验证。
本轮全部既有源文件、向量、约束、脚本和报告的字节保护核对见[冻结记录](../reports/v1_freeze/validation.json)，其中 board/README.md 属于授权更新文档。

## 8. 后续比较及归档规则

后续优化在独立版本/实验名下替换同接口 `orbgrand_top` 或其内部核心，保留本 V1 基准、向量、码型、量化、搜索顺序及板级自检平台。
分别比较核心 OOC 与完整 ROM/BIST/ILA 系统；使用相同器件、工具、约束、实现阶段和指标定义，记录资源、Setup/Hold、周期及估计功耗。
等价优化必须经过独立 Python Golden、自检仿真与真实硬件验证；改变算法顺序或近似运算应另作 FER/BER 比较。
后续任何频率或功耗结果均说明属于时序实现、周期换算还是真实板上测量，不直接与论文 65 nm ASIC 作绝对资源/功耗比较。

Git 保留 RTL/模型、XDC、测试向量、构建脚本、关键性能报告及真实硬件 CSV/VCD/日志/状态文件。
`.gitignore` 对 `reports/board/hardware/**/hardware_capture.vcd` 设置例外，继续忽略大型 build/、DCP、bit、LTX、工具缓存和仿真临时波形。
根目录 `dfx_runtime.txt`、`clockInfo.txt` 为自动生成摘要，忽略但不删除；`.bit/.ltx/.dcp` 的身份由上述哈希记录。

本轮变更为 `.gitignore`、`README.md`、`DEVELOPMENT.md`、`board/README.md`，新增本文件及 `reports/v1_freeze/validation.json`。
已有未提交的 RTL 注释/笔记、真实上板运行目录及 `study_v1_10ns` 不属于本轮新增设计修改，应一并供人工审查。
全仓库 `git diff --check` 发现 `rtl/serial/partition_iterator.sv:144` 一处开始整理时即存在的行尾空白，本轮按不修改 RTL 的要求保留；
本轮文档和归档规则的差异检查通过。Git 对部分文件提示 LF/CRLF 转换，未为消除提示重写源码。
完成资料整理后停止，**不自动 commit/push，不开发 V2，不引入 PS+PL**。
