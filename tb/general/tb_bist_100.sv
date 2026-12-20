`timescale 1ns/1ps
// Exercise the real 50 MHz input and UNISIM MMCM. The two interrupted runs
// test KEY1 during H loading and during search. Only the final run is counted.
module tb_bist_100;
    `include "tb/general/vectors/counts.svh"
    logic sys_clk=0, reset_n=1;
    wire [3:0] led_n;
    always #10 sys_clk=~sys_clk;
    ax7020_l8_100 dut (.*);
    int ticks, first, start_tick, frames, total, peak, logfd;
    bit measure;
    time previous;
    always @(posedge dut.clk_100) begin
        ticks++;
        if (!dut.bist.rst && !dut.lock_pipe[1]) $fatal(1,"premature release");
        if (dut.lock_pipe[1]) begin
            if (previous && $time-previous!=10) $fatal(1,"period %t",$time-previous);
            previous=$time;
        end
        if (measure && !dut.bist.rst) begin
            if (dut.bist.cfg_valid && dut.bist.configs==0) first=ticks;
            if (dut.bist.start && dut.bist.ready) start_tick=ticks;
            if (dut.bist.done) begin
                int c;
                c=ticks-start_tick-1;
                #1;
                if (dut.bist.last_cycles!==16'(c) || dut.bist.actual!==dut.bist.expected)
                    $fatal(1,"mismatch frame %0d",frames);
                $fdisplay(logfd,"%0d,%0d,%0d,%h",frames,c,dut.bist.actual[64],dut.bist.actual[63:0]);
                frames++;
                total+=c;
                if (c>peak) peak=c;
            end
        end
    end
    task automatic key_reset;
        @(negedge dut.clk_100); reset_n=0;
        repeat (6) @(negedge dut.clk_100);
        if (!dut.locked || !dut.bist.rst || dut.bist.frames || dut.bist.configs)
            $fatal(1,"KEY1 reset");
        reset_n=1;
    endtask
    initial begin
        logfd=$fopen("bist.csv","w");
        $fdisplay(logfd,"frame,cycles,failed,codeword");
        wait(dut.locked);
        $display("MMCM locked t=%t",$time);
        wait(dut.bist.h_valid); key_reset();
        wait(dut.bist.u_decoder.core.check); key_reset();
        measure=1;
        wait(dut.bist.complete); @(negedge dut.clk_100);
        if (!dut.bist.all_passed || dut.bist.failed || dut.bist.timed_out ||
            dut.bist.configs!=CONFIGS || frames!=FRAMES || dut.bist.passed!=FRAMES ||
            dut.bist.decode_failures!=FAILURES || led_n!==4'b1001 ||
            dut.bist.total_cycles!=total || dut.bist.max_cycles!=peak ||
            peak!=730 || total!=67347 || ticks-first!=72432) $fatal(1,"BIST totals");
        $fclose(logfd);
        $display("PASS tb_bist_100 period=10ns configs=%0d frames=%0d passed=%0d failed=%0d exhausted=%0d timeout=%0b max=%0d total=%0d header_to_halt=%0d",
            dut.bist.configs,frames,dut.bist.passed,dut.bist.failed,dut.bist.decode_failures,
            dut.bist.timed_out,peak,total,ticks-first);
        $finish;
    end
    initial #5000000 $fatal(1,"clock/reset timeout");
endmodule
