# ALINX AX7020 tutorial V1.01: PDF pp.36-37 (50 MHz oscillator and U18).
set_property PACKAGE_PIN U18 [get_ports sys_clk]
create_clock -period 20.000 -name pl_clk [get_ports sys_clk]
# PDF pp.59-60: PL KEY1, external pull-up, pressed=0.
set_property PACKAGE_PIN N15 [get_ports reset_n]
# PDF pp.58-59: PL LEDs, sink current when output=0.
set_property PACKAGE_PIN M14 [get_ports {led_n[0]}]
set_property PACKAGE_PIN M15 [get_ports {led_n[1]}]
set_property PACKAGE_PIN K16 [get_ports {led_n[2]}]
set_property PACKAGE_PIN J16 [get_ports {led_n[3]}]
# PDF p.34 (PL bank supply), pp.103-104 (LVCMOS33).
set_property IOSTANDARD LVCMOS33 [get_ports {sys_clk reset_n {led_n[*]}}]
# Asynchronous button crosses only into the first synchronizer stage.
set_false_path -from [get_ports reset_n] -to [get_pins -hier -regexp {.*reset_pipe_reg\[0\]/D}]
# LEDs have no external synchronous receiver; no invented output timing budget.
set_false_path -to [get_ports {led_n[*]}]

