`timescale 1ns/1ps
module tb_bist;
    `include "tb/general/vectors/counts.svh"
    logic sys_clk=0,reset_n=1;
    always #10 sys_clk=~sys_clk;
    wire [3:0] led_n;
    ax7020_general #(.LANES(`LANES)) dut (.*);
    integer ticks=0, entered, latency, total=0, worst=0, count=0, stats, begin_tick;
    bit collecting=0;

    always @(posedge sys_clk) begin
        ticks++;
        if (collecting && !dut.rst) begin
            if (dut.cfg_valid && dut.configs==0) begin_tick=ticks;
            if (dut.start && dut.ready) entered=ticks;
            if (dut.done) begin
                latency=ticks-entered-1;
                total+=latency;
                if (latency>worst) worst=latency;
                #1;
                if (dut.last_cycles!==16'(latency) || dut.actual!==dut.expected)
                    $fatal(1,"bad result/counter frame=%0d",count);
                $fdisplay(stats,"%0d,%0d",count,latency);
                count++;
            end
        end
    end

    initial begin
        stats=$fopen("bist.csv","w");
        $fdisplay(stats,"frame,cycles");
        // Power-on startup, then interrupt both H programming and search.
        wait (dut.h_valid); @(negedge sys_clk); reset_n=0;
        repeat (5) @(negedge sys_clk); reset_n=1;
        wait (dut.u_decoder.core.check); @(negedge sys_clk); reset_n=0;
        repeat (5) @(negedge sys_clk);
        if (dut.frames!=0 || dut.configs!=0 || dut.bad) $fatal(1,"button reset");
        collecting=1; reset_n=1;
        wait (dut.complete); @(negedge sys_clk);
        if (!dut.all_passed || dut.frames!=FRAMES || dut.passed!=FRAMES ||
            dut.decode_failures!=FAILURES || dut.failed!=0 || dut.timed_out ||
            dut.configs!=CONFIGS || led_n!==4'b1001 || count!=FRAMES ||
            dut.total_cycles!=total || dut.max_cycles!=worst)
            $fatal(1,"BIST mismatch pc=%0d frames=%0d",dut.pc,dut.frames);
        $display("PASS tb_bist configs=%0d frames=%0d passed=%0d expected_fail=%0d max=%0d total=%0d header_to_halt=%0d",
                 dut.configs,count,dut.passed,dut.decode_failures,worst,total,ticks-begin_tick);
        $fclose(stats);
        $finish;
    end
    initial begin
        #40000000;
        $fatal(1,"BIST timeout");
    end
endmodule
