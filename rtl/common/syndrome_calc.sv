`timescale 1ns/1ps
module syndrome_calc (
    input  logic [bch_config_pkg::N-1:0] word_in,
    output logic [bch_config_pkg::R-1:0] syndrome
);
    import bch_config_pkg::*;
    always_comb begin
        syndrome = '0;
        for (int i = 0; i < N; i++)
            syndrome = syndrome ^ (h_column(INDEX_W'(i)) & {R{word_in[i]}});
    end
endmodule
