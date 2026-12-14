`timescale 1ns/1ps
module partition_scheduler (
    input logic clk, rst, start, stop,
    output wire busy, check_zero, check_single, load_windows, check_batch, exhausted,
    output logic advance_lw,
    output logic [bch_config_pkg::LW_W-1:0] lw,
    output logic [abbas_config_pkg::FOLD_W-1:0] fold
);
    import bch_config_pkg::*;
    import abbas_config_pkg::*;
    typedef enum logic [2:0] {IDLE,ZERO,SINGLE,LOAD,CHECK,FINISH} state_t;
    state_t state,next_state;
    logic [LW_W-1:0] next_lw;
    logic [FOLD_W-1:0] next_fold;
    assign busy=(state!=IDLE);
    assign check_zero=(state==ZERO);
    assign check_single=(state==SINGLE);
    assign load_windows=(state==LOAD);
    assign check_batch=(state==CHECK);
    assign exhausted=(state==FINISH);
    // STRICT_LW: single(m), parallel HW2/3(m), then HW4 with a=1,2,...
    // Fig.9 needs 4*a+6<=m. LOAD is explicit engineering preparation latency;
    // the combinational XOR/NOR/priority path itself has no pipeline registers.

    //SIGLE->LOAD->CHECK->SIGLE：不同LW之间循环
    //LOAD->CHECK->LOAD：同一LW不同FOLD之间循环
    always_comb begin
        next_state=state; next_lw=lw; next_fold=fold; advance_lw=1'b0;
        if (stop) next_state=IDLE;
        else case (state)
            IDLE: if (start) begin next_state=ZERO; next_lw=LW_W'(1); next_fold='0; end
            ZERO: next_state=SINGLE;
            SINGLE: if (lw>=LW_W'(3)) next_state=LOAD;
                    else begin next_lw=lw+1'b1; advance_lw=1'b1; end
            LOAD: next_state=CHECK;
            CHECK: if (fold==0 && lw>=LW_W'(10)) begin
                next_fold=FOLD_W'(1); next_state=LOAD;
            end else if (fold!=0 && 4*(int'(fold)+1)+6<=int'(lw)) begin
                next_fold=fold+1'b1; next_state=LOAD;
            end else if (lw<LW_W'(LW_MAX)) begin
                next_lw=lw+1'b1; next_fold='0; advance_lw=1'b1; next_state=SINGLE;
            end else next_state=FINISH;
            FINISH: next_state=IDLE;
            default: ;
        endcase
    end
    always_ff @(posedge clk) begin
        if (rst) begin state<=IDLE; lw<='0; fold<='0; end
        else begin state<=next_state; lw<=next_lw; fold<=next_fold; end
    end
endmodule
