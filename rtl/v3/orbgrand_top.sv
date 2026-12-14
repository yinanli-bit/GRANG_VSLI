`timescale 1ns/1ps
module orbgrand_top (
    input logic clk, rst, start,
    input logic [bch_config_pkg::N*bch_config_pkg::Q-1:0] llr_in,
    output wire busy,
    output logic done, decode_fail,
    output logic [bch_config_pkg::N-1:0] codeword_out,
    output wire [bch_config_pkg::K-1:0] message_out
);
    import bch_config_pkg::*;
    typedef enum logic [2:0] {IDLE, ZERO, SINGLE, SORT, LAUNCH, WAIT_CORE} state_t;
    state_t state;
    logic [N*Q-1:0] llr_buffer;
    logic [R-1:0] sc;
    logic [N*R-1:0] sorted_h;
    wire [N*Q-1:0] magnitudes;
    wire [R-1:0] syndrome;
    wire [N-1:0] hard_bits, singles, error_mask, corrected_word;
    wire [N*INDEX_W-1:0] sorted_ind;
    wire [N*R-1:0] columns;
    wire sort_done, core_done, core_fail;
    wire sort_start = state == SINGLE && !(|singles);
    wire core_start = state == LAUNCH;
    assign busy = state != IDLE;
    assign message_out = codeword_out[R +: K];

    hard_decision u_hard (.llr_in(llr_buffer), .hard_bits, .magnitudes);
    syndrome_calc u_syndrome (.word_in(hard_bits), .syndrome);
    // ABBAS_SCHEDULE tests all 31 singles first. This BCH has distinct,
    // nonzero H columns, so at most one ORIGINAL bit can match, in any order.
    for (genvar i=0; i<N; i++) begin : g_single
        assign singles[i] = sc == h_column(INDEX_W'(i));
    end
    odd_even_sorter u_sorter (.clk, .rst, .start(sort_start), .magnitudes,
                              .busy(), .done(sort_done), .sorted_ind, .sorted_h(columns));
    multi_search u_core (.clk, .rst, .start(core_start), .sc, .sorted_h,
                         .done(core_done), .decode_fail(core_fail), .error_mask);
    word_generator u_word (.hard_bits, .sorted_ind, .error_mask, .corrected_word);

    always_ff @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            done <= 0;
            decode_fail <= 0;
            codeword_out <= '0;
        end else begin
            done <= 0;
            case (state)
                IDLE: if (start) begin
                    llr_buffer <= llr_in;
                    codeword_out <= '0;
                    decode_fail <= 0;
                    state <= ZERO;
                end
                ZERO: if (syndrome == '0) begin
                    codeword_out <= hard_bits;
                    done <= 1;
                    state <= IDLE;
                end else begin
                    sc <= syndrome;
                    state <= SINGLE;
                end
                SINGLE: if (|singles) begin
                    codeword_out <= hard_bits ^ singles;
                    done <= 1;
                    state <= IDLE;
                end else state <= SORT;
                SORT: if (sort_done) begin
                    sorted_h <= columns;
                    state <= LAUNCH;
                end
                LAUNCH: state <= WAIT_CORE;
                WAIT_CORE: if (core_done) begin
                    codeword_out <= core_fail ? hard_bits : corrected_word;
                    decode_fail <= core_fail;
                    done <= 1;
                    state <= IDLE;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
