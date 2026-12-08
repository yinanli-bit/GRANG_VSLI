`timescale 1ns/1ps
module tb_frontend;
    import bch_config_pkg::*;
    `include "tb/vectors/vector_counts.svh"
    logic clk = 0;
    always #5 clk = ~clk;
    logic rst = 1, start = 0;
    logic [N*Q-1:0] llr_in;
    wire [N-1:0] hard_bits;
    wire [N*Q-1:0] magnitudes;
    wire [R-1:0] syndrome;
    wire busy, done;
    wire [N*INDEX_W-1:0] sorted_ind;
    wire [N*R-1:0] sorted_h;
    logic [N-1:0] held_hard, error_mask;
    wire [N-1:0] corrected_word;
    logic [N*Q-1:0] inputs [0:FRAME_COUNT-1];
    logic [505:0] expected [0:FRAME_COUNT-1];
    logic [92:0] decoded [0:FRAME_COUNT-1];
    string directory;
    integer cycles;
    hard_decision u_hard (.*);
    syndrome_calc u_syndrome (.word_in(hard_bits), .syndrome(syndrome));
    reliability_sorter dut (.*);
    word_generator u_word (.hard_bits(held_hard), .sorted_ind(sorted_ind),
                           .error_mask(error_mask), .corrected_word(corrected_word));

    initial begin
        if (!$value$plusargs("VECTORS=%s", directory)) directory = "tb/vectors";
        $readmemh({directory,"/llrs.mem"}, inputs);
        $readmemh({directory,"/frontend.mem"}, expected);
        $readmemh({directory,"/expected.mem"}, decoded);
        llr_in = '0;
        held_hard = '0;
        error_mask = '0;
        repeat (2) @(negedge clk);
        rst = 0;
        // Exercise every possible signed input and its unsigned magnitude.
        for (int value = -16; value <= 15; value++) begin
            for (int i = 0; i < N; i++) llr_in[i*Q +: Q] = Q'(value);
            #1;
            for (int i = 0; i < N; i++)
                if (hard_bits[i] !== (value > 0) ||
                    magnitudes[i*Q +: Q] !== Q'(value < 0 ? -value : value))
                    $fatal(1, "hard decision/magnitude value=%0d", value);
        end
        for (int frame = 0; frame < FRAME_COUNT; frame++) begin
            @(negedge clk);
            llr_in = inputs[frame];
            start = 1;
            #1;
            if ({syndrome,hard_bits} !== expected[frame][40:0])
                $fatal(1, "front end hard/sc mismatch frame=%0d", frame);
            held_hard = hard_bits;
            @(negedge clk);
            start = 0;
            // Inputs and busy-time start must not alter the captured sort data.
            llr_in = ~inputs[frame];
            cycles = 0;
            while (!done && cycles < 500) begin
                start = (cycles == 7);
                @(negedge clk);
                cycles++;
            end
            start = 0;
            if (!done || busy || cycles != 465)
                $fatal(1, "sorter termination/latency frame=%0d cycles=%0d", frame, cycles);
            if ({sorted_h,sorted_ind} !== expected[frame][505:41])
                $fatal(1, "sorted index/H mismatch frame=%0d", frame);
            error_mask = decoded[frame][92:62];
            #1;
            if (corrected_word !== decoded[frame][30:0])
                $fatal(1, "word mapping mismatch frame=%0d", frame);
            @(negedge clk);
            if (done) $fatal(1, "sorter done is not a pulse");
        end
        $display("FRONTEND frames=%0d sort_cycles=465 llr_values=32", FRAME_COUNT);
        $display("PASS tb_frontend");
        $finish;
    end
endmodule
