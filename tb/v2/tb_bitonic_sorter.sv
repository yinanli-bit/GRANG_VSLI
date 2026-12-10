`timescale 1ns/1ps
module tb_bitonic_sorter;
    import bch_config_pkg::*;
    `include "tb/vectors/vector_counts.svh"
    logic clk=0;
    always #5 clk=~clk;
    logic rst=1,start=0;
    logic [N*Q-1:0] llr_in,magnitudes;
    wire [N-1:0] hard_bits;
    wire busy,done;
    wire [N*INDEX_W-1:0] sorted_ind;
    wire [N*R-1:0] sorted_h;
    logic [154:0] inputs [0:FRAME_COUNT-1];
    logic [505:0] expected [0:FRAME_COUNT-1];
    integer cycles,trace_file;
    bit traced=0;
    string directory;
    hard_decision hard (.*);
    reliability_sorter_bitonic dut (.*);
    task automatic run_sort(input integer frame);
        llr_in=inputs[frame];start=1;
        @(negedge clk);start=0;cycles=0;
        if (frame==4 && !traced) $fdisplay(trace_file,"%0d,%0d,%b,%b",cycles,dut.valid,busy,done);
        while (!done && cycles<10) begin
            llr_in=~inputs[(frame+1)%FRAME_COUNT];
            start=(cycles==1);
            @(negedge clk);cycles++;
            if (frame==4 && !traced) $fdisplay(trace_file,"%0d,%0d,%b,%b",cycles,dut.valid,busy,done);
        end
        start=0;
        if (!done || busy || cycles!=5) $fatal(1,"bitonic latency got=%0d",cycles);
        if ({sorted_h,sorted_ind}!==expected[frame][505:41]) $fatal(1,"bitonic order/column frame=%0d",frame);
        if (dut.stage_data[5][31][20]!==1'b1) $fatal(1,"padding did not finish last");
        for (int i=0;i<N;i++)
            if (dut.stage_data[5][i][20]!==1'b0) $fatal(1,"invalid padding in valid outputs");
        if (frame==4) traced=1;
        // Immediately prepare the next accepted transaction after done.
    endtask
    initial begin
        if (!$value$plusargs("VECTORS=%s",directory)) directory="tb/v2/vectors/v2c";
        $readmemh({directory,"/llrs.mem"},inputs);
        $readmemh({directory,"/frontend.mem"},expected);
        trace_file=$fopen("sorter_trace.csv","w");
        $fdisplay(trace_file,"cycle,valid_bits,busy,done");
        llr_in='0;
        repeat (2) @(negedge clk);rst=0;
        for (int frame=0;frame<FRAME_COUNT;frame++) run_sort(frame);
        @(negedge clk);
        if (done || busy) $fatal(1,"sorter done pulse");
        // Reset each non-final pipeline position and prove a fresh recovery.
        for (int delay=0;delay<5;delay++) begin
            llr_in=inputs[4];start=1;
            @(negedge clk);start=0;
            repeat (delay) @(negedge clk);
            rst=1;@(negedge clk);rst=0;
            if (busy || done) $fatal(1,"bitonic pipeline reset");
            run_sort(4); // abs(-16) for all 31 items; explicit invalid flag matters.
            @(negedge clk);
        end
        $display("PASS tb_bitonic_sorter frames=%0d stages=5",FRAME_COUNT);
        $fclose(trace_file);
        $finish;
    end
endmodule
