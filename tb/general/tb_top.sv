`timescale 1ns/1ps
module tb_top;
    `include "tb/general/vectors/counts.svh"
    localparam int P=`LANES;
    logic clk=0,rst=1,start=0,cfg_valid=0,h_valid=0;
    always #5 clk=~clk;
    logic [6:0] cfg_n;
    logic [4:0] cfg_r;
    logic [5:0] cfg_lw;
    logic [3:0] cfg_hw;
    logic [15:0] h_column;
    logic [319:0] llr_in;
    wire cfg_ready,h_ready,ready,busy,cfg_error,done,decode_fail;
    wire [63:0] codeword_out;
    logic [386:0] rom [0:WORDS-1];
    logic [463:0] meta [0:FRAMES-1];
    logic [63:0] rank_mask;
    // Mask delayed in simulation only to align with registered hit bits.
    logic [general_pkg::BAND*P-1:0] enabled;
    always @(posedge clk) enabled<=dut.core.mask;
    integer frame=0, profile=-1, stats, cycles, checks, query, batches, selected_count;
    integer failed=0, total=0, worst=0, stalls, abort_frame;
    general_decoder #(.LANES(P)) dut (.*);

    task automatic header(input integer pc);
        if (!cfg_ready) $fatal(1,"header not ready");
        {cfg_hw,cfg_lw,cfg_r,cfg_n}=rom[pc][21:0];
        cfg_valid=1; start=1;
        @(negedge clk); cfg_valid=0; start=0;
        if (!busy || ready || !h_ready || cfg_error) $fatal(1,"header rejected");
    endtask

    task automatic column(input integer pc);
        if (!h_ready) $fatal(1,"load terminated early");
        h_valid=1; h_column=rom[pc][15:0];
        @(negedge clk); h_valid=0;
    endtask

    task automatic decode(input integer pc);
        if (!ready) $fatal(1,"not ready frame=%0d",frame);
        llr_in=rom[pc][319:0]; start=1;
        @(negedge clk); start=0;
        if (!busy || done) $fatal(1,"start");
        cycles=0; checks=1; batches=0; selected_count=0; stalls=0;
        query=meta[frame][15:0];
        while (!done && cycles<5000) begin
            if (!busy || ready || cfg_ready || h_ready || cfg_error) $fatal(1,"protocol");
            llr_in=~llr_in;
            start=cycles==3;
            cfg_valid=cycles==2;
            h_valid=cycles==4;
            if (cycles==1) checks+=cfg_n;
            if (dut.selected) begin
                if (dut.any_single) begin
                    if (dut.position!==meta[frame][80+(query-2)*6 +: 6])
                        $fatal(1,"single winner frame=%0d",frame);
                end else if (dut.position!==meta[frame][80+selected_count*6 +: 6])
                    $fatal(1,"sort frame=%0d rank=%0d",frame,selected_count+1);
                selected_count++;
            end
            if (dut.core.running && !dut.core.sorted) stalls++;
            if (dut.core.check && |enabled) begin
                batches++;
                checks+=$countones(enabled);
            end
            cycles++;
            @(negedge clk);
        end
        start=0; cfg_valid=0; h_valid=0;
        if (!done || busy || {decode_fail,codeword_out}!==rom[pc][384:320])
            $fatal(1,"frame=%0d cycles=%0d got=%h expected=%h",frame,cycles,
                   {decode_fail,codeword_out},rom[pc][384:320]);
        if (checks<query || (decode_fail && checks!=query)) $fatal(1,"checks frame %0d",frame);
        if (!decode_fail && query>cfg_n+1) begin
            rank_mask=0;
            for (int r=1; r<=general_pkg::HW; r++)
                if (dut.winner[r]) rank_mask[dut.winner[r]-1]=1;
            if (rank_mask!==meta[frame][79:16]) $fatal(1,"wrong priority");
        end
        if (query==1 && cycles!=1) $fatal(1,"zero path");
        $fdisplay(stats,"%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d",
                  frame,profile,cycles,checks,query,decode_fail,batches,selected_count,stalls);
        failed+=decode_fail;
        total+=cycles;
        if (cycles>worst) worst=cycles;
        if (profile==0 && decode_fail) abort_frame=pc;
        frame++;
    endtask

    initial begin
        $readmemh("program.mem",rom);
        $readmemh("meta.mem",meta);
        stats=$fopen("frames.csv","w");
        $fdisplay(stats,"frame,profile,cycles,physical,queries,failed,batches,rank_outputs,stalls");
        repeat (2) @(negedge clk); rst=0; #1; // settle combinational cfg_ready
        if (ready || !cfg_ready) $fatal(1,"unconfigured");
        for (int pc=0; pc<WORDS-1; pc++) begin
            case (rom[pc][386:385])
                0: begin header(pc); profile++; end
                1: begin
                    if (pc%3==1) @(negedge clk); // stalled H source
                    column(pc);
                end
                2: decode(pc);
                default: $fatal(1,"bad ROM");
            endcase
        end
        $fclose(stats);
        if (profile+1!=CONFIGS || frame!=FRAMES || failed!=FAILURES) $fatal(1,"counts");
        @(negedge clk);
        if (done || {decode_fail,codeword_out}!==rom[WORDS-2][384:320]) $fatal(1,"hold");
        cfg_valid=1; cfg_n=65;
        @(negedge clk); cfg_valid=0;
        if (!cfg_error || !dut.configured) $fatal(1,"invalid header");
        @(negedge clk);
        cfg_n=31; cfg_valid=1; cfg_hw=9;
        @(negedge clk); cfg_valid=0;
        #1; if (!cfg_error || !ready) $fatal(1,"HW=9 accepted");
        @(negedge clk);
        header(0); column(1);
        rst=1; @(negedge clk); rst=0; #1;
        if (ready || busy || done) $fatal(1,"reset during load");
        header(0);
        for (int i=1; i<=31; i++) column(i);
        llr_in=rom[abort_frame][319:0]; start=1;
        @(negedge clk); start=0;
        repeat (18) @(negedge clk);
        if (!busy) $fatal(1,"no search to interrupt");
        rst=1; @(negedge clk); rst=0; #1;
        if (ready || busy || done || codeword_out!=='0) $fatal(1,"reset during search");
        header(0);
        for (int i=1; i<=31; i++) column(i);
        llr_in=rom[32][319:0]; start=1;
        @(negedge clk); start=0; @(negedge clk);
        if (!done || codeword_out!==rom[32][383:320]) $fatal(1,"reset recovery");
        $display("PASS tb_top lanes=%0d configs=%0d frames=%0d failed=%0d total=%0d max=%0d",
                 P,CONFIGS,frame,failed,total,worst);
        $finish;
    end
endmodule
