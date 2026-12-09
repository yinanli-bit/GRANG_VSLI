# Fresh OOC synthesis and implementation; the original V1 flow is untouched.
set root [file normalize [file join [file dirname [info script]] ..]]
lassign $argv period experiment rtl_filelist
if {$rtl_filelist eq ""} {set rtl_filelist [file join $root scripts rtl.f]}
set build [file join $root build v1_impl $experiment]
set reports [file join $root reports v1_impl $experiment]
create_project v1_ooc $build -part xc7z020clg400-2
set_param general.maxThreads 2
set input [open $rtl_filelist r]
set sources {}
foreach line [split [read $input] \n] {
    if {[string trim $line] ne ""} {lappend sources [file join $root [string trim $line]]}
}
close $input
add_files -norecurse $sources
set_property top orbgrand_top [get_filesets sources_1]
set constraints [open [file join $reports constraints_used.xdc] w]
puts $constraints "create_clock -name clk -period $period \[get_ports clk\]"
puts $constraints {set_property HD.CLK_SRC BUFGCTRL_X0Y0 [get_ports clk]}
close $constraints
add_files -fileset constrs_1 [file join $reports constraints_used.xdc]
# No physical I/O buffers: boundary I/O timing is intentionally not evaluated.
synth_design -top orbgrand_top -part xc7z020clg400-2 -mode out_of_context
write_checkpoint [file join $build synthesized.dcp]
report_utilization -file [file join $reports utilization_synth.rpt]
opt_design
place_design
write_checkpoint [file join $build placed.dcp]
route_design
write_checkpoint [file join $build routed.dcp]
source [file join $root scripts implementation_reports.tcl]
puts "OOC_IMPLEMENTATION_COMPLETE period_ns=$period experiment=$experiment"
close_project
