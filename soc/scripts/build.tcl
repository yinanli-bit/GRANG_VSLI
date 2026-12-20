# Vivado 2025.1 project flow. No device or cable operations.
set root [file normalize [file join [file dirname [info script]] ../..]]
lassign $argv variant mhz
if {$variant ni {plain ila}} {error "select plain or ila"}
if {$mhz ni {50 100}} {error "specify FCLK0 MHz (50 or 100)"}
set hz [expr {$mhz*1000000}]
set period [format %.3f [expr {1000.0/$mhz}]]
set build [file join $root build soc ${variant}_${mhz}mhz]
set reports [file join $root reports soc ${variant}_${mhz}mhz]
file mkdir $reports
set_param general.maxThreads 2
create_project soc $build -part xc7z020clg400-2
set f [open $root/build/l8_frozen/rtl.f]
while {[gets $f file] >= 0} {if {$file ne ""} {add_files -norecurse $root/$file}}
close $f
add_files -norecurse [list $root/soc/rtl/orb_regs.sv $root/soc/rtl/orb_axi.v]
update_compile_order -fileset sources_1
create_bd_design system

# ALINX AX7020_2023.1 course_s2_vitis/01_ps_hello, ps_config.tcl.
# Manual pp.21-25. Vivado derives the DDR aperture from density and width.
set ps [create_bd_cell -type ip -vlnv xilinx.com:ip:processing_system7:* ps7]
set_property -dict [list \
    CONFIG.PCW_CRYSTAL_PERIPHERAL_FREQMHZ {33.333333} \
    CONFIG.PCW_APU_PERIPHERAL_FREQMHZ {666.666666} \
    CONFIG.PCW_PRESET_BANK0_VOLTAGE {LVCMOS 3.3V} \
    CONFIG.PCW_PRESET_BANK1_VOLTAGE {LVCMOS 1.8V} \
    CONFIG.PCW_UIPARAM_DDR_ENABLE {1} \
    CONFIG.PCW_UIPARAM_DDR_PARTNO {MT41J256M16 RE-125} \
    CONFIG.PCW_UIPARAM_DDR_BUS_WIDTH {32 Bit} \
    CONFIG.PCW_UIPARAM_DDR_FREQ_MHZ {533.333333} \
    CONFIG.PCW_UART1_PERIPHERAL_ENABLE {1} \
    CONFIG.PCW_UART1_UART1_IO {MIO 48 .. 49} \
    CONFIG.PCW_UART1_BAUD_RATE {115200} \
    CONFIG.PCW_UART_PERIPHERAL_FREQMHZ {100} \
    CONFIG.PCW_USE_M_AXI_GP0 {1} \
    CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ $mhz] $ps
apply_bd_automation -rule xilinx.com:bd_rule:processing_system7 -config \
    {make_external "FIXED_IO, DDR" apply_board_preset "0" Master "Disable" Slave "Disable"} $ps
set bridge [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:* bridge]
set_property -dict [list CONFIG.NUM_SI 1 CONFIG.NUM_MI 1] $bridge
set reset [create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:* reset]
create_bd_cell -type module -reference orb_axi orb
set_property CONFIG.DEBOUNCE [expr {$hz/50}] [get_bd_cells orb]
connect_bd_intf_net [get_bd_intf_pins ps7/M_AXI_GP0] [get_bd_intf_pins bridge/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins bridge/M00_AXI] [get_bd_intf_pins orb/S_AXI]
connect_bd_net [get_bd_pins ps7/FCLK_RESET0_N] [get_bd_pins reset/ext_reset_in]
connect_bd_net [get_bd_pins reset/peripheral_aresetn] [get_bd_pins bridge/aresetn] [get_bd_pins orb/aresetn]
set clk [get_bd_pins ps7/FCLK_CLK0]
foreach pin {ps7/M_AXI_GP0_ACLK reset/slowest_sync_clk bridge/aclk orb/aclk} {
    connect_bd_net $clk [get_bd_pins $pin]
}
connect_bd_net [create_bd_port -dir I key_n] [get_bd_pins orb/key_n]
connect_bd_net [create_bd_port -dir O -from 3 -to 0 led_n] [get_bd_pins orb/led_n]
if {$variant eq "ila"} {
    set ila [create_bd_cell -type ip -vlnv xilinx.com:ip:ila:* analyzer]
    set_property -dict [list CONFIG.C_NUM_OF_PROBES 1 CONFIG.C_PROBE0_WIDTH 128 \
        CONFIG.C_DATA_DEPTH 1024 CONFIG.C_INPUT_PIPE_STAGES 1] $ila
    connect_bd_net $clk [get_bd_pins analyzer/clk]
    connect_bd_net [get_bd_pins orb/trace_bus] [get_bd_pins analyzer/probe0]
}
assign_bd_address -offset 0x43C00000 -range 64K -target_address_space [get_bd_addr_spaces ps7/Data] [get_bd_addr_segs orb/S_AXI/*]
validate_bd_design
if {[get_property CONFIG.C_EXT_RESET_HIGH $reset] != 0} {error "Expected active-low FCLK reset"}
if {[get_property CONFIG.PCW_ACT_FPGA0_PERIPHERAL_FREQMHZ $ps] != $mhz} {error "FCLK0 mismatch"}
set log [open $reports/clock_config.txt w]
puts $log "DEBOUNCE=[get_property CONFIG.DEBOUNCE [get_bd_cells orb]]"
puts $log "C_EXT_RESET_HIGH=[get_property CONFIG.C_EXT_RESET_HIGH $reset]"
set pins {ps7/FCLK_CLK0 ps7/M_AXI_GP0_ACLK reset/slowest_sync_clk bridge/aclk orb/aclk}
if {$variant eq "ila"} {lappend pins analyzer/clk}
foreach pin $pins {
    set freq [get_property CONFIG.FREQ_HZ [get_bd_pins $pin]]
    puts $log "$pin=$freq"
    if {$freq != $hz} {error "Clock propagation mismatch on $pin: $freq"}
}
close $log
save_bd_design
report_property -all $ps -file $reports/ps7.txt
report_property -all [get_bd_addr_segs ps7/Data/*orb*] -file $reports/address.txt
set bd [get_files system.bd]
set_property synth_checkpoint_mode None $bd
generate_target all $bd
add_files -norecurse [make_wrapper -files $bd -top]
set_property top system_wrapper [current_fileset]
add_files -fileset constrs_1 $root/soc/ax7020.xdc
update_compile_order -fileset sources_1

proc build_run {name args} {
    launch_runs $name -jobs 2 {*}$args
    wait_on_run $name
    if {[get_property PROGRESS [get_runs $name]] ne "100%"} {error "$name incomplete"}
    open_run $name
}
build_run synth_1
report_utilization -file $reports/synth.rpt
report_utilization -hierarchical -file $reports/synth_hierarchical.rpt
close_design
build_run impl_1 -to_step write_bitstream
source $root/scripts/implementation_reports.tcl
report_clock_utilization -file $reports/clock_utilization.rpt
report_clocks -file $reports/clocks.rpt
write_checkpoint -force $build/routed.dcp
if {[get_property SLACK $setup] < 0 || [get_property SLACK $hold] < 0} {error "Timing failed"}
if {[llength [get_drc_violations -quiet -filter {SEVERITY == Error}]]} {error "DRC failed"}
file copy -force [get_property DIRECTORY [get_runs impl_1]]/system_wrapper.bit $build/soc.bit
if {$variant eq "ila"} {write_debug_probes -force $build/soc.ltx}
write_hw_platform -fixed -include_bit -force -file $build/soc.xsa
puts "PASS hardware export $variant"
