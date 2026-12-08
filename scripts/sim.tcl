log_wave -r /*
# Top-level protocol trace is small enough to inspect without the GUI.
if {[llength [get_objects -quiet /tb_orbgrand/clk]]} {
    open_vcd protocol.vcd
    log_vcd /tb_orbgrand/clk /tb_orbgrand/rst /tb_orbgrand/start /tb_orbgrand/busy /tb_orbgrand/done /tb_orbgrand/decode_fail /tb_orbgrand/codeword_out
}
run all
if {[llength [get_objects -quiet /tb_orbgrand/clk]]} {close_vcd}
quit
