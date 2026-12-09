`timescale 1ns/1ps
module tb_bist_faults;
    import bch_config_pkg::*;
    import board_config_pkg::*;
    logic clk = 0;
    always #10 clk = ~clk;
    logic rst = 1, hang_decoder = 0;
    logic decoder_busy = 0, decoder_done = 0, decode_fail = 0;
    logic [N-1:0] codeword = 0;
    logic [K-1:0] message = 0;
    wire decoder_start, decoder_rst;
    wire [N*Q-1:0] llrs;
    wire running, complete, all_passed, last_match, timed_out;
    wire [FRAME_W-1:0] frame_index;
    wire [COUNT_W-1:0] frame_count, pass_count, fail_count, decode_fail_count, timeout_count;
    wire [CYCLE_W-1:0] cycle_count, last_cycles, max_cycles;
    wire [TOTAL_W-1:0] total_cycles;
    wire [RESULT_W-1:0] last_result, expected_result;
    orbgrand_bist #(.TIMEOUT_CYCLES(4)) dut (.*);

    // The real decoder is verified in tb_ax7020. This fixture tests the checker:
    // corrupt a word, corrupt decode_fail, or deliberately never complete.
    always_ff @(posedge clk) begin
        if (decoder_rst) begin
            decoder_busy <= 0;
            decoder_done <= 0;
            decode_fail <= 0;
            codeword <= 0;
            message <= 0;
        end else begin
            decoder_done <= 0;
            if (decoder_start && !decoder_busy) begin
                decoder_busy <= 1;
            end else if (decoder_busy && !hang_decoder) begin
                decoder_busy <= 0;
                decoder_done <= 1;
                codeword <= expected_result[30:0] ^ N'(frame_index == 0);
                message <= expected_result[51:31];
                decode_fail <= expected_result[52] ^ (frame_index == 1);
            end
        end
    end
    initial begin
        repeat (3) @(negedge clk);
        rst = 0;
        wait (complete);
        @(negedge clk);
        if (all_passed || frame_count != COUNT_W'(FRAME_COUNT) || fail_count != 2 ||
            pass_count != COUNT_W'(FRAME_COUNT-2) || timeout_count != 0)
            $fatal(1, "word/decode_fail mismatch injection was not detected");
        $display("FAULT_INJECTION mismatch_failures=%0d", fail_count);
        rst = 1;
        hang_decoder = 1;
        repeat (3) @(negedge clk);
        rst = 0;
        wait (complete);
        @(negedge clk);
        if (all_passed || frame_count != 1 || pass_count != 0 || fail_count != 1 ||
            timeout_count != 1 || !timed_out || !decoder_rst || last_cycles != 4)
            $fatal(1, "timeout injection was not detected");
        $display("FAULT_INJECTION timeout_failures=%0d", timeout_count);
        $display("PASS tb_bist_faults");
        $finish;
    end
    initial begin
        #100000;
        $fatal(1, "fault test timeout");
    end
endmodule
