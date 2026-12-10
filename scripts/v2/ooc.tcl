# Same isolated-clock context and default implementation commands as frozen V1.
set root [file normalize [file join [file dirname [info script]] .. ..]]
lassign $argv stage experiment period rtl_filelist
set build [file join $root build v2 $stage ooc $experiment]
set reports [file join $root reports v2 $stage ooc $experiment]
create_project orbgrand_v2 $build -part xc7z020clg400-2
set_param general.maxThreads 2
set input [open $rtl_filelist r]
set sources {}
foreach line [split [read $input] \n] {
    if {[string trim $line] ne ""} {lappend sources [file join $root [string trim $line]]}
}
close $input
add_files -norecurse $sources
set_property top orbgrand_top [get_filesets sources_1]
set xdc [file join $reports constraints_used.xdc]
set output [open $xdc w]
puts $output "create_clock -name clk -period $period \[get_ports clk\]"
puts $output {set_property HD.CLK_SRC BUFGCTRL_X0Y0 [get_ports clk]}
close $output
add_files -fileset constrs_1 $xdc
synth_design -top orbgrand_top -part xc7z020clg400-2 -mode out_of_context
write_checkpoint [file join $build synthesized.dcp]
report_utilization -file [file join $reports utilization_synth.rpt]
report_timing_summary -delay_type min_max -report_unconstrained -check_timing_verbose -file [file join $reports timing_synth.rpt]
opt_design
write_checkpoint [file join $build optimized.dcp]
place_design
write_checkpoint [file join $build placed.dcp]
route_design
write_checkpoint [file join $build routed.dcp]
source [file join $root scripts implementation_reports.tcl]
puts "V2_OOC_COMPLETE stage=$stage period_ns=$period"
close_project
