# probe: only discover hardware. program: bitstream/ILA validation follows below.
lassign $argv mode build reports
open_hw_manager
if {[catch {connect_hw_server -allow_non_jtag} connection]} {
    puts "HARDWARE_BLOCKED connect_hw_server: $connection"
    exit 2
}
set targets [get_hw_targets -quiet]
puts "HARDWARE_TARGETS=$targets"
if {[llength $targets] != 1} {
    puts "HARDWARE_BLOCKED expected one unambiguous JTAG target, found [llength $targets]"
    close_hw_manager
    exit 2
}
current_hw_target [lindex $targets 0]
open_hw_target
set devices [get_hw_devices -quiet -filter {PART =~ "xc7z020*"}]
puts "HARDWARE_DEVICES=[get_hw_devices]"
if {[llength $devices] != 1} {
    puts "HARDWARE_BLOCKED expected exactly one xc7z020 device"
    close_hw_manager
    exit 2
}
set device [lindex $devices 0]
current_hw_device $device
report_property $device
if {$mode eq "probe"} {
    puts "HARDWARE_ACCESSIBLE device=$device"
    close_hw_manager
    exit
}
if {$mode ne "program"} {error "Expected probe or program mode"}
set_property PROGRAM.FILE [file join $build ax7020_bist.bit] $device
set_property PROBES.FILE [file join $build ax7020_bist.ltx] $device
program_hw_devices $device
puts "PROGRAM_DEVICE_SUCCEEDED device=$device"
refresh_hw_device $device
# 299*(2048+3)/50 MHz < 13 ms; allow a full BIST before terminal capture.
after 20
set ilas [get_hw_ilas -of_objects $device]
if {[llength $ilas] != 1} {error "Expected one board ILA after programming"}
set ila [lindex $ilas 0]
run_hw_ila -trigger_now $ila
wait_on_hw_ila -timeout 0.2 $ila
set data [upload_hw_ila_data $ila]
write_hw_ila_data -csv_file [file join $reports hardware_capture.csv] $data
write_hw_ila_data -vcd_file [file join $reports hardware_capture.vcd] $data
puts "HARDWARE_CAPTURE_SAVED"
close_hw_manager
