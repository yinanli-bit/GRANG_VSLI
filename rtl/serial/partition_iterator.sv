`timescale 1ns/1ps
module partition_iterator (
    input  logic clk,
    input  logic rst,
    input  logic start,
    input  logic ready,
    output logic busy,
    output logic done,
    output logic valid,
    output logic [bch_config_pkg::LW_W-1:0] lw,
    output logic [bch_config_pkg::HW_W-1:0] hw,
    output logic [bch_config_pkg::HW_MAX*bch_config_pkg::RANK_W-1:0] ranks
);
    import bch_config_pkg::*;
    typedef enum logic [1:0] {IDLE, ZERO, SCAN} state_t;
    state_t state;
    logic [RANK_W-1:0] lambda2, lambda3, lambda4;
    // 8 bits cover [-93,31] residuals and minimum sums up to 4*31+6.
    logic signed [7:0] largest;
    logic [7:0] minimum_lw;

    assign busy = (state != IDLE);
    always_comb begin
        // For P distinct ranks with smallest a, LW >= P*a + P*(P-1)/2.
        // Scan lambda2 fastest, then lambda3, then lambda4. lambda1 is residual.
        largest = $signed({3'b0, lw});
        minimum_lw = 8'd1;
        case (hw)
            2: begin
                largest = $signed({3'b0, lw}) - $signed({3'b0, lambda2});
                minimum_lw = 8'(lambda2) * 8'd2 + 8'd1;
            end
            3: begin
                largest = $signed({3'b0, lw}) - $signed({3'b0, lambda2}) - $signed({3'b0, lambda3});
                minimum_lw = 8'(lambda3) * 8'd3 + 8'd3;
            end
            4: begin
                largest = $signed({3'b0, lw}) - $signed({3'b0, lambda2}) -
                          $signed({3'b0, lambda3}) - $signed({3'b0, lambda4});
                minimum_lw = 8'(lambda4) * 8'd4 + 8'd6;
            end
            default: ;
        endcase
        valid = (state == ZERO) || ((state == SCAN) &&
                (largest >= 8'sd1) && (largest <= 8'(N)) && (minimum_lw <= 8'(lw)) &&
                ((hw == 1) || (largest > $signed({3'b0, lambda2}))));
        ranks = '0;
        if (state == SCAN) begin
            // Slot 0 = lambda1 (largest); all ranks are 1-based, unused slots 0.
            ranks[0*RANK_W +: RANK_W] = RANK_W'(largest);
            if (hw >= 2) ranks[1*RANK_W +: RANK_W] = lambda2;
            if (hw >= 3) ranks[2*RANK_W +: RANK_W] = lambda3;
            if (hw >= 4) ranks[3*RANK_W +: RANK_W] = lambda4;
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            done <= 1'b0;
            lw <= '0;
            hw <= '0;
            lambda2 <= '0;
            lambda3 <= '0;
            lambda4 <= '0;
        end else begin
            done <= 1'b0;
            case (state)
                IDLE: if (start) begin
                    state <= ZERO;
                    lw <= '0;
                    hw <= '0;
                end
                ZERO: if (ready) begin
                    state <= SCAN;
                    lw <= 1;
                    hw <= 1;
                end
                SCAN: case (hw)
                    1: if (ready) begin
                        hw <= 2;
                        lambda2 <= 1;
                    end
                    2: if (minimum_lw > 8'(lw)) begin
                        hw <= 3;
                        lambda3 <= 1;
                        lambda2 <= 2;
                    end else if (ready) begin
                        lambda2 <= lambda2 + 1'b1;
                    end
                    3: if (minimum_lw > 8'(lw)) begin
                        hw <= 4;
                        lambda4 <= 1;
                        lambda3 <= 2;
                        lambda2 <= 3;
                    end else if (largest <= $signed({3'b0, lambda2})) begin
                        lambda3 <= lambda3 + 1'b1;
                        lambda2 <= lambda3 + RANK_W'(2);
                    end else if (ready) begin
                        lambda2 <= lambda2 + 1'b1;
                    end
                    4: if (minimum_lw > 8'(lw)) begin
                        if (lw == LW_W'(LW_MAX)) begin
                            state <= IDLE;
                            done <= 1'b1;
                        end else begin
                            lw <= lw + 1'b1;
                            hw <= 1;
                        end
                    end else if (8'(lambda3) * 8'd3 + 8'd3 + 8'(lambda4) > 8'(lw)) begin
                        lambda4 <= lambda4 + 1'b1;
                        lambda3 <= lambda4 + RANK_W'(2);
                        lambda2 <= lambda4 + RANK_W'(3);
                    end else if (largest <= $signed({3'b0, lambda2})) begin
                        lambda3 <= lambda3 + 1'b1;
                        lambda2 <= lambda3 + RANK_W'(2);
                    end else if (ready) begin
                        lambda2 <= lambda2 + 1'b1;
                    end
                    default: ;
                endcase
                default: ;
            endcase
        end
    end
endmodule
