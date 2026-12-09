`timescale 1ns/1ps
module orbgrand_bist #(
    parameter int TIMEOUT_CYCLES = 2048
) (
    input  logic clk,
    input  logic rst,
    input  logic decoder_busy,
    input  logic decoder_done,
    input  logic decode_fail,
    input  logic [bch_config_pkg::N-1:0] codeword,
    input  logic [bch_config_pkg::K-1:0] message,
    output logic decoder_start,
    output logic decoder_rst,
    output logic [bch_config_pkg::N*bch_config_pkg::Q-1:0] llrs,
    output logic running,
    output logic complete,
    output logic all_passed,
    output logic last_match,
    output logic timed_out,
    output logic [board_config_pkg::FRAME_W-1:0] frame_index,
    output logic [board_config_pkg::COUNT_W-1:0] frame_count,
    output logic [board_config_pkg::COUNT_W-1:0] pass_count,
    output logic [board_config_pkg::COUNT_W-1:0] fail_count,
    output logic [board_config_pkg::COUNT_W-1:0] decode_fail_count,
    output logic [board_config_pkg::COUNT_W-1:0] timeout_count,
    output logic [board_config_pkg::CYCLE_W-1:0] cycle_count,
    output logic [board_config_pkg::CYCLE_W-1:0] last_cycles,
    output logic [board_config_pkg::CYCLE_W-1:0] max_cycles,
    output logic [board_config_pkg::TOTAL_W-1:0] total_cycles,
    output logic [board_config_pkg::RESULT_W-1:0] last_result,
    output logic [board_config_pkg::RESULT_W-1:0] expected_result
);
    import bch_config_pkg::*;
    import board_config_pkg::*;
    typedef enum logic [1:0] {READ_ROM, LAUNCH, WAIT_DONE, FINISHED} state_t;
    state_t state;
    wire result_matches = ({decode_fail, message, codeword} == expected_result);
    vector_rom u_rom (.clk(clk), .address(frame_index), .llrs(llrs), .expected_result(expected_result));
    assign decoder_start = (state == LAUNCH) && !decoder_busy;
    assign decoder_rst = rst || timed_out;
    assign complete = (state == FINISHED);
    assign running = !rst && !complete;
    assign all_passed = complete && (frame_count == COUNT_W'(FRAME_COUNT)) && (fail_count == 0);

    always_ff @(posedge clk) begin
        if (rst) begin
            state <= READ_ROM;
            frame_index <= '0;
            frame_count <= '0;
            pass_count <= '0;
            fail_count <= '0;
            decode_fail_count <= '0;
            timeout_count <= '0;
            cycle_count <= '0;
            last_cycles <= '0;
            max_cycles <= '0;
            total_cycles <= '0;
            last_result <= '0;
            last_match <= 1'b0;
            timed_out <= 1'b0;
        end else begin
            case (state)
                READ_ROM: state <= LAUNCH;
                LAUNCH: if (!decoder_busy) begin
                    cycle_count <= '0;
                    state <= WAIT_DONE;
                end
                WAIT_DONE: begin
                    // done is registered by the decoder one edge before observation.
                    // At this edge cycle_count equals the actual start-to-done latency.
                    if (decoder_done) begin
                        last_result <= {decode_fail, message, codeword};
                        last_match <= result_matches;
                        frame_count <= frame_count + 1'b1;
                        if (result_matches) pass_count <= pass_count + 1'b1;
                        else fail_count <= fail_count + 1'b1;
                        if (decode_fail) decode_fail_count <= decode_fail_count + 1'b1;
                        last_cycles <= cycle_count;
                        total_cycles <= total_cycles + TOTAL_W'(cycle_count);
                        if (cycle_count > max_cycles) max_cycles <= cycle_count;
                        if (frame_index == FRAME_W'(FRAME_COUNT-1)) begin
                            state <= FINISHED;
                        end else begin
                            frame_index <= frame_index + 1'b1;
                            state <= READ_ROM;
                        end
                    end else if (cycle_count == CYCLE_W'(TIMEOUT_CYCLES)) begin
                        // A missing completion is a test failure: stop and reset DUT.
                        timed_out <= 1'b1;
                        timeout_count <= timeout_count + 1'b1;
                        fail_count <= fail_count + 1'b1;
                        frame_count <= frame_count + 1'b1;
                        last_match <= 1'b0;
                        last_cycles <= cycle_count;
                        total_cycles <= total_cycles + TOTAL_W'(cycle_count);
                        if (cycle_count > max_cycles) max_cycles <= cycle_count;
                        state <= FINISHED;
                    end else begin
                        cycle_count <= cycle_count + 1'b1;
                    end
                end
                default: ;
            endcase
        end
    end
endmodule
