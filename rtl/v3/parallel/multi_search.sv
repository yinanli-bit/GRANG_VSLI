`timescale 1ns/1ps
// Spatially expand all 331 multi-bit tests. No runtime candidate addresses.
// Sorted rank 19 is the largest possible multi-bit rank (19+1=20).
module multi_search (
    input logic clk, rst, start,
    input logic [bch_config_pkg::R-1:0] sc,
    input logic [bch_config_pkg::N*bch_config_pkg::R-1:0] sorted_h,
    output logic done, decode_fail,
    output wire [bch_config_pkg::N-1:0] error_mask
);
    import bch_config_pkg::*;
    localparam int WIDTH=LW_MAX-1, COUNT=331, GROUP=16, GROUPS=(COUNT+GROUP-1)/GROUP;
    typedef logic [WIDTH-1:0] mask_t;

    // Elaboration only. Increasing (m,a,b,j) gives ABBAS_SCHEDULE order:
    // a=b=0 pairs; a=0,b>0 triples; a>0,b>0 quadruples.
    function automatic logic [COUNT*WIDTH-1:0] connections();
        int k;
        mask_t mask;
        k=0;
        connections='0;
        for (int m=3; m<=LW_MAX; m++)
            for (int a=0; a<=3; a++)
                for (int b=0; b<=5; b++)
                    for (int j=b+1; j<=9; j++)
                        if ((a==0 || b!=0) && m>4*a+2*j+b) begin
                            mask='0;
                            mask[m-3*a-j-b-1]=1;
                            mask[j+a-1]=1;
                            if (b!=0) mask[b+a-1]=1;
                            if (a!=0) mask[a-1]=1;
                            connections[k*WIDTH +: WIDTH]=mask;
                            k++;
                        end
    endfunction
    localparam logic [COUNT*WIDTH-1:0] WIRING=connections();

    logic [COUNT-1:0] hits;
    logic [GROUPS-1:0] group_hit;
    mask_t group_mask [0:GROUPS-1];
    logic local_valid, global_valid;
    mask_t result, selected;
    assign error_mask=N'(result);

    for (genvar g=0; g<GROUPS; g++) begin : g_group
        localparam int SIZE=(g+1)*GROUP<=COUNT ? GROUP : COUNT-g*GROUP;
        wire [SIZE-1:0] match=hits[g*GROUP +: SIZE];
        // x & -x isolates the first hit, with zero mapping to zero.
        wire [SIZE-1:0] first=match & (~match + 1'b1); //保留候选编号最小的
        mask_t winner;
        for (genvar i=0; i<SIZE; i++) begin : g_lane
            localparam int K_LANE=g*GROUP+i;
            localparam mask_t MASK=WIRING[K_LANE*WIDTH +: WIDTH];
            logic [R-1:0] check;
            always_comb begin
                check=sc;
                for (int r=0; r<WIDTH; r++)
                    if (MASK[r]) check ^= sorted_h[r*R +: R];
            end
            always_ff @(posedge clk)
                if (start) hits[K_LANE] <= check=='0;
        end
        always_comb begin
            winner='0;
            for (int i=0; i<SIZE; i++)
                winner |= {WIDTH{first[i]}} & WIRING[(g*GROUP+i)*WIDTH +: WIDTH];
        end
        always_ff @(posedge clk) begin
            if (local_valid) begin
                group_mask[g] <= winner;
                group_hit[g] <= |match;
            end
        end
    end

    wire [GROUPS-1:0] first_group=group_hit & (~group_hit + 1'b1);
    always_comb begin
        selected='0;
        for (int g=0; g<GROUPS; g++)
            selected |= {WIDTH{first_group[g]}} & group_mask[g];
    end
    always_ff @(posedge clk) begin
        if (rst) begin
            local_valid <= 0;
            global_valid <= 0;
            done <= 0;
            decode_fail <= 0;
            result <= '0;
        end else begin
            local_valid <= start;
            global_valid <= local_valid;
            done <= global_valid;
            if (global_valid) begin
                decode_fail <= !(|group_hit);
                result <= selected;
            end
        end
    end
endmodule
