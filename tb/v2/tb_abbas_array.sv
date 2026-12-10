`timescale 1ns/1ps
module tb_abbas_array;
    import bch_config_pkg::*;
    import abbas_config_pkg::*;
    `include "tb/v2/vectors/array/count.svh"
    logic clk=0;
    always #5 clk=~clk;
    logic rst=1, load=0;
    logic [LW_W-1:0] lw;
    logic [FOLD_W-1:0] fold;
    logic [R-1:0] sc;
    logic [N*R-1:0] sorted_h;
    wire [PAIR_SLOTS*R-1:0] sr1,sr2;
    wire [THIRD_SLOTS*R-1:0] sr3;
    wire [R-1:0] s_comp;
    wire [LANES-1:0] lane_valid,lane_hit;
    wire hit;
    wire [BUS_W-1:0] winning_bus;
    wire [SLOT_W-1:0] winning_slot;
    wire [N-1:0] error_mask;
    logic [802:0] vectors [0:ARRAY_CASES-1];
    string directory;
    syndrome_windows windows (.*);
    xor_bus_array array (.*);
    abbas_priority_encoder encoder (.*);
    initial begin
        if (!$value$plusargs("VECTORS=%s",directory)) directory="tb/v2/vectors/array";
        $readmemh({directory,"/array.mem"},vectors);
        lw='0; fold='0; sc='0; sorted_h='0;
        repeat (2) @(negedge clk);
        rst=0;
        for (int frame=0;frame<ARRAY_CASES;frame++) begin
            {fold,lw,sc,sorted_h}=vectors[frame][326:0];
            load=1;
            @(negedge clk);
            load=0;
            if ({s_comp,sr3,sr2,sr1} !== vectors[frame][626:327])
                $fatal(1,"window frame=%0d m=%0d a=%0d",frame,lw,fold);
            if ({hit,error_mask,lane_hit,lane_valid} !== vectors[frame][802:627])
                $fatal(1,"array/priority frame=%0d m=%0d a=%0d got=%h expected=%h",frame,lw,fold,
                       {hit,error_mask,lane_hit,lane_valid},vectors[frame][802:627]);
            if ((lane_hit & ~lane_valid)!='0) $fatal(1,"disabled lane falsely hit");
            if (frame<ARRAY_CASES/4 && lw==20 && sc==0) begin
                $write("FIG m=20 a=%0d buses=",fold);
                for (int b=0;b<BUSES;b++) $write(" %0d",$countones(lane_valid[b*PAIR_SLOTS +: PAIR_SLOTS]));
                $display("");
            end
        end
        rst=1;
        @(negedge clk);
        if ({s_comp,sr1,sr2,sr3}!='0) $fatal(1,"window reset");
        $display("PASS tb_abbas_array cases=%0d",ARRAY_CASES);
        $finish;
    end
endmodule
