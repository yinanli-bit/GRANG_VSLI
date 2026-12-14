`timescale 1ns/1ps
module tb_top;
    import bch_config_pkg::*;
    `include "tb/v3/vectors/counts.svh"
    logic clk=0, rst=1, start=0;
    always #5 clk=~clk;
    logic [N*Q-1:0] llr_in;
    wire busy, done, decode_fail;
    wire [N-1:0] codeword_out;
    wire [K-1:0] message_out;
    logic [154:0] inputs [0:FRAMES-1];
    logic [92:0] expected [0:FRAMES-1];
    integer stats, cycles, checks, launches, sorts, query, max_cycles=0, total=0, failed=0;
    integer exhausted;
    string directory;
    orbgrand_top dut (.*);

    function automatic logic [R-1:0] remainder(input logic [N-1:0] word);
        logic [N-1:0] v;
        v=word;
        for (int i=N-1; i>=R; i--)
            if (v[i]) v ^= N'(11'h769) << (i-R);
        return v[R-1:0];
    endfunction

    // Called at a falling edge, including immediately after the previous done.
    task automatic check(input integer id, input bit record);
        llr_in=inputs[id];
        start=1;
        @(negedge clk);
        if (!busy || done) $fatal(1,"start not accepted");
        query=int'(expected[id][61:53]);
        cycles=0;
        launches=0;
        sorts=0;
        checks=1;
        while (!done && cycles<80) begin
            if (!busy) $fatal(1,"busy dropped before done");
            start=cycles==3 || dut.core_start || dut.core_done;
            llr_in=~inputs[(id+1)%FRAMES];
            if (cycles==1) checks+=N;
            if (dut.sort_start) sorts++;
            if (dut.core_start) launches++;
`ifdef STREAM
            if (dut.u_core.checking) checks+=$countones(dut.u_core.lane_valid);
`else
            if (dut.core_start) checks+=331;
`endif
            cycles++;
            @(negedge clk);
        end
        start=0;
        if (!done || busy || {decode_fail,message_out,codeword_out}!==expected[id][52:0])
            $fatal(1,"frame=%0d result/timeout, got %h expected %h",id,
                   {decode_fail,message_out,codeword_out},expected[id][52:0]);
        if (!decode_fail && remainder(codeword_out)!==0) $fatal(1,"illegal codeword");
        if (checks<query || checks>363 || (decode_fail && checks!=363)) $fatal(1,"coverage");
        if (query<=32) begin
            if (sorts || launches || cycles!=(query==1 ? 1 : 2)) $fatal(1,"bypass");
        end else if (sorts!=1 || launches!=1 || dut.error_mask!==expected[id][92:62])
            $fatal(1,"multi-bit mask/order");
        if (record) begin
            total+=cycles;
            if (cycles>max_cycles) max_cycles=cycles;
            if (decode_fail) begin failed++; exhausted=id; end
            $fdisplay(stats,"%0d,%0d,%0d,%0d,%0d",id,cycles,checks,query,decode_fail);
        end
    endtask

    initial begin
        if (!$value$plusargs("VECTORS=%s",directory)) $fatal(1,"missing vectors");
        $readmemh({directory,"/llrs.mem"},inputs);
        $readmemh({directory,"/expected.mem"},expected);
        stats=$fopen("frame_cycles.csv","w");
        $fdisplay(stats,"frame,cycles,physical_checks,reference_queries,failed");
        repeat (2) @(negedge clk); rst=0;
        for (int i=0; i<FRAMES; i++) check(i,1);
        $fclose(stats);
        repeat (2) begin
            @(negedge clk);
            if (busy || done || {decode_fail,message_out,codeword_out}!==expected[FRAMES-1][52:0])
                $fatal(1,"idle hold");
        end
        // Interrupt every occupied cycle of a miss, including the commit edge.
        for (int i=0; i<max_cycles; i++) begin
            llr_in=inputs[exhausted]; start=1;
            @(negedge clk); start=0;
            repeat (i) @(negedge clk);
            if (!busy) $fatal(1,"reset outside frame");
            rst=1; @(negedge clk); rst=0;
            if ({busy,done,decode_fail,message_out,codeword_out}!=='0) $fatal(1,"reset at %0d",i);
            check(36,0);
        end
        $display("PASS tb_top frames=%0d failed=%0d total=%0d max=%0d",FRAMES,failed,total,max_cycles);
        $finish;
    end
endmodule
