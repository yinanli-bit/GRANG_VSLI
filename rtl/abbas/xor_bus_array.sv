`timescale 1ns/1ps
//XOR → NOR → Priority Encoder 数据通路
module xor_bus_array (
    input logic [bch_config_pkg::LW_W-1:0] lw,
    input logic [abbas_config_pkg::FOLD_W-1:0] fold,
    input logic [abbas_config_pkg::PAIR_SLOTS*bch_config_pkg::R-1:0] sr1, sr2,
    input logic [abbas_config_pkg::THIRD_SLOTS*bch_config_pkg::R-1:0] sr3,
    input logic [bch_config_pkg::R-1:0] s_comp,
    output wire [abbas_config_pkg::LANES-1:0] lane_valid, lane_hit
);
    import bch_config_pkg::*;
    import abbas_config_pkg::*;
    // Fig.5/6: bus 0 checks pairs; bus b=1..5 fixes the third slot b.
    // j and b are physical, 1-based slot labels, NOT syndrome data or ranks.
    //genvar 在展开阶段就是常量，展开后 genvar 本身消失，只剩下带固定编号的若干份硬件
    for (genvar b=0; b<BUSES; b++) begin : g_bus
        for (genvar j=1; j<=PAIR_SLOTS; j++) begin : g_slot
            localparam int LANE=b*PAIR_SLOTS+j-1; //展平后的信号编号
            if (j>b && j+b<=PAIR_SLOTS && 2*j+b<LW_MAX) begin : g_connected
                wire [R-1:0] check_value;
                if (b==0) begin : g_pair
                    assign lane_valid[LANE]=(fold==0) && (int'(lw)>2*j);
                    assign check_value=s_comp ^ sr1[(j-1)*R +: R] ^ sr2[(j-1)*R +: R];
                end else begin : g_triple
                    // lambda1=m-3a-j-b > lambda2=j+a > lambda3=b+a.
                    assign lane_valid[LANE]=(int'(lw)>4*int'(fold)+2*j+b);
                    assign check_value=s_comp ^ sr1[(j+b-1)*R +: R] ^
                                      sr2[(j-1)*R +: R] ^ sr3[(b-1)*R +: R];
                end
                // Fig.8 red zero means DISABLED, not a zero-valued syndrome.
                assign lane_hit[LANE]=lane_valid[LANE] && !(|check_value); //命中位，等待后续优先编码器选择
            end else begin : g_disabled
                assign lane_valid[LANE]=1'b0;
                assign lane_hit[LANE]=1'b0;
            end
        end
    end
endmodule
