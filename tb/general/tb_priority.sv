`timescale 1ns/1ps
// All |LLR|=1, so rank i+1 always maps to original position i.
// The first and last bits are hard ones. Choosing the earlier pair
// clears both, while the other hit would return a nonzero codeword.
module tb_priority;
    logic clk=0, rst=1, cfg_valid=0, h_valid=0, start=0;
    always #5 clk=~clk;
    logic [6:0] cfg_n;
    logic [4:0] cfg_r;
    logic [5:0] cfg_lw;
    logic [3:0] cfg_hw=2;
    logic [15:0] h_column;
    logic [319:0] llr_in;
    wire cfg_ready,h_ready,ready,busy,cfg_error,done,decode_fail;
    wire [63:0] codeword_out;
    general_decoder #(.LANES(`LANES)) dut (.*);

    task automatic exercise(input int n, input bit zero_h);
        cfg_n=7'(n); cfg_r=5'(n-1); cfg_lw=6'(n+1);
        cfg_valid=1;
        @(negedge clk); cfg_valid=0;
        h_valid=1;
        for (int i=0; i<n; i++) begin
            if (!h_ready) $fatal(1,"H load");
            if (zero_h) h_column=0;
            else if (n==4) begin
                case (i)
                    0: h_column=1;
                    1: h_column=4;
                    2: h_column=7;
                    3: h_column=2;
                endcase
            end else h_column=i==9 ? 16'h0031 : 16'd1<<i;
            @(negedge clk);
        end
        h_valid=0;
        llr_in='1;
        llr_in[4:0]=1;
        llr_in[(n-1)*5 +: 5]=1;
        start=1;
        @(negedge clk); start=0;
        repeat (80) begin
            @(negedge clk);
            if (done) break;
        end
        if (done!==1 || decode_fail!==0 || codeword_out!==(zero_h ? 64'd9 : 64'd0))
            $fatal(1,"priority N=%0d word=%h",n,codeword_out);
        if (!zero_h && {dut.winner[1],dut.winner[2]}!=={6'(n),6'd1}) $fatal(1,"wrong rank");
    endtask

    initial begin
        repeat (2) @(negedge clk);
        rst=0;
        exercise(4,0);  // LW=5, (4,1) before (3,2) in the same window
        exercise(10,0); // LW=11, (10,1) before (6,5), separate windows for P=4
        exercise(4,1);  // zero syndrome precedes all four matching columns
        $display("PASS tb_priority lanes=%0d",`LANES);
        $finish;
    end
endmodule
