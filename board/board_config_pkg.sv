`timescale 1ns/1ps
package board_config_pkg;
    localparam int FRAME_COUNT = 299;
    localparam int FRAME_W = $clog2(FRAME_COUNT);
    localparam int COUNT_W = $clog2(FRAME_COUNT+1);
    localparam int CYCLE_W = 16;
    localparam int TOTAL_W = 32;
    localparam int RESULT_W = bch_config_pkg::N + bch_config_pkg::K + 1;
endpackage
