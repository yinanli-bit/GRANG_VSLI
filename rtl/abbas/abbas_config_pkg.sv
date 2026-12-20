`timescale 1ns/1ps
package abbas_config_pkg;
    // Section IV-B, Fig.5: max lambda3=floor((LW_MAX-3)/3)=5.
    localparam int THIRD_SLOTS = (bch_config_pkg::LW_MAX-3)/3;
    localparam int PAIR_SLOTS = 2*(THIRD_SLOTS+1);
    localparam int BUSES = THIRD_SLOTS+1;
    localparam int LANES = BUSES*PAIR_SLOTS;//总线数*SR槽位数
    localparam int BUS_W = $clog2(BUSES); //返回以 2 为底的对数的向上取整值：ceiling log2，用于计算所需信号的最小位宽
    localparam int SLOT_W = $clog2(PAIR_SLOTS+1);
    localparam int FOLD_W = 2; // HW=4, LW<=20: lambda4=a is 0..3.
endpackage
