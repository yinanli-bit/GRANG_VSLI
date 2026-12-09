log_wave -r /tb_ax7020/dut/*
open_vcd board_protocol.vcd
log_vcd /tb_ax7020/sys_clk /tb_ax7020/reset_n /tb_ax7020/dut/rst /tb_ax7020/dut/frame_index /tb_ax7020/dut/frame_count /tb_ax7020/dut/decoder_busy /tb_ax7020/dut/decoder_start /tb_ax7020/dut/complete
run all
close_vcd
quit
