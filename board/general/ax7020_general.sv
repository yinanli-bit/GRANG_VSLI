`timescale 1ns/1ps
module ax7020_general #(parameter int LANES=8) (
    input logic sys_clk, reset_n,
    output wire [3:0] led_n
);
    `include "tb/general/vectors/counts.svh"
    (* ASYNC_REG="TRUE" *) logic [1:0] reset_pipe=0;
    always_ff @(posedge sys_clk) reset_pipe <= {reset_pipe[0],reset_n};
    wire rst=!reset_pipe[1];

    // Narrow commands and wide frame data have different lifetimes and
    // depths. FETCH reads both in parallel, preserving the original II.
    localparam int PC_W=$clog2(WORDS);
    (* rom_style="block" *) logic [23:0] control [0:WORDS-1];
    (* rom_style="block" *) logic [384:0] payload [0:FRAMES-1];
    logic [23:0] command;
    logic [384:0] frame;
    logic [PC_W-1:0] pc;
    logic [9:0] frames, passed, failed, decode_failures;
    typedef enum logic [1:0] {FETCH, SEND, WAIT_RESULT, HALT} state_t;
    state_t state;
    initial begin
        $readmemh("control.mem",control);
        $readmemh("payload.mem",payload);
    end
    always_ff @(posedge sys_clk) begin
        if (state==FETCH) begin
            command <= control[pc];
            if (frames<10'(FRAMES)) frame <= payload[frames];
        end
    end

    wire [1:0] op=command[23:22]; // header, H column, frame, stop
    wire cfg_valid=state==SEND && op==0;
    wire h_valid=state==SEND && op==1;
    wire start=state==SEND && op==2;
    wire cfg_ready, h_ready, ready, busy, done, decode_fail, cfg_error;
    wire [63:0] codeword_out;
    logic [4:0] configs;
    logic [15:0] cycles, last_cycles, max_cycles;
    logic [31:0] total_cycles;
    logic [64:0] actual, expected;
    logic timed_out, config_fault;
    wire match={decode_fail,codeword_out}==frame[384:320];
    wire complete=state==HALT;
    wire running=!rst && !complete;
    wire bad=timed_out || config_fault || failed!=0;
    wire all_passed=complete && !bad && frames==10'(FRAMES) && passed==frames &&
                    configs==5'(CONFIGS) && decode_failures==10'(FAILURES);

    general_decoder #(.LANES(LANES)) u_decoder (
        .clk(sys_clk), .rst, .cfg_valid, .cfg_ready, .cfg_error, .cfg_n(command[6:0]),
        .cfg_r(command[11:7]), .cfg_lw(command[17:12]), .cfg_hw(command[21:18]),
        .h_valid, .h_ready, .h_column(command[15:0]), .start, .ready, .busy,
        .llr_in(frame[319:0]), .done, .decode_fail, .codeword_out
    );

    always_ff @(posedge sys_clk) begin
        if (rst) begin
            state <= FETCH;
            pc <= 0;
            frames <= 0;
            passed <= 0;
            failed <= 0;
            decode_failures <= 0;
            configs <= 0;
            cycles <= 0;
            last_cycles <= 0;
            max_cycles <= 0;
            total_cycles <= 0;
            actual <= 0;
            expected <= 0;
            timed_out <= 0;
            config_fault <= 0;
        end else if (cfg_error) begin
            config_fault <= 1;
            state <= HALT;
        end else case (state)
            FETCH: begin
                cycles <= 0;
                state <= SEND;
            end
            SEND: begin
                // Commands are synchronous. A refused command implies lost
                // configuration or an unexpected decoder state.
                if (op==3) state <= HALT;
                else if ((cfg_valid && cfg_ready) || (h_valid && h_ready)) begin
                    if (cfg_valid) configs <= configs+1'b1;
                    pc <= pc+1'b1;
                    state <= FETCH;
                end else if (start && ready) state <= WAIT_RESULT;
                else begin
                    config_fault <= 1;
                    state <= HALT;
                end
            end
            WAIT_RESULT: if (done) begin
                frames <= frames+1'b1;
                if (match) passed <= passed+1'b1;
                else failed <= failed+1'b1;
                if (decode_fail) decode_failures <= decode_failures+1'b1;
                actual <= {decode_fail,codeword_out};
                expected <= frame[384:320];
                last_cycles <= cycles;
                if (cycles>max_cycles) max_cycles <= cycles;
                total_cycles <= total_cycles+32'(cycles);
                pc <= pc+1'b1;
                state <= FETCH;
            end else if (cycles==4095) begin
                timed_out <= 1;
                state <= HALT;
            end else cycles <= cycles+1'b1;
            HALT: ;
        endcase
    end
    assign led_n=~{bad || (complete && !all_passed),all_passed,complete,running};
    (* MARK_DEBUG="TRUE" *) wire [15:0] debug_control =
        {config_fault,timed_out,bad,all_passed,complete,running,cfg_valid,cfg_ready,
         h_valid,h_ready,start,ready,busy,done,decode_fail,rst};
    (* MARK_DEBUG="TRUE" *) wire [44:0] debug_counts =
        {configs,decode_failures,failed,passed,frames};
    (* MARK_DEBUG="TRUE" *) wire [79:0] debug_cycles =
        {total_cycles,max_cycles,last_cycles,cycles};
    (* MARK_DEBUG="TRUE" *) wire [64:0] debug_actual=actual;
    (* MARK_DEBUG="TRUE" *) wire [64:0] debug_expected=expected;
endmodule
