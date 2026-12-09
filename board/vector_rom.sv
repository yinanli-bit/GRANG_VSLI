`timescale 1ns/1ps
module vector_rom (
    input  logic clk,
    input  logic [board_config_pkg::FRAME_W-1:0] address,
    output logic [bch_config_pkg::N*bch_config_pkg::Q-1:0] llrs,
    output logic [board_config_pkg::RESULT_W-1:0] expected_result
);
    import bch_config_pkg::*;
    import board_config_pkg::*;
    // Vivado initializes inferred block ROM from the checked-in memory image.
    (* rom_style = "block" *) logic [N*Q+RESULT_W-1:0] memory [0:FRAME_COUNT-1];
    initial $readmemh("frames.mem", memory);
    always_ff @(posedge clk)
        {expected_result, llrs} <= memory[address];
endmodule
