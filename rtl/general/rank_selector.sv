`timescale 1ns/1ps
// Exact streaming minimum, inspired by Riaz Fig. 4. Two registered
// reductions share hardware across ranks. Index is the tie breaker.
module rank_selector (
    input logic clk, rst, start, cancel,
    input logic [63:0] eligible,
    input logic [319:0] magnitudes,
    input logic [5:0] limit,
    output logic valid,
    output logic [5:0] position
);
    import general_pkg::*;
    typedef logic [Q+6:0] key_t; // {invalid, magnitude, original index}
    key_t leaves [0:N-1], local_min [0:7], best;
    logic [N-1:0] remaining;
    logic [5:0] left;
    typedef enum logic [1:0] {IDLE, LOCAL, GLOBAL} state_t;
    state_t state;

    function automatic key_t smaller(input key_t x, y);
        return x < y ? x : y;
    endfunction

    function automatic key_t minimum8(input key_t a,b,c,d,e,f,g,h);
        return smaller(smaller(smaller(a,b),smaller(c,d)),
                       smaller(smaller(e,f),smaller(g,h)));
    endfunction

    for (genvar i=0; i<N; i++) begin : g_key
        assign leaves[i] = {!remaining[i], magnitudes[i*Q +: Q], index_t'(i)};
    end
    for (genvar g=0; g<8; g++) begin : g_local
        localparam int I=8*g;
        always_ff @(posedge clk)
            if (state==LOCAL)
                local_min[g] <= minimum8(leaves[I],leaves[I+1],leaves[I+2],leaves[I+3],
                                         leaves[I+4],leaves[I+5],leaves[I+6],leaves[I+7]);
    end
    assign best = minimum8(local_min[0],local_min[1],local_min[2],local_min[3],
                           local_min[4],local_min[5],local_min[6],local_min[7]);

    always_ff @(posedge clk) begin
        if (rst || cancel) begin
            state <= IDLE;
            valid <= 0;
        end else begin
            valid <= 0;
            case (state)
                IDLE: if (start) begin
                    remaining <= eligible;
                    left <= limit;
                    state <= LOCAL;
                end
                LOCAL: state <= GLOBAL;
                GLOBAL: begin
                    position <= best[5:0];
                    remaining[best[5:0]] <= 0;
                    valid <= 1;
                    left <= left-1'b1;
                    state <= left==1 ? IDLE : LOCAL;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
