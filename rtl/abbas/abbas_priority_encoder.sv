`timescale 1ns/1ps
//优先选择最小总线的最小命中位，组合逻辑，立即输出
module abbas_priority_encoder (
    input logic [abbas_config_pkg::LANES-1:0] lane_hit,
    input logic [bch_config_pkg::LW_W-1:0] lw,
    input logic [abbas_config_pkg::FOLD_W-1:0] fold,
    output logic hit,
    output logic [abbas_config_pkg::BUS_W-1:0] winning_bus,
    output logic [abbas_config_pkg::SLOT_W-1:0] winning_slot,
    output logic [bch_config_pkg::N-1:0] error_mask
);
    import bch_config_pkg::*;
    import abbas_config_pkg::*;
    logic [BUSES-1:0] row_hit;
    logic [SLOT_W-1:0] row_slot [0:BUSES-1];
    // Fig.11 2-D selection: first j within each row, then the first bus.
    // Tie order (project convention): HW2 before HW3, then lambda3/lambda2.
    always_comb begin
        row_hit='0;
        for (int b=0; b<BUSES; b++) begin
            row_slot[b]='0;
            for (int j=1; j<=PAIR_SLOTS; j++) begin
                if (lane_hit[b*PAIR_SLOTS+j-1] && !row_hit[b]) begin
                    row_hit[b]=1'b1;
                    row_slot[b]=SLOT_W'(j);
                end
            end
        end
        hit=1'b0;
        winning_bus='0;
        winning_slot='0;
        for (int b=0; b<BUSES; b++) begin
            if (row_hit[b] && !hit) begin
                hit=1'b1;
                winning_bus=BUS_W'(b);
                winning_slot=row_slot[b];
            end
        end
        error_mask='0;
        if (hit) begin
            // Convert the winning physical slots to 1-based ranks, then mask bits.
            error_mask[int'(lw)-3*int'(fold)-int'(winning_slot)-int'(winning_bus)-1]=1'b1;
            error_mask[int'(winning_slot)+int'(fold)-1]=1'b1;
            if (winning_bus!=0) error_mask[int'(winning_bus)+int'(fold)-1]=1'b1;
            if (fold!=0) error_mask[int'(fold)-1]=1'b1;
        end
    end
endmodule
