`timescale 1ns/1ps
module tb_rows;
    import general_pkg::*;
    `include "tb/general/vectors/counts.svh"
    localparam int P=`LANES;
    logic clk=0, rst=1, start=0, selected=0;
    always #5 clk=~clk;
    logic [6:0] n;
    logic [5:0] lw_limit, available;
    logic [3:0] hw_limit;
    wire done, fail;
    pattern_t winner;
    logic [31:0] configs [0:SWEEPS-1];
    pattern_t tuples [0:TUPLES-1], actual;
    integer limit, head[1:LW], tail[1:LW];
    integer cycles, total=0, batches, log_file, first, count, weight, skipped;
    column_t folded;
    landslide_search #(.LANES(P)) dut (.sc(16'h8000),
        .selected_column(16'(available)+1'b1), .*);
    initial begin
        $readmemh("sweeps.mem",configs);
        $readmemh("tuples.mem",tuples);
        log_file=$fopen("rows.csv","w");
        $fdisplay(log_file,"n,lw,hw,cycles,batches,candidates,skipped_prefixes");
        repeat (2) @(negedge clk); rst=0;
        for (int t=0; t<SWEEPS; t++) begin
            {hw_limit,lw_limit,n}=configs[t][16:0];
            if (7'(hw_limit)>n) hw_limit=n[3:0];
            limit=0;
            for (int i=0; i<hw_limit; i++) limit+=int'(n)-i;
            if (lw_limit>limit) lw_limit=6'(limit);
            first=total; count=configs[t][31:17];
            // Independent per-LW cursors allow interleaving across the band,
            // while requiring exact order, uniqueness and completeness per LW.
            for (int m=1; m<=LW; m++) begin
                head[m]=-1;
                tail[m]=-1;
            end
            for (int i=first; i<first+count; i++) begin
                weight=0;
                for (int p=1; p<=HW; p++) weight+=tuples[i][p];
                if (head[weight]<0) head[weight]=i;
                tail[weight]=i+1;
            end
            available=0; start=1;
            @(negedge clk); start=0;
            cycles=0; batches=0; skipped=0;
            while (!done && cycles<5000) begin
                if (selected) available++;
                selected=cycles%3==1 && available<n && available<lw_limit-1;
                if (dut.row_valid && !dut.issue) skipped++;
                if (dut.check && dut.hits!=='0) $fatal(1,"spurious hit");
                if (dut.read_valid && |dut.mask) begin
                    batches++;
                    folded=16'h8000;
                    for (int p=3; p<=HW; p++) folded^=16'(dut.rd.pref[p]);
                    if (dut.common!==folded) $fatal(1,"prefix XOR");
                    for (int k=0; k<BAND; k++) begin
                        for (int d=0; d<P; d++) if (dut.mask[k][d]) begin
                            actual='0;
                            actual[1]=dut.high_tap[d+k][5:0];
                            actual[2]=dut.low_tap[d][5:0];
                            for (int p=3; p<=HW; p++) actual[p]=6'(dut.rd.pref[p]);
                            weight=0;
                            for (int p=1; p<=HW; p++) weight+=actual[p];
                            if (weight<3 || weight>lw_limit || head[weight]<0 ||
                                head[weight]>=tail[weight] || actual!==tuples[head[weight]] ||
                                actual[1]>available) $fatal(1,"sweep=%0d tuple=%h LW=%0d",t,actual,weight);
                            head[weight]++;
                            total++;
                        end
                    end
                end
                cycles++;
                @(negedge clk);
            end
            selected=0;
            if (!done || !fail || total!=first+count) $fatal(1,"sweep %0d got=%0d expected=%0d",t,total-first,count);
            $fdisplay(log_file,"%0d,%0d,%0d,%0d,%0d,%0d,%0d",n,configs[t][12:7],configs[t][16:13],
                      cycles,batches,count,skipped);
            @(negedge clk);
        end
        if (total!=TUPLES) $fatal(1,"incomplete");
        $fclose(log_file);
        $display("PASS tb_rows lanes=%0d sweeps=%0d tuples=%0d",P,SWEEPS,total);
        $finish;
    end
endmodule
