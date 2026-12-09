`timescale 1ns/1ps
package bch_config_pkg;
    // Fixed V1 configuration, shared by the front end and replaceable core.
    localparam int N = 31;
    localparam int K = 21;
    localparam int R = 10;
    localparam int Q = 5;
    localparam int FRAC_BITS = 3;
    localparam int LW_MAX = 20;
    localparam int HW_MAX = 4;
    localparam int INDEX_W = 5;
    localparam int RANK_W = 5;
    localparam int LW_W = 5;
    localparam int HW_W = 3;

/*index 是原始码字中的位置，采用 0-based 索引，范围为 0～30。
  rank 是可靠性排序后的排名，采用 1-based 索引，范围为 1～31。*/

    // H[:,i] = x^i mod g(x), g=0x769; bit t is the coefficient of x^t.
    function automatic logic [R-1:0] h_column(input logic [INDEX_W-1:0] index);
        logic [R:0] value;
        value = 11'b1;
        for (int i = 0; i < N; i++) begin
            if (i < int'(index)) begin
                value = value << 1;
                if (value[R])
                    value = value ^ 11'h769;
            end
        end
        return value[R-1:0];
    endfunction
endpackage
