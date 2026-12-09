`timescale 1ns/1ps
module ax7020_top (
    input  logic sys_clk,
    input  logic reset_n,
    output logic [3:0] led_n
);
    import bch_config_pkg::*;
    import board_config_pkg::*;
    // INIT=0 also guarantees a short synchronous reset immediately after configuration.
    (* ASYNC_REG = "TRUE" *) logic [1:0] reset_pipe = 2'b00;
    always_ff @(posedge sys_clk) reset_pipe <= {reset_pipe[0], reset_n};
    wire rst = !reset_pipe[1];
    wire decoder_start, decoder_rst, decoder_busy, decoder_done, decode_fail;
    wire [N*Q-1:0] llrs;
    wire [N-1:0] codeword;
    wire [K-1:0] message;
    wire running, complete, all_passed, last_match, timed_out;
    wire [FRAME_W-1:0] frame_index;
    wire [COUNT_W-1:0] frame_count, pass_count, fail_count, decode_fail_count, timeout_count;
    wire [CYCLE_W-1:0] cycle_count, last_cycles, max_cycles;
    wire [TOTAL_W-1:0] total_cycles;
    wire [RESULT_W-1:0] last_result, expected_result;

    orbgrand_top u_decoder (
        .clk(sys_clk), .rst(decoder_rst), .start(decoder_start), .llr_in(llrs),
        .busy(decoder_busy), .done(decoder_done), .decode_fail(decode_fail),
        .codeword_out(codeword), .message_out(message)
    );
    orbgrand_bist u_bist (
        .clk(sys_clk), .rst(rst), .decoder_busy(decoder_busy), .decoder_done(decoder_done),
        .decode_fail(decode_fail), .codeword(codeword), .message(message),
        .decoder_start(decoder_start), .decoder_rst(decoder_rst), .llrs(llrs),
        .running(running), .complete(complete), .all_passed(all_passed),
        .last_match(last_match), .timed_out(timed_out), .frame_index(frame_index),
        .frame_count(frame_count), .pass_count(pass_count), .fail_count(fail_count),
        .decode_fail_count(decode_fail_count), .timeout_count(timeout_count),
        .cycle_count(cycle_count), .last_cycles(last_cycles), .max_cycles(max_cycles),
        .total_cycles(total_cycles), .last_result(last_result), .expected_result(expected_result)
    );
    assign led_n = ~{(fail_count != 0), all_passed, complete, running};

    // Only the board build inserts an ILA on these preserved, single-clock buses.
    (* MARK_DEBUG = "TRUE" *) wire [11:0] debug_control =
        {(fail_count != 0), all_passed, complete, running, timed_out, last_match,
         expected_result[RESULT_W-1], decode_fail, decoder_done, decoder_busy, decoder_start, rst};
    (* MARK_DEBUG = "TRUE" *) wire [53:0] debug_counts =
        {timeout_count, decode_fail_count, fail_count, pass_count, frame_count, frame_index};
    (* MARK_DEBUG = "TRUE" *) wire [79:0] debug_cycles =
        {total_cycles, max_cycles, last_cycles, cycle_count};
    (* MARK_DEBUG = "TRUE" *) wire [52:0] debug_actual = last_result;
    (* MARK_DEBUG = "TRUE" *) wire [52:0] debug_expected = expected_result;
endmodule
