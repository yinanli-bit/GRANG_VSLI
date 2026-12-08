`timescale 1ns/1ps
module word_generator (
    input  logic [bch_config_pkg::N-1:0] hard_bits,
    input  logic [bch_config_pkg::N*bch_config_pkg::INDEX_W-1:0] sorted_ind,
    input  logic [bch_config_pkg::N-1:0] error_mask,
    output logic [bch_config_pkg::N-1:0] corrected_word
);
    import bch_config_pkg::*;
    always_comb begin
        corrected_word = hard_bits;
        for (int rank = 0; rank < N; rank++)
            if (error_mask[rank])
                // Mask slot rank is 0-based; ind returns an original 0-based bit.
                corrected_word[sorted_ind[rank*INDEX_W +: INDEX_W]] =
                    ~hard_bits[sorted_ind[rank*INDEX_W +: INDEX_W]];
    end
endmodule
