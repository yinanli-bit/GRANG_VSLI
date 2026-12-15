`timescale 1ns/1ps
// Black-box replay of the complete configuration and frame stream after routing.
module tb_netlist;
    `include "tb/general/vectors/counts.svh"
    logic clk=0, rst=1, start=0, cfg_valid=0, h_valid=0;
    always #5 clk=~clk;
    logic [6:0] cfg_n;
    logic [4:0] cfg_r;
    logic [5:0] cfg_lw;
    logic [2:0] cfg_hw;
    logic [15:0] h_column;
    logic [319:0] llr_in;
    wire cfg_ready,h_ready,ready,busy,cfg_error,done,decode_fail;
    wire [63:0] codeword_out;
    logic [386:0] rom [0:WORDS-1];
    integer frame=0, cycles, stats;
    general_decoder dut (.*);

    initial begin
        $readmemh("program.mem",rom);
        stats=$fopen("netlist_cycles.csv","w");
        $fdisplay(stats,"frame,cycles");
        repeat (15) @(negedge clk); // glbl.GSR
        rst=0;
        @(negedge clk);
        for (int pc=0; pc<WORDS-1; pc++) begin
            case (rom[pc][386:385])
                0: begin
                    if (cfg_ready!==1) $fatal(1,"header");
                    {cfg_hw,cfg_lw,cfg_r,cfg_n}=rom[pc][20:0];
                    cfg_valid=1;
                    @(negedge clk); cfg_valid=0;
                    if (cfg_error!==0) $fatal(1,"configuration");
                end
                1: begin
                    if (h_ready!==1) $fatal(1,"column");
                    h_column=rom[pc][15:0]; h_valid=1;
                    @(negedge clk); h_valid=0;
                end
                2: begin
                    if (ready!==1) $fatal(1,"start");
                    llr_in=rom[pc][319:0]; start=1;
                    @(negedge clk); start=0;
                    cycles=0;
                    while (!done && cycles<4096) begin
                        cycles++;
                        @(negedge clk);
                    end
                    if (done!==1 || busy!==0 || {decode_fail,codeword_out}!==rom[pc][384:320])
                        $fatal(1,"frame %0d cycles %0d",frame,cycles);
                    $fdisplay(stats,"%0d,%0d",frame,cycles);
                    frame++;
                end
                default: $fatal(1,"bad command");
            endcase
        end
        $fclose(stats);
        if (frame!=FRAMES) $fatal(1,"frame count");
        $display("PASS tb_netlist frames=%0d",frame);
        $finish;
    end
endmodule
