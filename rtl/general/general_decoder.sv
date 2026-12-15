`timescale 1ns/1ps
// Configuration transaction: one header, then n H columns, original bit 0 first.
// The same matrix serves any number of frames until reset or a new header.
module general_decoder #(parameter int LANES=4) (
    input logic clk, rst,
    input logic cfg_valid,
    output wire cfg_ready,
    output logic cfg_error,
    input logic [6:0] cfg_n,
    input logic [4:0] cfg_r,
    input logic [5:0] cfg_lw,
    input logic [3:0] cfg_hw,
    input logic h_valid,
    output wire h_ready,
    input logic [15:0] h_column,
    input logic start,
    output wire ready, busy,
    input logic [319:0] llr_in,
    output logic done, decode_fail,
    output logic [63:0] codeword_out
);
    import general_pkg::*;
    typedef enum logic [2:0] {IDLE, LOAD, ZERO, SINGLE, PICK, SEARCH, CORRECT} state_t;
    state_t state;
    column_t H [0:N-1], row_mask, sc;
    logic configured;
    logic [6:0] n;
    logic [5:0] lw_limit;
    logic [3:0] hw_limit;
    logic [5:0] capacity;
    index_t write_index;
    logic [N-1:0] active, hard_bits;
    logic [N*Q-1:0] magnitudes;
    wire [N-1:0] match;
    column_t syndrome;
    wire header_ok = cfg_n>=2 && cfg_n<=7'(N) && cfg_r>=1 && cfg_r<=5'(R) &&
                     7'(cfg_r)<cfg_n && cfg_hw>=1 && cfg_hw<=4'(HW) && cfg_lw>=1 && cfg_lw<=6'(LW);
    assign cfg_ready = !rst && state==IDLE;
    assign h_ready = !rst && state==LOAD;
    assign ready = cfg_ready && configured && !cfg_valid;
    assign busy = state!=IDLE;

    // Inactive hard bits and high parity rows contribute zero, including
    // after a shorter matrix replaces a longer one.
    always_comb begin
        syndrome='0;
        for (int i=0; i<N; i++)
            syndrome ^= H[i] & {R{hard_bits[i]}};
    end
    for (genvar i=0; i<N; i++) begin : g_input
        wire [Q-1:0] x=llr_in[i*Q +: Q];
        always_ff @(posedge clk) begin
            if (cfg_valid && cfg_ready && header_ok) active[i] <= cfg_n>i;
            if (ready && start) begin
                hard_bits[i] <= active[i] && !x[Q-1] && (|x);
                magnitudes[i*Q +: Q] <= x[Q-1] ? (~x+Q'(1)) : x;
            end
        end
        assign match[i] = active[i] && H[i]==sc;
    end

    // ABBAS_SCHEDULE checks ALL active singles first. With duplicate H
    // columns, selecting the minimum over matches preserves rank priority.
    wire any_single = |match;
    wire multi = hw_limit>=2 && lw_limit>=3;
    wire select_start = state==SINGLE && (any_single || multi);
    // Register the 64-way match reduction before initializing Landslide.
    // This cycle is hidden by the selector's LOCAL/GLOBAL reduction.
    logic search_start;
    always_ff @(posedge clk)
        search_start <= !rst && state==SINGLE && !any_single && multi;
    wire [5:0] prefix_len = n<7'(lw_limit) ? n[5:0] : lw_limit-1'b1;
    wire selected, search_done, search_fail;
    wire [5:0] position;
    pattern_t winner, remaining;
    logic [5:0] available;
    index_t ind [0:63];
    rank_selector sorter (.clk, .rst, .start(select_start), .cancel(search_done),
        .eligible(any_single ? match : active), .magnitudes,
        .limit(any_single ? 6'd1 : prefix_len), .valid(selected), .position);
    landslide_search #(.LANES(LANES)) core (.clk, .rst, .start(search_start), .n,
        .lw_limit, .hw_limit, .available, .sc, .selected, .selected_column(H[position]),
        .done(search_done), .fail(search_fail), .winner);

    // Fold inverse mapping into two addresses per cycle, only on success.
    wire [63:0] flip_a=64'd1 << ind[remaining[1]];
    wire [63:0] flip_b=remaining[2]==0 ? 0 : 64'd1 << ind[remaining[2]];
    // During H load accumulate min(LW_MAX, n+(n-1)+...+(n-h+1)).
    wire [7:0] bound=8'(capacity)+8'(n)-8'(write_index);

    always_ff @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            configured <= 0;
            cfg_error <= 0;
            done <= 0;
            decode_fail <= 0;
            codeword_out <= '0;
            available <= 0;
        end else begin
            done <= 0;
            cfg_error <= 0;
            case (state)
                IDLE: if (cfg_valid) begin
                    cfg_error <= !header_ok;
                    if (header_ok) begin
                        n <= cfg_n;
                        row_mask <= {R{1'b1}} >> (R-int'(cfg_r));
                        lw_limit <= cfg_lw;
                        hw_limit <= cfg_n<7'(cfg_hw) ? cfg_n[3:0] : cfg_hw;
                        capacity <= 0;
                        write_index <= 0;
                        configured <= 0;
                        state <= LOAD;
                    end
                end else if (ready && start) begin
                    codeword_out <= '0;
                    decode_fail <= 0;
                    lw_limit <= capacity;
                    available <= 0;
                    state <= ZERO;
                end
                LOAD: if (h_valid) begin
                    if (write_index<6'(hw_limit))
                        capacity <= bound>=8'(lw_limit) ? lw_limit : bound[5:0];
                    H[write_index] <= h_column & row_mask;
                    write_index <= write_index+1'b1;
                    if (7'(write_index)+7'd1==n) begin
                        configured <= 1;
                        state <= IDLE;
                    end
                end
                ZERO: if (syndrome=='0) begin
                    codeword_out <= hard_bits;
                    done <= 1;
                    state <= IDLE;
                end else begin
                    sc <= syndrome;
                    state <= SINGLE;
                end
                SINGLE: if (any_single) state <= PICK;
                        else if (multi) state <= SEARCH;
                        else begin
                            decode_fail <= 1;
                            codeword_out <= hard_bits;
                            done <= 1;
                            state <= IDLE;
                        end
                PICK: if (selected) begin
                    codeword_out <= hard_bits ^ (64'd1 << position);
                    done <= 1;
                    state <= IDLE;
                end
                SEARCH: begin
                    if (selected) begin
                        ind[available+1'b1] <= position;
                        available <= available+1'b1;
                    end
                    if (search_done) begin
                        codeword_out <= hard_bits;
                        if (search_fail) begin
                            decode_fail <= 1;
                            done <= 1;
                            state <= IDLE;
                        end else begin
                            remaining <= winner;
                            state <= CORRECT;
                        end
                    end
                end
                CORRECT: begin
                    codeword_out <= codeword_out ^ flip_a ^ flip_b;
                    remaining <= remaining >> 12;
                    if (remaining[3]==0) begin
                        done <= 1;
                        state <= IDLE;
                    end
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
