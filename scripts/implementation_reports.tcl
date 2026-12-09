# Shared report set for the isolated core and complete board system.
report_utilization -file [file join $reports utilization.rpt]
report_utilization -hierarchical -file [file join $reports utilization_hierarchical.rpt]
report_timing_summary -delay_type min_max -report_unconstrained -max_paths 10 -file [file join $reports timing_summary.rpt]
report_timing -delay_type max -max_paths 10 -sort_by slack -file [file join $reports critical_setup.rpt]
report_timing -delay_type min -max_paths 10 -sort_by slack -file [file join $reports critical_hold.rpt]
report_route_status -file [file join $reports route_status.rpt]
report_drc -file [file join $reports drc.rpt]
report_methodology -file [file join $reports methodology.rpt]
check_timing -verbose -file [file join $reports check_timing.rpt]
# Vectorless tool estimate, not measured power. Preserve default activity assumptions.
report_power -file [file join $reports power.rpt]
set setup [get_timing_paths -delay_type max -max_paths 1]
set hold [get_timing_paths -delay_type min -max_paths 1]
set result [open [file join $reports timing_status.txt] w]
puts $result "period_ns=$period"
puts $result "setup_slack_ns=[get_property SLACK $setup]"
puts $result "hold_slack_ns=[get_property SLACK $hold]"
puts $result "setup_start=[get_property STARTPOINT_PIN $setup]"
puts $result "setup_end=[get_property ENDPOINT_PIN $setup]"
puts $result "hold_start=[get_property STARTPOINT_PIN $hold]"
puts $result "hold_end=[get_property ENDPOINT_PIN $hold]"
close $result
