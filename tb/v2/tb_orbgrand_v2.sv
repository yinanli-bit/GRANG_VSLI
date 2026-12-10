`timescale 1ns/1ps
module tb_orbgrand_v2;
    import bch_config_pkg::*;
    `include "tb/vectors/vector_counts.svh"
    logic clk = 0;
    always #5 clk = ~clk;
    logic rst = 1, start = 0;
    logic [N*Q-1:0] llr_in = '0;
    wire busy, done, decode_fail;
    wire [N-1:0] codeword_out;
    wire [K-1:0] message_out;
    logic [N*Q-1:0] inputs [0:FRAME_COUNT-1];
    logic [92:0] expected [0:FRAME_COUNT-1];
    logic [505:0] frontend [0:FRAME_COUNT-1];
    integer latencies [0:FRAME_COUNT-1];
    integer queries, cycles, sort_starts, singles, exhausted_frame;
    integer total_cycles = 0, min_cycles = 100000, max_cycles = 0;
    integer failed_count = 0, quick_count = 0, statistics_file;
    integer temp;
    string directory;
    logic [N+K:0] held;
    orbgrand_top dut (.*);

    // Output membership check is independent of syndrome_calc's XOR of H columns.
    function automatic logic [R-1:0] polynomial_remainder(input logic [N-1:0] word);
        logic [N-1:0] value;
        value = word;
        for (int i = N-1; i >= R; i--)
            if (value[i]) value = value ^ (N'(11'h769) << (i-R));
        return value[R-1:0];
    endfunction

    task automatic run_frame(input integer frame, input bit collect);
        @(negedge clk);
        llr_in = inputs[frame];
        start = 1;
        @(negedge clk);
        start = 0;
        queries = 0;
        cycles = 0;
        sort_starts = 0;
        if (!busy || done) $fatal(1, "frame was not accepted");
        while (!done && cycles < 1200) begin
            // Try to overwrite the frame during both sorting and searching.
            llr_in = ~inputs[(frame+1) % FRAME_COUNT];
            start = (cycles == 3 || dut.core_start || dut.u_core.check_batch);
            @(posedge clk);
            if (dut.u_core.check_zero) queries++;
            if (dut.u_core.check_single) queries += singles;
            if (dut.u_core.check_batch) queries += $countones(dut.u_core.lane_valid);
            if (dut.sort_start) sort_starts++;
            cycles++;
            @(negedge clk);
        end
        start = 0;
        if (!done || busy) $fatal(1, "top timeout frame=%0d cycles=%0d", frame, cycles);
        if ({decode_fail,message_out,codeword_out} !== expected[frame][52:0])
            $fatal(1, "top result frame=%0d got=%h expected=%h", frame,
                   {decode_fail,message_out,codeword_out}, expected[frame][52:0]);
        if (frontend[frame][40:31] == 0) queries = 1;
        if (queries < int'(expected[frame][61:53]))
            $fatal(1, "top queries frame=%0d got=%0d expected=%0d", frame, queries, expected[frame][61:53]);
        if (frontend[frame][40:31] != 0 && dut.u_core.error_mask !== expected[frame][92:62])
            $fatal(1,"rank-mask priority differs from Golden");
        if (!decode_fail && polynomial_remainder(codeword_out) != '0)
            $fatal(1, "successful word is not a codeword");
        if (frontend[frame][40:31] == '0) begin
            if (cycles != 1 || sort_starts != 0) $fatal(1, "zero syndrome did not bypass sorter");
        end else if (sort_starts != 1) begin
            $fatal(1, "nonzero syndrome sorter start count");
        end
        if (collect) begin
            total_cycles += cycles;
            latencies[frame] = cycles;
            if (cycles < min_cycles) min_cycles = cycles;
            if (cycles > max_cycles) max_cycles = cycles;
            failed_count += int'(decode_fail);
            quick_count += int'(cycles == 1);
            $fdisplay(statistics_file,"%0d,%0d,%0d,%0d,%0d",frame,cycles,queries,expected[frame][61:53],decode_fail);
        end
        held = {decode_fail,message_out,codeword_out};
        // Idle cycles retain the result while external LLRs continue to change.
        repeat (2) begin
            @(negedge clk);
            llr_in = ~llr_in;
            if (busy || done || {decode_fail,message_out,codeword_out} !== held)
                $fatal(1, "top idle result hold/done pulse");
        end
    endtask

    task automatic reset_during_frame(input integer wait_cycles);
        @(negedge clk);
        llr_in = inputs[exhausted_frame];
        start = 1;
        @(negedge clk);
        start = 0;
        repeat (wait_cycles) @(negedge clk);
        if (!busy) $fatal(1, "reset test did not reach active frame");
        rst = 1;
        @(negedge clk);
        if (busy || done || decode_fail || codeword_out != '0 || message_out != '0)
            $fatal(1, "synchronous reset failed");
        rst = 0;
        // Recovery must start a fresh iterator and must not report a stale result.
        run_frame(LAST_HIT_FRAME, 0);
    endtask

    initial begin
        if (!$value$plusargs("VECTORS=%s", directory)) directory = "tb/v2/vectors/v2a";
        $readmemh({directory,"/llrs.mem"}, inputs);
        $readmemh({directory,"/expected.mem"}, expected);
        $readmemh({directory,"/frontend.mem"}, frontend);
        singles = $test$plusargs("ALL_SINGLES") ? N : 1;
        exhausted_frame = 0;
        for (int i=0;i<FRAME_COUNT;i++) if (expected[i][52]) exhausted_frame=i;
        statistics_file = $fopen("frame_cycles.csv","w");
        if (!statistics_file) $fatal(1, "cannot open cycle report");
        $fdisplay(statistics_file,"frame,cycles,physical_checks,reference_queries,failed");
        repeat (2) @(negedge clk);
        rst = 0;
        for (int frame = 0; frame < FRAME_COUNT; frame++) run_frame(frame, 1);
        $fclose(statistics_file);
        // Reset during the front end and near the end of an exhausted parallel search.
        reset_during_frame(10);
        reset_during_frame(latencies[exhausted_frame]-12);
        // No intervening idle clock: start held high accepts the next frame only
        // after done. Both zero-syndrome frames must still have a one-cycle pulse.
        @(negedge clk);
        llr_in = inputs[0];
        start = 1;
        @(negedge clk);
        if (!busy || done) $fatal(1, "continuous start first acceptance");
        @(negedge clk);
        if (busy || !done) $fatal(1, "continuous start first completion");
        llr_in = inputs[1];
        @(negedge clk);
        if (!busy || done) $fatal(1, "continuous start second acceptance");
        start = 0;
        @(negedge clk);
        if (busy || !done || codeword_out !== expected[1][30:0])
            $fatal(1, "consecutive frame completion");
        for (int i = 0; i < FRAME_COUNT; i++)
            for (int j = i+1; j < FRAME_COUNT; j++)
                if (latencies[j] < latencies[i]) begin
                    temp = latencies[i]; latencies[i] = latencies[j]; latencies[j] = temp;
                end
        $display("TOP frames=%0d failed=%0d fast=%0d min=%0d max=%0d mean=%0f p50=%0d p95=%0d",
                 FRAME_COUNT, failed_count, quick_count, min_cycles, max_cycles,
                 real'(total_cycles)/FRAME_COUNT,latencies[FRAME_COUNT/2],latencies[(FRAME_COUNT*95)/100]);
        $display("PASS tb_orbgrand_v2");
        $finish;
    end
endmodule
