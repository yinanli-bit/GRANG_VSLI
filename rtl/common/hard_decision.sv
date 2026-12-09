`timescale 1ns/1ps
module hard_decision (
    input  logic [bch_config_pkg::N*bch_config_pkg::Q-1:0] llr_in,
    output logic [bch_config_pkg::N-1:0] hard_bits,
    output logic [bch_config_pkg::N*bch_config_pkg::Q-1:0] magnitudes
);
    import bch_config_pkg::*;
    for (genvar i = 0; i < N; i++) begin : g_llr
        wire [Q-1:0] value = llr_in[i*Q +: Q];//从第 i*Q 位开始，向高位方向取 Q 位，即 [i*Q+Q-1 : i*Q]
        // LLR = ln(P(y|1)/P(y|0)): zero is decided as 0.
        assign hard_bits[i] = !value[Q-1] && (|value);
        // Q-bit UNSIGNED output retains abs(-16)=16.
        assign magnitudes[i*Q +: Q] = value[Q-1] ? (~value + Q'(1)) : value;
    end
endmodule
