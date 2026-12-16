# AX7020 FPGA course V1.01 pp.34,58-60,103-104. PS7 generates FCLK0.
set_property PACKAGE_PIN N15 [get_ports key_n]
set_property PACKAGE_PIN M14 [get_ports {led_n[0]}]
set_property PACKAGE_PIN M15 [get_ports {led_n[1]}]
set_property PACKAGE_PIN K16 [get_ports {led_n[2]}]
set_property PACKAGE_PIN J16 [get_ports {led_n[3]}]
set_property IOSTANDARD LVCMOS33 [get_ports {key_n led_n[*]}]
set_false_path -from [get_ports key_n] -to [get_pins -hier -regexp {.*sync_reg\[0\]/D}]
set_false_path -to [get_ports {led_n[*]}]
