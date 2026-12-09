`timescale 1ns/1ps
module decoder_core_serial (
    input  logic clk,
    input  logic rst,
    input  logic start,
    input  logic [bch_config_pkg::R-1:0] sc,
    input  logic [bch_config_pkg::N*bch_config_pkg::R-1:0] sorted_h,
    output logic busy,
    output logic done,
    output logic decode_fail,
    output logic [bch_config_pkg::N-1:0] error_mask
);
    import bch_config_pkg::*;
    typedef enum logic [1:0] {IDLE, LAUNCH, SEARCH} state_t;
    state_t state;
    logic [R-1:0] sc_reg, check_syndrome;
    logic [N-1:0] candidate_mask;
    wire iter_start = (state == LAUNCH) && (sc_reg != '0);
    wire iter_rst = rst || (state == IDLE);
    wire iter_ready = (state == SEARCH);
    wire iter_done, iter_valid;
    wire [LW_W-1:0] iter_lw;
    wire [HW_W-1:0] iter_hw;
    wire [HW_MAX*RANK_W-1:0] iter_ranks;//迭代器给出的当前候选排名 λ₁…λ₄，共20bits
    wire [INDEX_W-1:0] rank_index [0:HW_MAX-1];
    // TB observes this event; query counters are deliberately outside the RTL.
    wire check_valid = (state == SEARCH) && iter_valid && (iter_hw != 0);
    assign busy = (state != IDLE);
    for (genvar i = 0; i < HW_MAX; i++) begin : g_rank_index
        assign rank_index[i] = iter_ranks[i*RANK_W +: RANK_W] - RANK_W'(1);//第i个排名 - 1
    end

    partition_iterator u_iterator (
        .clk(clk), .rst(iter_rst), .start(iter_start), .ready(iter_ready),
        .busy(), .done(iter_done), .valid(iter_valid), .lw(iter_lw),
        .hw(iter_hw), .ranks(iter_ranks)
    );

    always_comb begin
        check_syndrome = sc_reg;
        candidate_mask = '0;
        for (int i = 0; i < HW_MAX; i++) begin
            if (check_valid && i < int'(iter_hw)) begin
                // lambda is 1-based; sorted_h and the returned mask are 0-based.
                check_syndrome = check_syndrome ^ sorted_h[rank_index[i]*R +: R];
                candidate_mask[rank_index[i]] = 1'b1;
            end
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            done <= 1'b0;
            decode_fail <= 1'b0;
            error_mask <= '0;
            sc_reg <= '0;
        end else begin
            done <= 1'b0;
            case (state)
                IDLE: if (start) begin
                    sc_reg <= sc;
                    error_mask <= '0;
                    decode_fail <= 1'b0;
                    state <= LAUNCH;
                end
                LAUNCH: if (sc_reg == '0) begin
                    state <= IDLE;
                    done <= 1'b1;
                end else begin
                    state <= SEARCH;
                end
                SEARCH: if (check_valid && check_syndrome == '0) begin
                    error_mask <= candidate_mask;
                    state <= IDLE;
                    done <= 1'b1;
                end else if (iter_done) begin
                    decode_fail <= 1'b1;
                    state <= IDLE;
                    done <= 1'b1;
                end
                default: ;
            endcase
        end
    end
endmodule
