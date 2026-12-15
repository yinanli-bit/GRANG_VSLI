`timescale 1ns/1ps
// One shared prefix covers LW=U-k for k=0..span. All candidates within
// one LW keep lexicographic order. Retire only after resolving earlier LW.
module landslide_search #(parameter int LANES=4) (
    input logic clk, rst, start,
    input logic [6:0] n,
    input logic [5:0] lw_limit, available,
    input logic [3:0] hw_limit,
    input general_pkg::column_t sc, selected_column,
    input logic selected,
    output logic done, fail,
    output general_pkg::pattern_t winner
);
    import general_pkg::*;
    prefix_t prefix;
    wire running, band_end, final_band, finish;
    wire [5:0] upper, residual;
    wire [1:0] span;
    wire advance;

    landslide gen_rows (.clk,.rst,.start,.stop(finish),.advance,.n,.lw_limit,.hw_limit,
                        .running,.upper,.span,.prefix,.residual,.band_end,.final_band);

    // Clip the base pair (x+1,x+2+residual) at the left edge so that
    // the largest rank of at least one LW fits n. Skip entire empty rows.
    wire [5:0] base=6'(prefix[3])+1'b1;
    wire [5:0] peak=base+1'b1+residual;
    wire [6:0] cap=n+7'(span);
    wire [5:0] shift=7'(peak)>cap ? peak-cap[5:0] : 0;
    wire sorted=available>=upper-1'b1 || 7'(available)==n;
    logic row_valid, row_end, row_last;
    logic [1:0] row_span;
    logic [5:0] lo, hi;
    prefix_t row_prefix;
    wire more=row_valid && 7'(lo)+7'(LANES)<n && hi>lo+6'(2*LANES);
    assign advance=running && sorted && !more;

    always_ff @(posedge clk) begin
        if (rst || finish) row_valid<=0;
        else if (more) begin
            lo<=lo+6'(LANES);
            hi<=hi-6'(LANES);
        end else begin
            row_valid<=advance;
            if (advance) begin
                lo<=base+shift;
                hi<=peak-shift;
                row_prefix<=prefix;
                row_span<=span;
                row_end<=band_end;
                row_last<=final_band;
            end
        end
    end

    // Broadcast the one selected column. Separate memories keep each
    // bank within the synthesizer's read-port limit. No reset or clearing:
    // available protects live ranks and rank zero is explicitly masked.
    (* ram_style="distributed" *) column_t low_bank [0:63], high_bank [0:63];
    (* ram_style="distributed" *) column_t prefix_bank [0:15];
    always_ff @(posedge clk) begin
        if (selected) begin
            low_bank[available+1'b1]<=selected_column;
            high_bank[available+1'b1]<=selected_column;
            if (available<15) prefix_bank[available[3:0]+1'b1]<=selected_column;
        end
    end

    typedef struct packed {
        prefix_t pref;
        logic [5:0] low, high;
        logic [1:0] delta;
        logic eob, last;
    } tag_t;
    tag_t rd, tag;
    logic read_valid, check;
    column_t low_tap [0:LANES-1], high_tap [0:LANES+BAND-2];
    column_t common, fold;
    always_comb begin
        fold=sc;
        for (int p=3; p<=HW; p++)
            if (row_prefix[p]!=0) fold^=prefix_bank[row_prefix[p]];
    end
    wire row_nonempty=lo<hi && 7'(lo)<n;
    wire issue=row_valid && row_nonempty;
    // An empty terminal row carries a fence, never a candidate.
    wire fence=row_valid && !more && row_end;
    logic [BAND-1:0][LANES-1:0] mask, hits;
    for (genvar d=0; d<LANES; d++) begin : g_pair
        always_ff @(posedge clk)
            if (issue) low_tap[d]<=low_bank[lo+6'(d)];
        for (genvar k=0; k<BAND; k++) begin : g_weight
            // Pair (lo+d, hi-d-k). Shared high tap depends only on d+k.
            always_ff @(posedge clk) begin
                mask[k][d]<=issue && ({1'b0,row_span}+3'd1)>3'(k) && hi>lo+6'(2*d+k) &&
                            7'(hi)<=n+7'(d+k);
                hits[k][d]<=mask[k][d] && (common==(low_tap[d]^high_tap[d+k]));
            end
        end
    end
    for (genvar j=0; j<LANES+BAND-1; j++) begin : g_high
        always_ff @(posedge clk)
            if (issue) high_tap[j]<=high_bank[hi-6'(j)];
    end
    always_ff @(posedge clk) begin
        if (rst || finish) begin
            read_valid<=0;
            check<=0;
        end else begin
            read_valid<=issue || fence;
            check<=read_valid;
        end
        if (issue) common<=fold;
        rd<={row_prefix,lo,hi,row_span,fence,row_last};
        tag<=rd;
    end

    logic pending;
    logic [1:0] best_k, k_hit;
    logic [$clog2(LANES)-1:0] lane;
    logic [LANES-1:0] best_lanes;
    prefix_t best_prefix;
    logic [5:0] best_hi, best_lo;
    always_comb begin
        k_hit=0;
        for (int k=0; k<BAND; k++)
            if (|hits[k]) k_hit=2'(k);
        lane=0;
        for (int d=LANES-1; d>=0; d--)
            if (best_lanes[d]) lane=$clog2(LANES)'(d);
        winner='0;
        winner[1]=best_hi-6'(best_k)-6'(lane);
        winner[2]=best_lo+6'(lane);
        for (int p=3; p<=HW; p++) winner[p]=6'(best_prefix[p]);
    end
    // Larger k means earlier LW. With equal k the older batch wins.
    wire found=|hits;
    assign finish=check && ((found && k_hit==tag.delta) ||
                            (tag.eob && (pending || found || tag.last)));
    always_ff @(posedge clk) begin
        if (rst) begin
            done<=0;
            pending<=0;
        end else begin
            done<=finish;
            if (start) pending<=0;
            if (check && found && (!pending || k_hit>best_k)) begin
                best_hi<=tag.high;
                best_lo<=tag.low;
                best_prefix<=tag.pref;
                best_k<=k_hit;
                best_lanes<=hits[k_hit];
                pending<=1;
            end
            if (finish) fail<=!(pending || found);
        end
    end
endmodule
