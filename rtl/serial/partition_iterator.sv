`timescale 1ns/1ps
//串行迭代器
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
    //Zero: yield (0, 0, 0, 0); Scan: yield (lw, λ₂, λ₃, λ₄) for all valid λᵢ.
    state_t state;
    logic [RANK_W-1:0] lambda2, lambda3, lambda4;
    // 8 bits cover [-93,31] residuals and minimum sums up to 4*31+6.
    logic signed [7:0] largest;//存lamda1的值，最大的，可由组合逻辑实时计算，不需要单独存储
    logic [7:0] minimum_lw; //当前最小整数对应的理论最小LW，早停判断

    assign busy = (state != IDLE);
    //largest的计算
    always_comb begin
        // For P distinct ranks with smallest a, LW >= P*a + P*(P-1)/2.
        // Scan lambda2 fastest, then lambda3, then lambda4. lambda1 is residual.
        largest = $signed({3'b0, lw});
        minimum_lw = 8'd1;
        case (hw)
            2: begin
                largest = $signed({3'b0, lw}) - $signed({3'b0, lambda2}); //LW−λ₂
                minimum_lw = 8'(lambda2) * 8'd2 + 8'd1; //λ₂+1+λ₂=2λ₂+1
            end
            3: begin
                largest = $signed({3'b0, lw}) - $signed({3'b0, lambda2}) - $signed({3'b0, lambda3});
                minimum_lw = 8'(lambda3) * 8'd3 + 8'd3; //λ₃+2+λ₃+1+λ₃=3λ₃+3
            end
            4: begin
                largest = $signed({3'b0, lw}) - $signed({3'b0, lambda2}) - $signed({3'b0, lambda3}) - $signed({3'b0, lambda4});
                minimum_lw = 8'(lambda4) * 8'd4 + 8'd6; //λ₄+3+λ₄+2+λ₄+1+λ₄=4λ₄+6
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
            //[3:0] = {lambda4, lambda3, lambda2, largest};
        end
    end

//控制逻辑
/*
    yield (0, 0, 0, 0)

    for lw in range(1, 21):

        # HW = 1
        yield (lw, 0, 0, 0)

        # HW = 2
        for l2 in range(1, 32):
            l1 = lw - l2
            if l1 > l2:
                yield (l1, l2, 0, 0)

        # HW = 3
        for l3 in range(1, 32):
            for l2 in range(l3 + 1, 32):
                l1 = lw - l2 - l3
                if l1 > l2:
                    yield (l1, l2, l3, 0)

    # HW = 4
    for l4 in range(1, 32):
        for l3 in range(l4 + 1, 32):
            for l2 in range(l3 + 1, 32):
                l1 = lw - l2 - l3 - l4
                if l1 > l2:
                    yield (l1, l2, l3, l4)
*/
//软件的嵌套循环 ===> 硬件计数器和有限状态机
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
                    end else if (8'(lambda3) * 8'd3 + 8'd3 + 8'(lambda4) > 8'(lw)) begin //最小的合法组合 (b+2,b+1,b,a) 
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
