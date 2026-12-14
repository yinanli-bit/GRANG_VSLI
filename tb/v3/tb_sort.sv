`timescale 1ns/1ps
module tb_sort;
    import bch_config_pkg::*;
    `include "tb/v3/vectors/counts.svh"
    logic clk=0, rst=1, start=0;
    always #5 clk=~clk;
    logic [N*Q-1:0] magnitudes;
    wire busy, done;
    wire [N*INDEX_W-1:0] sorted_ind;
    wire [N*R-1:0] sorted_h;
    logic [619:0] vectors [0:SORTS-1];
    string directory;
    odd_even_sorter dut (.*);

    task automatic check(input integer id);
        magnitudes=vectors[id][154:0];
        start=1;
        @(negedge clk);
        for (int i=0; i<16; i++) begin
            if (!busy || done) $fatal(1,"sort handshake at pass %0d",i);
            start=(i==7);
            magnitudes=~magnitudes;
            @(negedge clk);
        end
        if (busy || !done || {sorted_h,sorted_ind}!==vectors[id][619:155])
            $fatal(1,"sort order, H or latency case=%0d",id);
    endtask

    initial begin
        if (!$value$plusargs("VECTORS=%s",directory)) $fatal(1,"missing vectors");
        $readmemh({directory,"/sort.mem"},vectors);
        repeat (2) @(negedge clk);
        rst=0;
        for (int i=0; i<SORTS; i++) check(i);
        for (int i=0; i<16; i++) begin
            start=1;
            @(negedge clk); start=0;
            repeat (i) @(negedge clk);
            rst=1; @(negedge clk); rst=0;
            if (busy || done) $fatal(1,"reset pass %0d",i);
            check(4);
        end
        $display("PASS tb_sort cases=%0d passes=16 resets=16",SORTS);
        $finish;
    end
endmodule
