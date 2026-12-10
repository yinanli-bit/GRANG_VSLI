`timescale 1ns/1ps
module orbgrand_top (
    input  logic clk,
    input  logic rst,
    input  logic start,
    input  logic [bch_config_pkg::N*bch_config_pkg::Q-1:0] llr_in,
    output logic busy,
    output logic done,
    output logic decode_fail,
    output logic [bch_config_pkg::N-1:0] codeword_out,
    output logic [bch_config_pkg::K-1:0] message_out
);
    import bch_config_pkg::*;
    typedef enum logic [2:0] {IDLE, CHECK, SORT, CORE_START, CORE_WAIT} state_t;
    state_t state;
    logic [N*Q-1:0] llr_buffer;
    wire [N-1:0] hard_bits, corrected_word, error_mask;
    wire [N*Q-1:0] magnitudes;
    wire [R-1:0] sc;
    wire [N*INDEX_W-1:0] sorted_ind;
    wire [N*R-1:0] sorted_h;
    wire sort_start = (state == CHECK) && (sc != '0);
    wire core_start = (state == CORE_START);
    wire sort_done, core_done, core_fail;
    assign busy = (state != IDLE);
    assign message_out = codeword_out[R +: K];

    hard_decision u_hard (.llr_in(llr_buffer), .hard_bits(hard_bits), .magnitudes(magnitudes));
    syndrome_calc u_syndrome (.word_in(hard_bits), .syndrome(sc));
    reliability_sorter_bitonic u_sorter (
        .clk(clk), .rst(rst), .start(sort_start), .magnitudes(magnitudes),
        .busy(), .done(sort_done), .sorted_ind(sorted_ind), .sorted_h(sorted_h)
    );
    // sorted_h remains stable from core start until done. The core returns ranks,
    // so the original-bit permutation stays entirely in the common front/back end.
    decoder_core_abbas u_core (
        .clk(clk), .rst(rst), .start(core_start), .sc(sc), .sorted_h(sorted_h),
        .busy(), .done(core_done), .decode_fail(core_fail), .error_mask(error_mask)
    );
    word_generator u_word (
        .hard_bits(hard_bits), .sorted_ind(sorted_ind), .error_mask(error_mask),
        .corrected_word(corrected_word)
    );

    always_ff @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            done <= 1'b0;
            decode_fail <= 1'b0;
            codeword_out <= '0;
            llr_buffer <= '0;
        end else begin
            done <= 1'b0;
            case (state)
                IDLE: if (start) begin
                    llr_buffer <= llr_in;
                    codeword_out <= '0;
                    decode_fail <= 1'b0;
                    state <= CHECK;
                end
                CHECK: if (sc == '0) begin
                    codeword_out <= hard_bits;
                    done <= 1'b1;
                    state <= IDLE;
                end else begin
                    state <= SORT;
                end
                SORT: if (sort_done) state <= CORE_START;
                CORE_START: state <= CORE_WAIT;
                CORE_WAIT: if (core_done) begin
                    // On exhaustion the hard word is diagnostic, not a valid decode.
                    codeword_out <= core_fail ? hard_bits : corrected_word;
                    decode_fail <= core_fail;
                    done <= 1'b1;
                    state <= IDLE;
                end
                default: ;
            endcase
        end
    end
endmodule
