`timescale 1ns/1ps
module tb_decoder_core_serial;
    import bch_config_pkg::*;
    `include "tb/vectors/vector_counts.svh"
    logic clk = 0;
    always #5 clk = ~clk;
    logic rst = 1, start = 0;
    logic [R-1:0] sc;
    logic [N*R-1:0] sorted_h;
    wire busy, done, decode_fail;
    wire [N-1:0] error_mask;
    logic [360:0] vectors [0:CORE_COUNT-1];
    string directory;
    integer queries, cycles, maximum_cycles = 0, failed_count = 0;
    logic [N:0] held;
    decoder_core_serial dut (.*);

    initial begin
        if (!$value$plusargs("VECTORS=%s", directory)) directory = "tb/vectors";
        $readmemh({directory,"/core.mem"}, vectors);
        sc = '0;
        sorted_h = '0;
        repeat (2) @(negedge clk);
        rst = 0;
        for (int frame = 0; frame < CORE_COUNT; frame++) begin
            @(negedge clk);
            sorted_h = vectors[frame][309:0];
            sc = vectors[frame][319:310];
            start = 1;
            @(negedge clk);
            start = 0;
            queries = 1; // Initial zero-pattern check.
            cycles = 0;
            while (!done && cycles < 1000) begin
                start = (cycles == 7);
                @(posedge clk);
                if (dut.check_valid) queries++;
                cycles++;
                @(negedge clk);
            end
            start = 0;
            if (!done || busy) $fatal(1, "core timeout frame=%0d", frame);
            if ({decode_fail,error_mask} !== {vectors[frame][320],vectors[frame][351:321]})
                $fatal(1, "core result frame=%0d sc=%h got=%h expected=%h", frame, sc,
                       {decode_fail,error_mask}, {vectors[frame][320],vectors[frame][351:321]});
            if (queries != int'(vectors[frame][360:352]))
                $fatal(1, "core queries frame=%0d got=%0d expected=%0d", frame, queries, vectors[frame][360:352]);
            if (cycles > maximum_cycles) maximum_cycles = cycles;
            failed_count += int'(decode_fail);
            held = {decode_fail,error_mask};
            repeat (2) begin
                @(negedge clk);
                if (done || {decode_fail,error_mask} !== held)
                    $fatal(1, "core result hold/done pulse");
            end
        end
        $display("CORE cases=%0d failed=%0d max_cycles=%0d", CORE_COUNT, failed_count, maximum_cycles);
        $display("PASS tb_decoder_core_serial");
        $finish;
    end
endmodule
