`timescale 1ns/1ps
module orb_regs #(parameter int DEBOUNCE=1000000) (
    input logic clk, rst, commit,
    input logic [15:0] addr, read_addr,
    input logic [31:0] data,
    input logic [3:0] strb,
    output logic wr_fault, rd_fault,
    output logic [31:0] read_data,
    input logic key_n,
    output wire [3:0] led_n,
    output wire [127:0] trace_bus
);
    localparam logic [15:0] ID=0, VERSION=4, CMD=8, STATUS=12, HEADER=16, COLUMN=20,
        COUNT=24, LIMIT=28, CYCLES=32, LO=36, HI=40, GPIO=44, FIRST=64, LAST=100;
    logic [21:0] header;
    logic [6:0] count;
    logic [319:0] llr;
    logic [15:0] limit, elapsed, cycles;
    logic [63:0] result;
    logic [3:0] leds;
    logic active, finished, failed, invalid, illegal, timeout, pending;
    wire cfg_ready, h_ready, ready, busy, done, decode_fail, cfg_error;
    wire [63:0] codeword;
    wire locked=active || busy;
    wire fault=invalid || illegal || timeout;
    wire can_start=ready && !active && !fault;
    wire [31:0] mask={{8{strb[3]}},{8{strb[2]}},{8{strb[1]}},{8{strb[0]}}};
    wire [31:0] value=data & mask;
    wire wr=commit && |strb;
    wire cmd=wr && addr==CMD && strb[0];
    wire soft_reset=cmd && value[7:0]==1;
    wire clear_status=cmd && value[7:0]==2 && !locked;
    wire cfg_valid=cmd && value[7:0]==4 && !locked && !fault;
    wire h_valid=wr && addr==COLUMN && h_ready && (&strb[1:0]);
    wire start=cmd && value[7:0]==8 && can_start;
    wire ack=cmd && value[7:0]==16;
    wire expired=active && !done && elapsed==limit;
    wire wr_llr=addr>=FIRST && addr<=LAST && addr[1:0]==0;
    wire led_write=wr && addr==GPIO && strb[0];
    wire [9:0] status={pending,cfg_ready,h_ready,timeout,illegal,invalid,
                       failed,finished,locked,can_start};

    // Address/protection errors use SLVERR. Application errors are sticky
    // so that a rejected command does not cause a CPU data abort.
    always_comb begin
        case (addr)
            CMD, HEADER, COLUMN, LIMIT, GPIO: wr_fault=0;
            default: wr_fault=!wr_llr;
        endcase
        rd_fault=0;
        case (read_addr)
            ID:      read_data=32'h4f524238; // ORB8
            VERSION: read_data=32'h00010000;
            STATUS:  read_data=32'(status);
            HEADER:  read_data=32'(header);
            COUNT:   read_data=32'(count);
            LIMIT:   read_data=32'(limit);
            CYCLES:  read_data=32'(cycles);
            LO:      read_data=result[31:0];
            HI:      read_data=result[63:32];
            GPIO:    read_data=32'(leds);
            default: begin
                rd_fault=read_addr<FIRST || read_addr>LAST || read_addr[1:0]!=0;
                read_data=llr[32*read_addr[5:2] +: 32];
            end
        endcase
    end

    general_decoder #(.LANES(8)) decoder (
        .clk, .rst(rst || soft_reset || expired || cfg_error), .cfg_valid, .cfg_ready, .cfg_error,
        .cfg_n(header[6:0]), .cfg_r(header[11:7]), .cfg_lw(header[17:12]), .cfg_hw(header[21:18]),
        .h_valid, .h_ready, .h_column(data[15:0]), .start, .ready, .busy,
        .llr_in(llr), .done, .decode_fail, .codeword_out(codeword)
    );

    always_ff @(posedge clk) begin
        if (rst || soft_reset) begin
            header <= 0;
            count <= 0;
            llr <= 0;
            limit <= 4095;
            elapsed <= 0;
            active <= 0;
            finished <= 0;
            failed <= 0;
            invalid <= 0;
            illegal <= 0;
            timeout <= 0;
            cycles <= 0;
            result <= 0;
        end else begin
            if (clear_status) begin
                invalid <= 0;
                illegal <= 0;
                timeout <= 0;
            end
            if (cfg_error) invalid <= 1;
            if (cmd && !(clear_status || cfg_valid || start || ack || value[7:0]==0))
                illegal <= 1;
            if (wr && addr==COLUMN && !h_valid) illegal <= 1;
            if (wr && (addr==HEADER || addr==LIMIT || wr_llr)) begin
                if (locked) illegal <= 1;
                else if (addr==HEADER) header <= (header & ~mask[21:0]) | value[21:0];
                else if (addr==LIMIT) limit <= (limit & ~mask[15:0]) | value[15:0];
                else for (int i=0; i<10; i++)
                    if (addr[5:2]==4'(i))
                        llr[i*32 +: 32] <= (llr[i*32 +: 32] & ~mask) | value;
            end
            if (cfg_valid) count <= 0;
            if (h_valid) count <= count+1'b1;
            if (start || clear_status || cfg_valid) begin
                finished <= 0;
                failed <= 0;
            end
            // C counts edges from the accepted START to assertion of DONE.
            // DONE is sampled one edge later, matching the frozen BIST.
            if (start) begin
                active <= 1;
                elapsed <= 0;
            end else if (active) begin
                if (done) begin
                    result <= codeword;
                    cycles <= elapsed;
                    failed <= decode_fail;
                    finished <= 1;
                    active <= 0;
                end else if (expired) begin
                    active <= 0;
                    count <= 0;
                    timeout <= 1;
                end else elapsed <= elapsed+1'b1;
            end
        end
    end

    // Key crossing and debounce. Disarm even a partially debounced press
    // during RUN. Re-arm only after a stable release.
    (* ASYNC_REG="TRUE" *) logic [1:0] sync;
    localparam int W=$clog2(DEBOUNCE+1);
    logic [W-1:0] stable;
    logic armed;
    wire running=leds[1] || (led_write && data[1]) || active;
    assign led_n=~leds;
    always_ff @(posedge clk) begin
        if (rst) begin
            sync <= '1;
            leds <= 0;
            stable <= 0;
            armed <= 0;
            pending <= 0;
        end else begin
            sync <= {sync[0],key_n};
            if (led_write) leds <= data[3:0];
            if (ack || running || soft_reset) pending <= 0;
            if (running) begin
                stable <= 0;
                armed <= 0;
            end else if (sync[1]!=armed) begin
                if (stable==W'(DEBOUNCE-1)) begin
                    armed <= sync[1];
                    if (armed && !soft_reset) pending <= 1;
                    stable <= 0;
                end else stable <= stable+1'b1;
            end else stable <= 0;
        end
    end

    assign trace_bus={codeword,elapsed,count,addr,wr_fault,leds,status,commit,
        cfg_valid,cfg_ready,h_valid,h_ready,start,ready,busy,done,decode_fail};
endmodule
