`timescale 1ns/1ps
module reliability_sorter_bitonic (
    input logic clk, rst, start,
    input logic [bch_config_pkg::N*bch_config_pkg::Q-1:0] magnitudes,
    output wire busy, done,
    output wire [bch_config_pkg::N*bch_config_pkg::INDEX_W-1:0] sorted_ind,
    output wire [bch_config_pkg::N*bch_config_pkg::R-1:0] sorted_h
);
    import bch_config_pkg::*;
    localparam int LENGTH=32, STAGES=5;
    //32输入网络具有5个 Stage 和15个 Layer
    localparam int KEY_W=1+Q+INDEX_W, ITEM_W=KEY_W+R;
    logic [STAGES:0] valid;
    logic [ITEM_W-1:0] stage_data [0:STAGES][0:LENGTH-1];
    wire accept=start && !busy && !rst;
    assign busy=|valid[STAGES-1:0];
    assign done=valid[STAGES];
    // Section V-C: log2(32)=5 REGISTERED bitonic merge stages. Stage k
    // contains k combinational compare layers, NOT k extra pipeline cycles.
    always_ff @(posedge clk) begin
        if (rst) valid<='0;
        else valid<={valid[STAGES-1:0],accept};
    end
    for (genvar i=0;i<LENGTH;i++) begin : g_input
        if (i<N) begin : g_valid
            always_ff @(posedge clk) begin
                if (accept) begin
                    //排序的时候比较的是前11 bit Key（不同位的权重不同，比较的优先级不同！正好是我们的规则优先级：相同幅度比索引）
                    //交换的是整个21 bit，保证原始索引和H列不会与LLR幅度发生错位。
                    stage_data[0][i]<={1'b0,magnitudes[i*Q +: Q],INDEX_W'(i),h_column(INDEX_W'(i))};
                end
            end
        end else begin : g_padding
            always_ff @(posedge clk) begin
                //凑2的幂次方，填充无效数据，保证排序网络的完整性
                if (accept) stage_data[0][i]<={1'b1,Q'(0),INDEX_W'(i),R'(0)};
            end
        end
    end
    // Key={invalid,magnitude,original_index}; H column travels in the same item.
    // An invalid padded item sorts after EVERY valid item, even abs(-16) ties. 

    for (genvar stage=1;stage<=STAGES;stage++) begin : g_stage//决定流水线阶段
        for (genvar layer=0;layer<=stage;layer++) begin : g_layer//每个stage内部的组合比较逻辑层数
            wire [ITEM_W-1:0] item [0:LENGTH-1];
            if (layer==0) begin : g_source //当前 Stage 的第0层连接上一级寄存器的输出
                for (genvar i=0;i<LENGTH;i++) begin : g_item
                    assign item[i]=stage_data[stage-1][i]; 
                end
            end else begin : g_compare_layer //每个比较层内部的并行CAS单元：16*(1+2+3+4+5)=240个比较器
                localparam int DISTANCE=1<<(stage-layer);
                for (genvar i=0;i<LENGTH;i++) begin : g_compare
                    localparam int PARTNER=i^DISTANCE;
                    if (i<PARTNER) begin : g_pair
                        localparam bit ASCENDING=((i & (1<<stage))==0);
                        wire [ITEM_W-1:0] left=g_layer[layer-1].item[i];
                        wire [ITEM_W-1:0] right=g_layer[layer-1].item[PARTNER];
                        wire swap=ASCENDING ? (left[R +: KEY_W]>right[R +: KEY_W]) : (left[R +: KEY_W]<right[R +: KEY_W]);
                        assign item[i]=swap ? right : left;
                        assign item[PARTNER]=swap ? left : right;
                    end
                end
            end
        end
        for (genvar i=0;i<LENGTH;i++) begin : g_register //当前stage的最后一层完成，锁存结果
            always_ff @(posedge clk) begin
                if (valid[stage-1]) stage_data[stage][i]<=g_layer[stage].item[i];
            end
        end
    end
    for (genvar i=0;i<N;i++) begin : g_output
        assign sorted_ind[i*INDEX_W +: INDEX_W]=stage_data[STAGES][i][R +: INDEX_W];
        assign sorted_h[i*R +: R]=stage_data[STAGES][i][0 +: R];
    end
endmodule
