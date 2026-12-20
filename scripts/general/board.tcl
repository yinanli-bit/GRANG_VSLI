set root [file normalize [file join [file dirname [info script]] .. ..]]
lassign $argv stage experiment period rtl_filelist
set build [file join $root build general $stage board $experiment]
set reports [file join $root reports general $stage board $experiment]
if {$period != 20 && $period != 10} {error "Expected 20 or 10 ns"}
set doubled [expr {$period == 10}]
set top [expr {$doubled ? "ax7020_l8_100" : "ax7020_general"}]
set tb [expr {$doubled ? "tb_bist_100" : "tb_bist"}]
set_param general.maxThreads 2
create_project general $build -part xc7z020clg400-2
set sources {}
set input [open $rtl_filelist r]
foreach line [split [read $input] \n] {
    if {[string trim $line] ne ""} {lappend sources [file join $root [string trim $line]]}
}
close $input
lappend sources [file join $root board general ax7020_general.sv]
if {$doubled} {lappend sources [file join $root board general ax7020_l8_100.sv]}
set_property include_dirs [list $root] [get_filesets sources_1]
if {!$doubled} {set_property generic "LANES=[string range $stage 1 end]" [get_filesets sources_1]}
add_files -norecurse $sources
foreach mem {control.mem payload.mem} {
    set src [file join $root tb general vectors $mem]
    file copy $src [file join $build $mem]
    add_files -norecurse [file join $build $mem]
}
file copy [file join $root board ax7020.xdc] [file join $build ax7020.xdc]
add_files -fileset constrs_1 [file join $build ax7020.xdc]
set_property top $top [get_filesets sources_1]
add_files -fileset sim_1 [file join $root tb general $tb.sv]
set_property verilog_define "LANES=[string range $stage 1 end]" [get_filesets sim_1]
set_property include_dirs [list $root] [get_filesets sim_1]
set_property top $tb [get_filesets sim_1]
set_property xsim.simulate.runtime all [get_filesets sim_1]
update_compile_order -fileset sources_1
launch_runs synth_1 -jobs 2
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} {error "Board synthesis failed"}
open_run synth_1
report_utilization -file [file join $reports utilization_before_ila.rpt]
report_utilization -hierarchical -file [file join $reports synth_hierarchical.rpt]
write_checkpoint [file join $build synthesized_no_ila.dcp]

# Insert debug only into the board netlist, keeping all decoder RTL unchanged.
create_debug_core u_ila ila
set_property C_DATA_DEPTH 1024 [get_debug_cores u_ila]
set_property C_INPUT_PIPE_STAGES 1 [get_debug_cores u_ila]
# Select the application clock, never the MMCM feedback BUFG.
if {$doubled} {
    set clocks [get_nets -of_objects [get_pins clk100_buf/O]]
    set prefix "bist/"
} else {
    set clocks [get_nets -of_objects [get_pins -of_objects [get_cells -hier -filter {REF_NAME == BUFG}] -filter {REF_PIN_NAME == O}]]
    set prefix ""
}
set app_clk [get_clocks -of_objects $clocks]
if {[llength $app_clk]!=1 || [get_property PERIOD $app_clk]!=$period} {error "Unexpected BIST clock"}
connect_debug_port u_ila/clk $clocks
set probe 0
foreach {bus width} {debug_control 16 debug_counts 45 debug_cycles 80 debug_actual 65 debug_expected 65} {
    if {$probe > 0} {create_debug_port u_ila probe}
    set_property port_width $width [get_debug_ports u_ila/probe$probe]
    set nets {}
    for {set bit 0} {$bit < $width} {incr bit} {
        set net [get_nets -quiet [format {%s%s[%d]} $prefix $bus $bit]]
        if {[llength $net] != 1} {error "Missing debug net $bus bit $bit"}
        lappend nets $net
    }
    connect_debug_port u_ila/probe$probe $nets
    incr probe
}
set_property C_CLK_INPUT_FREQ_HZ [expr {round(1e9/$period)}] [get_debug_cores dbg_hub]
connect_debug_port dbg_hub/clk $clocks
# Save generated debug XDC to a new target file, preserving the board pin XDC.
set debug_xdc [file join $build debug_constraints.xdc]
close [open $debug_xdc w]
add_files -fileset constrs_1 $debug_xdc
set_property USED_IN_SYNTHESIS false [get_files $debug_xdc]
set_property target_constrs_file $debug_xdc [get_filesets constrs_1]
save_constraints -force
write_checkpoint [file join $build debug_configured.dcp]
# opt_design implements the saved debug cores automatically in project context.
opt_design
write_checkpoint [file join $build optimized_ila.dcp]
place_design
write_checkpoint [file join $build placed.dcp]
route_design
write_checkpoint [file join $build routed.dcp]
source [file join $root scripts implementation_reports.tcl]
report_io -file [file join $reports io.rpt]
report_clocks -file [file join $reports clocks.rpt]
report_clock_utilization -file [file join $reports clock_utilization.rpt]
report_cdc -file [file join $reports cdc.rpt]
report_drc -ruledeck bitstream_checks -file [file join $reports bitstream_drc.rpt]
set drc_errors [get_drc_violations -quiet -filter {SEVERITY == Error}]
if {[get_property SLACK $setup] < 0 || [get_property SLACK $hold] < 0} {
    error "Board setup/hold timing failed; no bitstream generated"
}
set input [open [file join $reports route_status.rpt] r]
set route_text [read $input]
close $input
if {![regexp {# of nets with routing errors[. ]*:[ ]*([0-9]+)} $route_text unused route_errors] || $route_errors != 0} {
    error "Board has routing errors; no bitstream generated"
}
if {[llength $drc_errors]} {error "Blocking bitstream DRC: $drc_errors"}
write_debug_probes [file join $build general.ltx]
write_bitstream [file join $build general.bit]
puts "BOARD_BITSTREAM_READY period_ns=$period experiment=$experiment"
close_project
