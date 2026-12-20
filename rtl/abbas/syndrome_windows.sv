`timescale 1ns/1ps
//并行装载的寄存器窗口
module syndrome_windows (
    input logic clk, rst, load,
    input logic [bch_config_pkg::LW_W-1:0] lw,
    input logic [abbas_config_pkg::FOLD_W-1:0] fold,
    input logic [bch_config_pkg::R-1:0] sc,
    input logic [bch_config_pkg::N*bch_config_pkg::R-1:0] sorted_h,
    output logic [abbas_config_pkg::PAIR_SLOTS*bch_config_pkg::R-1:0] sr1, sr2,
    output logic [abbas_config_pkg::THIRD_SLOTS*bch_config_pkg::R-1:0] sr3,
    output logic [bch_config_pkg::R-1:0] s_comp
);
    import bch_config_pkg::*;
    import abbas_config_pkg::*;
    // Fig.5/7 and the logical-slot mapping documented in DEVELOPMENT 7.2:
    // SR1[l]=s_(m-3a-l), SR2[j]=s_(j+a), SR3[b]=s_(b+a).
    // a=0 checks HW2/3; a=lambda4>0 folds HW4 (Fig.8/9).
    // Loading multiplexers are ONLY before these registers. Every check lane
    // reads constant physical slots, never dynamically addressed H columns.
    //LOAD信号到，所有寄存器并行装载，同时更新，下一周期就可以进行XOR/NOR/优先编码器的计算
    for (genvar slot=0; slot<PAIR_SLOTS; slot++) begin : g_pair
        wire signed [7:0] rank1 = 8'(lw)-8'(3*int'(fold))-8'(slot+1);//SR1[l]=s_(m-3a-l) = s_(lw-3*fold-slot-1)，slot从0开始，而物理槽位是1-based
        always_ff @(posedge clk) begin
            if (rst) begin
                sr1[slot*R +: R] <= '0;
                sr2[slot*R +: R] <= '0;
            end else if (load) begin
                sr1[slot*R +: R] <= (rank1>0) ? sorted_h[(int'(rank1)-1)*R +: R] : '0;
                sr2[slot*R +: R] <= sorted_h[(slot+int'(fold))*R +: R];//SR2[j]=s_(j+a) = s_(slot+fold)
            end
        end
    end
    for (genvar slot=0; slot<THIRD_SLOTS; slot++) begin : g_third
        always_ff @(posedge clk) begin
            if (rst) sr3[slot*R +: R] <= '0;
            else if (load) sr3[slot*R +: R] <= sorted_h[(slot+int'(fold))*R +: R];
        end
    end
    always_ff @(posedge clk) begin
        if (rst) s_comp <= '0;
        else if (load) s_comp <= sc ^ ((fold==0) ? R'(0) : sorted_h[(int'(fold)-1)*R +: R]);
    end
endmodule
