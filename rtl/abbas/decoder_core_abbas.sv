`timescale 1ns/1ps
module decoder_core_abbas (
    input logic clk, rst, start,
    input logic [bch_config_pkg::R-1:0] sc,
    input logic [bch_config_pkg::N*bch_config_pkg::R-1:0] sorted_h,
    output wire busy,
    output logic done, decode_fail,
    output logic [bch_config_pkg::N-1:0] error_mask
);
    import bch_config_pkg::*;
    import abbas_config_pkg::*;
    logic [R-1:0] sc_reg;
    logic [N*R-1:0] single_shift;
    wire check_zero,check_single,load_windows,check_batch,exhausted,advance_lw;
    wire [LW_W-1:0] lw;
    wire [FOLD_W-1:0] fold;
    wire [PAIR_SLOTS*R-1:0] sr1,sr2;
    wire [THIRD_SLOTS*R-1:0] sr3;
    wire [R-1:0] s_comp;
    wire [LANES-1:0] lane_valid,lane_hit;
    wire array_hit;
    wire [BUS_W-1:0] winning_bus;//b
    wire [SLOT_W-1:0] winning_slot;//j
    wire [N-1:0] batch_mask;
    wire check_hit=(check_zero && sc_reg=='0) ||
                   (check_single && single_shift[0 +: R]==sc_reg) || (check_batch && array_hit);
    partition_scheduler scheduler (.clk(clk),.rst(rst),.start(start),.stop(check_hit),.*);
    syndrome_windows windows (.load(load_windows),.sc(sc_reg),.*);
    xor_bus_array array (.s_comp(s_comp),.*);
    abbas_priority_encoder encoder (.hit(array_hit),.error_mask(batch_mask),.*);
    // The source H columns remain stable while busy, matching the V1 core ABI.
    // The V2a single-bit source is a shift register: s_m is always a fixed tap.
    always_ff @(posedge clk) begin
        if (rst) begin
            done<=1'b0; decode_fail<=1'b0; error_mask<='0;
            sc_reg<='0; single_shift<='0;
        end else begin
            done<=1'b0;
            if (!busy && start) begin
                sc_reg<=sc; single_shift<=sorted_h; error_mask<='0; decode_fail<=1'b0;
            end else if (check_hit) begin
                done<=1'b1;
                if (check_single) error_mask<=N'(1)<<(int'(lw)-1);
                else if (check_batch) error_mask<=batch_mask;
            end else if (exhausted) begin
                done<=1'b1; decode_fail<=1'b1;
            end
            if (advance_lw) single_shift<=single_shift>>R;
        end
    end
endmodule
