set root [file normalize [file join [file dirname [info script]] ..]]
set part [lindex $argv 0]
set build [file join $root build vivado_v1]
set reports [file join $root reports v1 synthesis]
file mkdir $reports
create_project -force orbgrand_v1 $build -part $part
set_property target_language Verilog [current_project]
set stream [open [file join $root scripts rtl.f] r]
set sources {}
foreach line [split [read $stream] \n] {
    set line [string trim $line]
    if {$line ne ""} {lappend sources [file join $root $line]}
}
close $stream
add_files -norecurse $sources
set_property top orbgrand_top [get_filesets sources_1]
add_files -fileset sim_1 -norecurse [glob [file join $root tb *.sv]]
set_property top tb_orbgrand [get_filesets sim_1]
set_property include_dirs [list $root] [get_filesets sim_1]
set_property xsim.simulate.runtime all [get_filesets sim_1]
set_property xsim.simulate.log_all_signals true [get_filesets sim_1]
set_property -dict [list xsim.simulate.xsim.more_options "-testplusarg \"VECTORS=$root/tb/vectors\""] [get_filesets sim_1]
add_files -fileset constrs_1 -norecurse [file join $root constraints baseline.xdc]
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1

# Also exercise the project-mode behavioral file set used when opening the XPR.
launch_simulation -simset sim_1 -mode behavioral
close_sim
set simlog [open [file join $build orbgrand_v1.sim sim_1 behav xsim simulate.log] r]
set simtext [read $simlog]
close $simlog
if {![string match {*PASS tb_orbgrand*} $simtext] || [string match {*Fatal:*} $simtext]} {
    error "Project-mode behavioral simulation did not pass"
}
set stream [open [file join $reports behavioral.txt] w]
puts $stream $simtext
close $stream

# OOC avoids treating the whole-frame experimental interface as physical board I/O.
synth_design -top orbgrand_top -part $part -mode out_of_context
report_utilization -hierarchical -file [file join $reports utilization.rpt]
report_timing_summary -delay_type max -report_unconstrained -max_paths 10 -file [file join $reports timing_synth.rpt]
check_timing -verbose -file [file join $reports check_timing.rpt]
report_drc -file [file join $reports drc_synth.rpt]
write_checkpoint -force [file join $build orbgrand_v1_synth.dcp]
puts "BASELINE_SYNTH_PASS part=$part clock_period_ns=10.000 (synthesis only)"
close_project
