`timescale 1ns/1ps
// Generate ascending (LW, HW, smallest ranks, second largest rank).
// a=lambda4, b=lambda3; zero denotes an absent rank. Each row has
// lambda1 + lambda2 = t, with b < lambda2 < t/2. No candidate ROM.

/*
    Row：固定 m、a、b 后的全部合法候选
    Window：Row 内连续 P 个物理槽位的一批候选，一个 Window 对应一次装载和并行检查。
    Lane：Window 内的一条并行校验电路
    当前批次由 (m,a,b,j_0) 决定
*/
module partition_rows #(parameter int LANES=4) (
    //LANES：每个窗口包含的物理校验通道数
    input logic clk, rst, start, stop,
    input logic [6:0] n,
    input logic [5:0] lw_limit, available,
    input logic [2:0] hw_limit,
    output wire issue, last,
    output logic [5:0] m, j0, //m：当前LW，j0：当前窗口中较小整数的起始排名
    output logic [3:0] a, b, //a=lambda4, b=lambda3
    output wire [5:0] high //当前窗口中较大整数的排名
);
    logic running;
    logic [5:0] next_m, next_j;
    logic [3:0] next_a, next_b;
    wire [5:0] t = m - 6'(a) - 6'(b);
    assign high = t - j0;
    // Before LW=m, at most min(n,m-1) sorted columns are required.
    assign issue = running && ({1'b0,available}==n || available>=m-1'b1);
    assign last = next_m > lw_limit;

    always_comb begin
        next_m=m;
        next_a=a;
        next_b=b;
        if (int'(t) > 2*(int'(j0)+LANES)) begin
            next_j = j0 + 6'(LANES);
        end else begin
            // Next b requires at least b+1,b+2,b+3 in addition to a.
            if (hw_limit>=3 && int'(m)>=int'(a)+3*int'(b)+6)
                next_b = b+1'b1;
            else if (hw_limit>=4 && int'(m)>=4*int'(a)+10) begin
                next_a = a+1'b1;
                next_b = a+4'd2;
            end else begin
                next_m = m+1'b1;
                next_a = 0;
                next_b = 0;
            end
            // Start at the aligned block containing b+1 (4 or 19 lanes).
            next_j = 6'(1+(int'(next_b)/LANES)*LANES);
        end
    end

    always_ff @(posedge clk) begin
        if (rst || stop) running <= 0;
        else if (start) begin
            running <= 1;
            m <= 3;
            a <= 0;
            b <= 0;
            j0 <= 1;
        end else if (issue) begin
            running <= !last;
            m <= next_m;
            a <= next_a;
            b <= next_b;
            j0 <= next_j;
        end
    end
endmodule
