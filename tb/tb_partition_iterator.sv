`timescale 1ns/1ps
module tb_partition_iterator;
    import bch_config_pkg::*;
    `include "tb/vectors/vector_counts.svh"
    logic clk = 0;
    always #5 clk = ~clk;
    logic rst = 1, start = 0, ready = 0;
    wire busy, done, valid;
    wire [LW_W-1:0] lw;
    wire [HW_W-1:0] hw;
    wire [HW_MAX*RANK_W-1:0] ranks;
    logic [27:0] expected [0:PARTITION_COUNT-1];
    string directory;
    integer count, cycles, last_cycle, gap_min, gap_max;
    logic [27:0] held;
    logic was_stalled;
    partition_iterator dut (.*);

    task automatic run_sequence(input bit stalls);
        @(negedge clk);
        start = 1;
        ready = 1;
        @(negedge clk);
        start = 0;
        count = 0;
        cycles = 0;
        last_cycle = -1;
        gap_min = 100000;
        gap_max = 0;
        was_stalled = 0;
        while (!done && cycles < 5000) begin
            ready = !stalls || ((cycles % 7) != 2 && (cycles % 7) != 3);
            @(posedge clk);
            if (was_stalled && (!valid || {lw, hw, ranks} !== held))
                $fatal(1, "iterator changed a stalled candidate");
            was_stalled = valid && !ready;
            held = {lw, hw, ranks};
            if (valid && ready) begin
                if (count >= PARTITION_COUNT || {lw, hw, ranks} !== expected[count])
                    $fatal(1, "partition %0d got %h expected %h", count, {lw,hw,ranks}, expected[count]);
                if (last_cycle >= 0) begin
                    if (cycles-last_cycle < gap_min) gap_min = cycles-last_cycle;
                    if (cycles-last_cycle > gap_max) gap_max = cycles-last_cycle;
                end
                last_cycle = cycles;
                count++;
            end
            cycles++;
            @(negedge clk);
        end
        if (!done || busy || count != PARTITION_COUNT)
            $fatal(1, "iterator termination count=%0d cycles=%0d", count, cycles);
        $display("ITERATOR stalls=%0d candidates=%0d cycles=%0d gap_min=%0d gap_max=%0d",
                 stalls, count, cycles, gap_min, gap_max);
        @(negedge clk);
        if (done) $fatal(1, "done is not a pulse");
    endtask

    initial begin
        if (!$value$plusargs("VECTORS=%s", directory)) directory = "tb/vectors";
        $readmemh({directory,"/partitions.mem"}, expected);
        repeat (2) @(negedge clk);
        rst = 0;
        run_sequence(0);
        run_sequence(1);
        // Synchronous reset cancels an in-flight enumeration.
        start = 1;
        repeat (8) @(negedge clk);
        rst = 1;
        start = 0;
        @(negedge clk);
        if (busy || valid || done) $fatal(1, "reset failed");
        rst = 0;
        run_sequence(0);
        $display("PASS tb_partition_iterator");
        $finish;
    end
endmodule
