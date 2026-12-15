`timescale 1ns/1ps
module row_search #(parameter int LANES=4) (
    input logic clk, rst, start,
    input logic [6:0] n,
    input logic [5:0] lw_limit, available,
    input logic [2:0] hw_limit,
    input general_pkg::column_t sc,
    input general_pkg::column_t ranked [1:general_pkg::RANKS],
    output logic done, fail,
    output logic [5:0] r1, r2,
    output logic [3:0] r3, r4
);
    import general_pkg::*;
    wire issue, last;
    wire [5:0] m, j0, high;
    wire [3:0] a,b;
    wire [RANKS*R-1:0] ascending;
    wire [(RANKS+LANES)*R-1:0] descending;
    wire [LANES-1:0] legal, hits;
    logic [LANES-1:0] enabled, winners;
    logic [LANES*R-1:0] low_window, high_window;
    column_t common_sc;
    logic check, check_last, choose;
    logic [5:0] check_high, check_j, win_high, win_j;
    logic [3:0] check_a, check_b;
    logic [5:0] offset;
    wire finish = check && (check_last || |hits);
    partition_rows #(.LANES(LANES)) rows (.stop(finish), .*);

    // Two shared, oppositely oriented contiguous windows. Constant lane
    // taps AFTER the register boundary, regardless of n or LW.
    for (genvar r=1; r<=RANKS; r++) begin : g_rank
        assign ascending[(r-1)*R +: R] = ranked[r];
        assign descending[(RANKS-r)*R +: R] = ranked[r];
    end
    assign descending[RANKS*R +: LANES*R] = '0;
    for (genvar d=0; d<LANES; d++) begin : g_lane
        wire [6:0] j = 7'(j0)+7'(d);
        // high > j0+2d also excludes lanes with high-d <= 0.
        assign legal[d] = (j>7'(b)) && (7'(high)>j+7'(d)) && (7'(high)<=n+7'(d));
        assign hits[d] = enabled[d] &&
            (common_sc == (low_window[d*R +: R] ^ high_window[d*R +: R]));
    end
    // First set lane in increasing lambda2. Priority only after registering hits.
    always_comb begin
        offset='0;
        for (int i=LANES-1; i>=0; i--)
            if (winners[i]) offset=6'(i);
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            check <= 0;
            choose <= 0;
            done <= 0;
        end else begin
            // An accepted winner squashes any younger window in flight.
            check <= issue && !finish;
            choose <= finish;
            done <= choose;
            if (issue) begin
                check_high <= high;
                check_j <= j0;
                check_a <= a;
                check_b <= b;
                check_last <= last;
                enabled <= legal;
                low_window <= ascending[(int'(j0)-1)*R +: LANES*R];
                high_window <= descending[(RANKS-int'(high))*R +: LANES*R];
                common_sc <= sc ^ (a==0 ? column_t'(0) : ranked[a]) ^
                                  (b==0 ? column_t'(0) : ranked[b]);
            end
            if (finish) begin
                winners <= hits;
                win_j <= check_j;
                win_high <= check_high;
                r3 <= check_b;
                r4 <= check_a;
            end
            if (choose) begin
                fail <= !(|winners);
                r1 <= win_high-offset;
                r2 <= win_j+offset;
            end
        end
    end
endmodule
