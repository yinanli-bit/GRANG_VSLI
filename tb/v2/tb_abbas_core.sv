`timescale 1ns/1ps
module tb_abbas_core;
    import bch_config_pkg::*;
    import abbas_config_pkg::*;
    `include "tb/vectors/vector_counts.svh"
    logic clk=0;
    always #5 clk=~clk;
    logic rst=1,start=0;
    logic [R-1:0] sc;
    logic [N*R-1:0] sorted_h;
    wire busy,done,decode_fail;
    wire [N-1:0] error_mask;
    logic [360:0] vectors [0:CORE_COUNT-1];
    logic [N:0] held;
    integer cycles,physical_checks,singles,limit_checks;
    integer max_cycles=0,max_parallel=0,failed_count=0,trace_file,stats_file;
    string directory;
    decoder_core_abbas dut (.*);
    initial begin
        if (!$value$plusargs("VECTORS=%s",directory)) directory="tb/v2/vectors/v2a";
        singles=$test$plusargs("ALL_SINGLES") ? N : 1;
        limit_checks=(singles==N) ? 363 : 352;
        $readmemh({directory,"/core.mem"},vectors);
        trace_file=$fopen("core_trace.csv","w");
        $fdisplay(trace_file,"cycle,check_zero,check_single,load,check_batch,lw,fold,valid_lanes,hit_lanes");
        stats_file=$fopen("core_cycles.csv","w");
        $fdisplay(stats_file,"case,cycles,physical_checks,reference_queries,failed");
        sc='0; sorted_h='0;
        repeat (2) @(negedge clk);
        rst=0;
        for (int frame=0;frame<CORE_COUNT;frame++) begin
            sorted_h=vectors[frame][309:0]; sc=vectors[frame][319:310]; start=1;
            @(negedge clk);
            start=0;cycles=0;physical_checks=0;
            while (!done && cycles<1000) begin
                start=(cycles==7);
                @(posedge clk);
                if (dut.check_zero) physical_checks++;
                if (dut.check_single) physical_checks+=singles;
                if (dut.check_batch) begin
                    physical_checks+=$countones(dut.lane_valid);
                    if ($countones(dut.lane_valid)>max_parallel) max_parallel=$countones(dut.lane_valid);
                end
                if (frame==CORE_COUNT-3)
                    $fdisplay(trace_file,"%0d,%b,%b,%b,%b,%0d,%0d,%h,%h",cycles,
                        dut.check_zero,dut.check_single,dut.load_windows,dut.check_batch,dut.lw,dut.fold,dut.lane_valid,dut.lane_hit);
                cycles++;
                @(negedge clk);
            end
            start=0;
            if (!done || busy) $fatal(1,"core timeout case=%0d",frame);
            if ({decode_fail,error_mask}!=={vectors[frame][320],vectors[frame][351:321]})
                $fatal(1,"core case=%0d sc=%h got=%h expected=%h",frame,sc,
                    {decode_fail,error_mask},{vectors[frame][320],vectors[frame][351:321]});
            if (physical_checks<int'(vectors[frame][360:352]) || physical_checks>limit_checks)
                $fatal(1,"physical checks versus reference query index");
            if (decode_fail && physical_checks!=limit_checks) $fatal(1,"incomplete exhaustive search");
            if (cycles>max_cycles) max_cycles=cycles;
            failed_count+=int'(decode_fail);
            $fdisplay(stats_file,"%0d,%0d,%0d,%0d,%0d",frame,cycles,physical_checks,vectors[frame][360:352],decode_fail);
            held={decode_fail,error_mask};
            // One idle clock checks result hold; the top TB also tests continuous start.
            @(negedge clk);
            if (done || {decode_fail,error_mask}!==held) $fatal(1,"done/hold protocol");
        end
        // Cancel an active exhausted search, then recover immediately.
        sc=R'(1); sorted_h='0; start=1;
        @(negedge clk); start=0;
        repeat (12) @(negedge clk);
        rst=1; @(negedge clk); rst=0;
        if (busy || done || decode_fail || error_mask!='0) $fatal(1,"core reset");
        sc='0;start=1;
        @(negedge clk);start=0;
        @(negedge clk);
        if (!done || busy || decode_fail || error_mask!='0) $fatal(1,"core reset recovery");
        $fclose(trace_file);$fclose(stats_file);
        $display("CORE cases=%0d failed=%0d max_cycles=%0d max_batch=%0d",CORE_COUNT,failed_count,max_cycles,max_parallel);
        $display("PASS tb_abbas_core");
        $finish;
    end
endmodule
