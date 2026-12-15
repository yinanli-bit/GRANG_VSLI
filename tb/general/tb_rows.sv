`timescale 1ns/1ps
module tb_rows;
    import general_pkg::*;
    `include "tb/general/vectors/counts.svh"
    localparam int P=`LANES;
    logic clk=0, rst=1, start=0;
    always #5 clk=~clk;
    logic [6:0] n;
    logic [5:0] lw_limit, available;
    logic [2:0] hw_limit;
    column_t sc=16'h8000;
    column_t ranked [1:RANKS];
    wire [5:0] r1,r2;
    wire [3:0] r3,r4;
    wire done,fail;
    logic [31:0] configs [0:SWEEPS-1];
    logic [23:0] tuples [0:TUPLES-1];
    integer cycles, checks, first, total=0, batches, log_file;
    logic [23:0] actual;
    row_search #(.LANES(P)) dut (.*);
    initial begin
        $readmemh("sweeps.mem",configs);
        $readmemh("tuples.mem",tuples);
        log_file=$fopen("rows.csv","w");
        $fdisplay(log_file,"n,lw,hw,cycles,batches,candidates");
        // Rank-tagged columns expose the actual window taps. The high sc
        // bit forces a miss on every lane, so the entire stream is observed.
        for (int i=1; i<=RANKS; i++) ranked[i]=16'(i);
        repeat (2) @(negedge clk); rst=0;
        for (int t=0; t<SWEEPS; t++) begin
            {hw_limit,lw_limit,n}=configs[t][15:0];
            available=0; start=1;
            @(negedge clk); start=0;
            cycles=0; batches=0; first=total;
            while (!done && cycles<5000) begin
                if (cycles%3==1 && available<n && available<RANKS) available++;
                if (dut.check) begin
                    batches++;
                    if (dut.hits!=='0) $fatal(1,"spurious check");
                    if (dut.common_sc!==(sc ^ 16'(dut.check_a) ^ 16'(dut.check_b)))
                        $fatal(1,"lower rank mismatch");
                    for (int i=0; i<P; i++) if (dut.enabled[i]) begin
                        actual={6'(dut.check_a),6'(dut.check_b),
                                dut.low_window[i*R +: 6],dut.high_window[i*R +: 6]};
                        if (total>=TUPLES || actual!==tuples[total] || actual[5:0]>available)
                            $fatal(1,"tuple %0d actual=%h expected=%h",total,actual,tuples[total]);
                        total++;
                    end
                end
                cycles++;
                @(negedge clk);
            end
            checks=total-first;
            if (!done || !fail || checks!=configs[t][31:16]) $fatal(1,"bad sweep %0d",t);
            $fdisplay(log_file,"%0d,%0d,%0d,%0d,%0d,%0d",n,lw_limit,hw_limit,cycles,batches,checks);
            @(negedge clk);
        end
        if (total!=TUPLES) $fatal(1,"incomplete");
        $fclose(log_file);
        $display("PASS tb_rows lanes=%0d sweeps=%0d tuples=%0d",P,SWEEPS,total);
        $finish;
    end
endmodule
