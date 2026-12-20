`timescale 1ns/1ps
module odd_even_sorter (
    input logic clk, rst, start,
    input logic [bch_config_pkg::N*bch_config_pkg::Q-1:0] magnitudes,
    output logic busy, done,
    output wire [bch_config_pkg::N*bch_config_pkg::INDEX_W-1:0] sorted_ind,
    output wire [bch_config_pkg::N*bch_config_pkg::R-1:0] sorted_h
);
    import bch_config_pkg::*;
    // Two adjacent compare layers per tick. 16 passes cover 31 phases;
    // the last odd phase acts on an already sorted vector.
    localparam int PASSES = (N+1)/2;
    typedef logic [Q+INDEX_W-1:0] key_t;
    key_t keys [0:N-1], even [0:N-1], odd [0:N-1];//keys为时序寄存器，保存上一轮结果。even和odd为组合信号，保存偶数/奇数位置比较结果。
    logic [$clog2(PASSES)-1:0] pass;

    always_comb begin
        //同一个 Phase 中的15个比较单元并行工作，even与odd串联工作
        for (int i=0; i<N-1; i+=2) begin
            {even[i],even[i+1]} = (keys[i] > keys[i+1]) ?
                {keys[i+1],keys[i]} : {keys[i],keys[i+1]};
        end
        even[N-1] = keys[N-1];
        odd[0] = even[0];
        for (int i=1; i<N-1; i+=2) begin
            {odd[i],odd[i+1]} = (even[i] > even[i+1]) ?
                {even[i+1],even[i]} : {even[i],even[i+1]};
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            busy <= 0;
            done <= 0;
            pass <= '0;
        end else begin
            done <= 0;
            if (start && !busy) begin
                for (int i=0; i<N; i++)
                    keys[i] <= {magnitudes[i*Q +: Q], INDEX_W'(i)};
                busy <= 1;
                pass <= '0;
            end else if (busy) begin
                for (int i=0; i<N; i++) keys[i] <= odd[i];
                pass <= pass + 1'b1;
                if (int'(pass) == PASSES-1) begin
                    busy <= 0;
                    done <= 1;
                end
            end
        end
    end

    // H is fixed. Decode a five-bit index only after sorting the narrow keys.
    function automatic logic [N*R-1:0] columns();
        for (int i=0; i<N; i++) columns[i*R +: R] = h_column(INDEX_W'(i));
    endfunction
    localparam logic [N*R-1:0] H = columns();
    for (genvar i=0; i<N; i++) begin : g_output
        wire [INDEX_W-1:0] index = keys[i][INDEX_W-1:0];
        assign sorted_ind[i*INDEX_W +: INDEX_W] = index;
        assign sorted_h[i*R +: R] = H[index*R +: R];
    end
endmodule
