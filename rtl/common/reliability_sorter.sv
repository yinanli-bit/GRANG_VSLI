`timescale 1ns/1ps
//冒泡，升序
module reliability_sorter (
    input  logic clk,
    input  logic rst,
    input  logic start,
    input  logic [bch_config_pkg::N*bch_config_pkg::Q-1:0] magnitudes,
    output logic busy,
    output logic done,
    output logic [bch_config_pkg::N*bch_config_pkg::INDEX_W-1:0] sorted_ind,
    output logic [bch_config_pkg::N*bch_config_pkg::R-1:0] sorted_h
);
    import bch_config_pkg::*;
    logic [Q-1:0] magnitude [0:N-1];
    logic [INDEX_W-1:0] index [0:N-1];
    logic [R-1:0] column [0:N-1];
    logic [INDEX_W-1:0] pass, position;
    wire [INDEX_W-1:0] next_position = position + INDEX_W'(1);
    wire [INDEX_W-1:0] pass_end = INDEX_W'(N-2) - pass;
    wire swap_pair = (magnitude[position] > magnitude[next_position]) ||
                     ((magnitude[position] == magnitude[next_position]) &&
                      (index[position] > index[next_position]));

    for (genvar i = 0; i < N; i++) begin : g_outputs
        assign sorted_ind[i*INDEX_W +: INDEX_W] = index[i];
        assign sorted_h[i*R +: R] = column[i];
    end

    // One adjacent comparison per clock, N*(N-1)/2 clocks after loading.
    always_ff @(posedge clk) begin
        if (rst) begin
            busy <= 1'b0;
            done <= 1'b0;
            pass <= '0;
            position <= '0;
        end else begin
            done <= 1'b0;
            if (!busy) begin
                if (start) begin
                    for (int i = 0; i < N; i++) begin
                        magnitude[i] <= magnitudes[i*Q +: Q];
                        index[i] <= INDEX_W'(i);
                        column[i] <= h_column(INDEX_W'(i));
                    end
                    pass <= '0;
                    position <= '0;
                    busy <= 1'b1;
                end
            end else begin
                if (swap_pair) begin
                    magnitude[position] <= magnitude[next_position];
                    magnitude[next_position] <= magnitude[position];
                    index[position] <= index[next_position];
                    index[next_position] <= index[position];
                    column[position] <= column[next_position];
                    column[next_position] <= column[position];
                end
                if (position == pass_end) begin
                    position <= '0;
                    if (pass == INDEX_W'(N-2)) begin
                        busy <= 1'b0;
                        done <= 1'b1;
                    end else begin
                        pass <= pass + 1'b1;
                    end
                end else begin
                    position <= position + 1'b1;
                end
            end
        end
    end
endmodule
