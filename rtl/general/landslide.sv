`timescale 1ns/1ps
// Duffy Alg. 2, Riaz Fig. 6. Slide only the h-2 leading ranks.
// The two largest ranks are expanded in parallel by landslide_search.
module landslide (
    input logic clk, rst, start, stop, advance,
    input logic [6:0] n,
    input logic [5:0] lw_limit,
    input logic [3:0] hw_limit,
    output logic running,
    output logic [5:0] upper, residual,
    output logic [1:0] span,
    output general_pkg::prefix_t prefix, //当前前缀中的排名
    output wire band_end, final_band
);
    import general_pkg::*;
    logic [3:0] h; //当前搜索的 HW
    logic [5:0] triangle; //当前 HW 的最小 LW，即三角数
    logic [5:0] spare [3:HW]; //该位置及其右侧完成基础阶梯后剩余的重量
    logic [HW:3] movable; //当前槽位是否允许增加
    logic [3:0] pivot, level; //pivot为下一次 Landslide 发生的位置，level为pivot 更新后的排名
    logic [5:0] left; //完成此次移动后的剩余重量
    // spare[p] = U - sum(larger slot numbers) - p*x[p] - p*(p-1)/2.
    // Raising x[p] by one and rebuilding the minimal suffix costs p.
    for (genvar p=3; p<=HW; p++) begin : g_drop
        assign movable[p] = prefix[p]!=0 && spare[p]>=6'(p) &&
                            7'(prefix[p])+7'(p)<=n;
    end
    always_comb begin
        pivot=0;
        level=0;
        left=0;
        for (int p=HW; p>=3; p--) begin
            if (movable[p]) begin
                pivot=4'(p);
                level=prefix[p]+1'b1;
                left=spare[p]-6'(p);
            end
        end
    end

    wire [5:0] next_triangle=triangle+6'(h)+1'b1;
    wire more_h=h<hw_limit && next_triangle<=upper;
    assign band_end=!(|movable) && !more_h;
    assign final_band=upper==lw_limit;
    // Align full bands to the dense, high-LW end. Only the first
    // group is partial. For BAND=4 the modulus is just the low bits.
    wire [1:0] first_span=lw_limit[1:0]-2'd3;
    wire [5:0] next_upper=start ? 6'd3+6'(first_span) : upper+6'(BAND);

    assign residual=spare[3];
    always_ff @(posedge clk) begin
        if (rst || stop) running<=0;
        else if (start || (advance && band_end)) begin
            running<=start || !final_band;
            upper<=next_upper;
            span<=start ? first_span : 2'(BAND-1);
            h<=2;
            triangle<=3;
            prefix<='0;
            spare[3]<=next_upper-3;
        end else if (advance) begin
            if (!(|movable)) begin
                h<=h+1'b1;
                triangle<=next_triangle;
            end
            // Rightmost movable slot wins. All rebuilt ranks have the
            // same residual after subtracting their mandatory staircase.
            for (int p=3; p<=HW; p++) begin
                if (!(|movable)) begin
                    prefix[p]<=h>=4'(p-1) ? h+4'd2-4'(p) : 0;
                    spare[p]<=upper-next_triangle;
                end else if (pivot>=4'(p)) begin
                    prefix[p]<=level+pivot-4'(p);
                    spare[p]<=left;
                end
            end
        end
    end
endmodule
