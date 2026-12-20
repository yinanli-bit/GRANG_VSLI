`timescale 1ns/1ps
package general_pkg;
    // Physical capacities. Frame-specific values are loaded through cfg_*.
    localparam int N=64, R=16, Q=5, LW=40;
    localparam int HW=8, BAND=4;
    // p remaining ranks including this one. The third largest is <=12.
    typedef logic [HW:3][3:0] prefix_t; //前缀不保存最大的两个排名
    typedef logic [HW:1][5:0] pattern_t; //可以存放最多8个错误排名，每个排名6 bit
    typedef logic [R-1:0] column_t;
    typedef logic [5:0] index_t;  // position 0..63; search ranks 1..39
endpackage
