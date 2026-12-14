`timescale 1ns/1ps
// Black-box check of the routed functional netlist. No hierarchical RTL taps.
module tb_netlist;
    `include "tb/v3/vectors/counts.svh"
    logic clk=0, rst=1, start=0;
    always #5 clk=~clk;
    logic [154:0] llr_in='0;
    wire busy, done, decode_fail;
    wire [30:0] codeword_out;
    wire [20:0] message_out;
    logic [207:0] frames [0:FRAMES-1];
    integer cycles, stats;
    orbgrand_top dut (.*);
    initial begin
        $readmemh("frames.mem",frames);
        stats=$fopen("netlist_cycles.csv","w");
        $fdisplay(stats,"frame,cycles");
        repeat (15) @(negedge clk); // allow glbl.GSR to release
        rst=0;
        for (int i=0; i<FRAMES; i++) begin
            llr_in=frames[i][154:0]; start=1;
            @(negedge clk); start=0; llr_in=~llr_in;
            if ({busy,done}!==2'b10) $fatal(1,"accept frame %0d",i);
            cycles=0;
            while (done===0 && cycles<80) begin
                @(negedge clk); cycles++;
            end
            if ({busy,done}!==2'b01 || {decode_fail,message_out,codeword_out}!==frames[i][207:155])
                $fatal(1,"frame %0d cycles %0d got %h expected %h",i,cycles,
                       {decode_fail,message_out,codeword_out},frames[i][207:155]);
            $fdisplay(stats,"%0d,%0d",i,cycles);
        end
        $fclose(stats);
        $display("PASS tb_netlist frames=%0d",FRAMES);
        $finish;
    end
endmodule
