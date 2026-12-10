`timescale 1ns/1ps
module tb_abbas_scheduler;
    import bch_config_pkg::*;
    import abbas_config_pkg::*;
    `include "tb/v2/vectors/array/schedule_count.svh"
    logic clk=0;
    always #5 clk=~clk;
    logic rst=1,start=0,stop=0;
    wire busy,check_zero,check_single,load_windows,check_batch,exhausted,advance_lw;
    wire [LW_W-1:0] lw;
    wire [FOLD_W-1:0] fold;
    logic [9:0] expected [0:SCHEDULE_STEPS-1];
    logic [2:0] kind;
    string directory;
    integer steps;
    partition_scheduler dut (.*);
    always_comb begin
        kind=3'd7;
        if (check_zero) kind=0;
        if (check_single) kind=1;
        if (load_windows) kind=2;
        if (check_batch) kind=3;
        if (exhausted) kind=4;
    end
    task automatic full_scan;
        start=1;
        @(negedge clk);
        start=0;
        for (int i=0;i<steps;i++) begin
            if (!busy || {fold,lw,kind}!==expected[i])
                $fatal(1,"scheduler step=%0d got=%h expected=%h",i,{fold,lw,kind},expected[i]);
            start=(i==5); // Busy start must not restart the schedule.
            @(negedge clk);
        end
        start=0;
        if (busy || check_batch || exhausted) $fatal(1,"scheduler did not return idle");
    endtask
    initial begin
        if (!$value$plusargs("VECTORS=%s",directory)) directory="tb/v2/vectors/array";
        if (!$value$plusargs("SCHEDULE_STEPS=%d",steps)) steps=SCHEDULE_STEPS;
        $readmemh({directory,"/schedule.mem"},expected,0,steps-1);
        repeat (2) @(negedge clk);
        rst=0;
        full_scan;
        start=1; @(negedge clk); start=0;
        repeat (15) @(negedge clk);
        stop=1; @(negedge clk); stop=0;
        if (busy) $fatal(1,"early stop");
        full_scan;
        start=1; @(negedge clk); start=0;
        repeat (10) @(negedge clk);
        rst=1; @(negedge clk); rst=0;
        if (busy) $fatal(1,"reset did not cancel scheduler");
        full_scan;
        $display("PASS tb_abbas_scheduler steps=%0d",steps);
        $finish;
    end
endmodule
