`timescale 1ns/1ps
// Single frame at a time. The parent holds sc and sorted_h through done.
// Issue one (m,a) each clock; load, XOR/NOR and mask selection overlap.
module multi_search (
    input logic clk, rst, start,
    input logic [bch_config_pkg::R-1:0] sc,
    input logic [bch_config_pkg::N*bch_config_pkg::R-1:0] sorted_h,
    output logic done, decode_fail,
    output logic [bch_config_pkg::N-1:0] error_mask
);
    import bch_config_pkg::*;
    import abbas_config_pkg::*;
    logic issuing, checking, retire;
    logic [LW_W-1:0] m, check_m, result_m;
    logic [FOLD_W-1:0] a, check_a, result_a;
    logic [LANES-1:0] hits;
    wire [PAIR_SLOTS*R-1:0] sr1, sr2;
    wire [THIRD_SLOTS*R-1:0] sr3;
    wire [R-1:0] s_comp;
    wire [LANES-1:0] lane_hit, lane_valid;
    wire [N-1:0] mask;
    wire hit;
    // The last batch has m=20, lambda4=3. No younger batch can retire
    // after a hit, even when the next window loads on the same edge.
    wire last_issue = m == LW_W'(LW_MAX) && a == 3;
    wire finish = checking && ((|lane_hit) || (check_m == LW_W'(LW_MAX) && check_a == 3));

    syndrome_windows windows (.clk, .rst, .load(issuing), .lw(m), .fold(a),
                              .sc, .sorted_h, .sr1, .sr2, .sr3, .s_comp);
    xor_bus_array array (.lw(check_m), .fold(check_a), .sr1, .sr2, .sr3,
                         .s_comp, .lane_valid, .lane_hit);
    abbas_priority_encoder encoder (.lw(result_m), .fold(result_a), .lane_hit(hits),
                                   .hit, .winning_bus(), .winning_slot(), .error_mask(mask));

    always_ff @(posedge clk) begin
        if (rst) begin
            issuing <= 0;
            checking <= 0;
            retire <= 0;
            done <= 0;
            decode_fail <= 0;
            error_mask <= '0;
        end else begin
            done <= retire;
            retire <= finish;
            checking <= issuing && !finish;
            if (start) begin
                issuing <= 1;
                m <= LW_W'(3);
                a <= '0;
                decode_fail <= 0;
                error_mask <= '0;
            end else if (finish || (issuing && last_issue)) begin
                issuing <= 0;
            end else if (issuing) begin
                // Next HW4 fold exists iff m >= 4*(a+1)+6.
                if (int'(m) >= 4*int'(a)+10) a <= a + 1'b1;
                else begin
                    m <= m + 1'b1;
                    a <= '0;
                end
            end
            if (issuing) begin
                check_m <= m;
                check_a <= a;
            end
            if (finish) begin
                hits <= lane_hit;
                result_m <= check_m;
                result_a <= check_a;
            end
            if (retire) begin
                decode_fail <= !hit;
                error_mask <= mask;
            end
        end
    end
endmodule
