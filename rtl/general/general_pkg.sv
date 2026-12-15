`timescale 1ns/1ps
package general_pkg;
    // Physical capacities. Frame-specific values are loaded through cfg_*.
    localparam int N=64, R=16, Q=5, LW=40, RANKS=LW-1;
    typedef logic [R-1:0] column_t;
    typedef logic [5:0] index_t;  // position 0..63; search ranks 1..39
endpackage
