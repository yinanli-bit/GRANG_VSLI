`timescale 1ns/1ps
module tb_multi;
    import bch_config_pkg::*;
    `include "tb/v3/vectors/counts.svh"
    logic clk=0, rst=1, start=0;
    always #5 clk=~clk;
    logic [R-1:0] sc;
    logic [N*R-1:0] sorted_h;
    wire done, decode_fail;
    wire [N-1:0] error_mask;
    logic [681:0] vectors [0:CASES-1];
    logic [330:0] expected;
    integer cycles, seen, batches, stats, trace_file;
    string directory;
    multi_search dut (.*);

    task automatic check(input integer id);
        {expected,sc,sorted_h}={vectors[id][681:351],vectors[id][319:0]};
        start=1;
        @(negedge clk);
        start=0;
        cycles=0;
        seen=0;
        batches=0;
        while (!done && cycles<50) begin
`ifdef STREAM
            if (dut.checking) begin
                batches++;
                if (cycles!=batches) $fatal(1,"bubble within stream");
                if (id==0) $fdisplay(trace_file,"%0d,%0d,%0d,%h,%h",cycles,dut.check_m,
                                    dut.check_a,dut.lane_valid,dut.lane_hit);
                for (int i=0; i<72; i++) begin
                    if (dut.lane_valid[i]) begin
                        if (seen>=331 || dut.lane_hit[i]!==expected[seen])
                            $fatal(1,"stream lane mismatch case=%0d index=%0d",id,seen);
                        seen++;
                    end else if (dut.lane_hit[i]!==0) $fatal(1,"disabled lane");
                end
            end
`else
            if (cycles==0) begin
                if (dut.hits!==expected) $fatal(1,"parallel lane mismatch case=%0d",id);
                seen=331;
                batches=1;
                if (id<16) $fdisplay(trace_file,"%0d,%h",id,dut.hits);
            end
`endif
            cycles++;
            @(negedge clk);
        end
        if (!done || {decode_fail,error_mask}!=={!(|expected),vectors[id][350:320]})
            $fatal(1,"winner/timeout case=%0d got=%h expected=%h",id,error_mask,vectors[id][350:320]);
        if (decode_fail && seen!=331) $fatal(1,"incomplete search");
`ifdef STREAM
        if (cycles!=batches+2 || (decode_fail && batches!=39)) $fatal(1,"stream drain");
`else
        if (cycles!=2) $fatal(1,"parallel latency");
`endif
        $fdisplay(stats,"%0d,%0d,%0d,%0d,%0d",id,cycles,batches,seen,decode_fail);
        @(negedge clk);
        if (done) $fatal(1,"done pulse");
    endtask

    initial begin
        if (!$value$plusargs("VECTORS=%s",directory)) $fatal(1,"missing vectors");
        $readmemh({directory,"/multi.mem"},vectors);
        stats=$fopen("multi_cycles.csv","w");
        trace_file=$fopen("trace.csv","w");
        $fdisplay(stats,"case,cycles,batches,multi_checks,failed");
`ifdef STREAM
        $fdisplay(trace_file,"cycle,m,a,valid,hits");
`else
        $fdisplay(trace_file,"case,hits");
`endif
        repeat (2) @(negedge clk); rst=0;
        for (int i=0; i<CASES; i++) check(i);
        $fclose(stats);
        $fclose(trace_file);
        $display("PASS tb_multi cases=%0d",CASES);
        $finish;
    end
endmodule
