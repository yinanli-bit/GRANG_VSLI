`timescale 1ns/1ps
module tb_axi;
    `include "tb/general/vectors/counts.svh"
    logic clk=0, reset_n=0, key_n=1;
    localparam int MHZ=`PL_MHZ;
    localparam int DEBOUNCE=MHZ*20000; // 20 ms, same as BD
    always #(500/MHZ) clk=~clk;
    logic [15:0] aw, ar;
    logic [31:0] wd;
    logic [3:0] st;
    logic av=0, wv=0, br=0, rv=0, rr=0;
    wire ardy, wrdy, bv, rardy, rvalid;
    wire [1:0] bresp,rresp;
    wire [31:0] rd;
    wire [3:0] led_n;
    wire [127:0] trace_bus;
    orb_axi #(.DEBOUNCE(DEBOUNCE)) dut (
        .aclk(clk),.aresetn(reset_n),.key_n,.led_n,.trace_bus,
        .s_axi_awaddr(aw),.s_axi_awvalid(av),.s_axi_awready(ardy),.s_axi_awprot(3'b0),
        .s_axi_wdata(wd),.s_axi_wstrb(st),.s_axi_wvalid(wv),.s_axi_wready(wrdy),
        .s_axi_bvalid(bv),.s_axi_bready(br),.s_axi_bresp(bresp),
        .s_axi_araddr(ar),.s_axi_arvalid(rv),.s_axi_arready(rardy),.s_axi_arprot(3'b0),
        .s_axi_rdata(rd),.s_axi_rvalid(rvalid),.s_axi_rready(rr),.s_axi_rresp(rresp));

    task automatic wr(input int a, d, input int skew=0, input int enables=15,
                      input int stall=0, input int resp=0);
        fork
            begin
                if (skew>0) repeat(skew) @(negedge clk);
                aw=a; av=1;
                do @(posedge clk); while(!ardy);
                @(negedge clk); av=0; aw='x;
            end
            begin
                if (skew<0) repeat(-skew) @(negedge clk);
                wd=d; st=enables; wv=1;
                do @(posedge clk); while(!wrdy);
                @(negedge clk); wv=0; wd='x; st='x;
            end
        join
        while(!bv) @(negedge clk);
        repeat(stall+1) begin
            if (!bv || bresp!==resp[1:0] || ardy || wrdy) $fatal(1,"BRESP %h",a);
            @(negedge clk);
        end
        br=1; @(negedge clk); br=0;
        if (bv) $fatal(1,"duplicate B");
    endtask

    task automatic get(input int a, output logic [31:0] d, input int stall=0, resp=0);
        ar=a; rv=1;
        do @(posedge clk); while(!rardy);
        @(negedge clk); rv=0; ar='x;
        while(!rvalid) @(negedge clk);
        d=rd;
        repeat(stall) begin
            @(negedge clk);
            if (rd!==d || !rvalid || rardy) $fatal(1,"unstable R");
        end
        if (rresp!==resp[1:0]) $fatal(1,"RRESP %h",a);
        rr=1; @(negedge clk); rr=0;
    endtask
    task automatic check(input int a, d, mask=-1);
        logic [31:0] val;
        get(a,val);
        if ((val & mask)!==(d & mask)) $fatal(1,"[%h] got %h want %h mask %h",a,val,d,mask);
    endtask

    logic [386:0] stream [0:WORDS-1], word_in;
    logic [15:0] gold_cycles [0:FRAMES-1];
    logic [31:0] s,lo,hi,c;
    int f=0, headers=0, fails=0, total=0, peak=0, n, columns, fd;
    initial begin
        #200000000; $fatal(1,"AXI deadlock");
    end
    initial begin
        $readmemh("program.mem",stream);
        $readmemh("cycles.mem",gold_cycles);
        fd=$fopen("frames.csv","w");
        $fdisplay(fd,"frame,cycles,failed,codeword");
        repeat(4) @(negedge clk); reset_n=1;
        check(0,'h4f524238); check(4,'h10000); check(12,256);
        wr(64,'h12345678,4,15,4); wr(64,'habcdef98,-3,5);
        wr(64,0,0,0); check(64,'h12cd5698);
        fork
            get(64,s,12);
            wr(64,1,1);
        join
        if (s!=='h12cd5698) $fatal(1,"read snapshot");
        wr(65,0,0,15,2,2); wr(0,0,0,15,0,2); wr('h1040,0,0,15,0,2);
        get(8,s,2,2); get(66,s,0,2); get(104,s,0,2); check(64,1);
        wr(8,8); check(12,32,32); wr(8,2);
        wr(16,1); wr(8,4); check(12,16,17); wr(8,2);
        wr(20,1); check(12,32,32); wr(8,1);
        repeat(DEBOUNCE+4) @(negedge clk);
        key_n=0; repeat(3) @(negedge clk); key_n=1;
        repeat(12) @(negedge clk); check(12,0,512);
        key_n=0;
        repeat(DEBOUNCE+1) @(negedge clk);
        if (dut.regs.pending) $fatal(1,"early button event");
        @(negedge clk);
        if (!dut.regs.pending) $fatal(1,"late button event");
        check(12,512,512);
        wr(8,16); repeat(DEBOUNCE+4) @(negedge clk); check(12,0,512);
        key_n=1; repeat(DEBOUNCE+4) @(negedge clk); wr(44,3);
        if (led_n!==4'b1100) $fatal(1,"LED");
        key_n=0; repeat(DEBOUNCE+4) @(negedge clk); wr(44,0);
        repeat(DEBOUNCE+4) @(negedge clk); check(12,0,512); key_n=1;
        $display("PASS KEY1 %0d MHz, 2 sync + %0d ticks, 20 ms, bounce/hold/busy",MHZ,DEBOUNCE);
        // Reset aborts an incomplete load, also an outstanding half-write.
        wr(16,stream[0][21:0]); wr(8,4); wr(20,0,0,1);
        wr(8,8); check(12,162,163); check(24,0);
        av=1; aw=64; @(negedge clk); av=0; reset_n=0;
        repeat(2) @(negedge clk); reset_n=1;
        check(12,256);
        for (int i=0;i<WORDS;i++) begin
            word_in=stream[i];
            case(word_in[386:385])
                0: begin
                    wr(16,word_in[21:0]); wr(8,4);
                    n=word_in[6:0]; headers++; columns=0;
                    check(12,130,255);
                end
                1: begin
                    wr(20,word_in[15:0],i%3-1); columns++;
                    check(24,columns);
                    check(12,columns==n ? 1 : 130,255);
                end
                2: begin
                    for (int j=0;j<10;j++) wr(64+4*j,word_in[j*32 +: 32]);
                    if (dut.regs.llr!==word_in[319:0]) $fatal(1,"packing");
                    wr(8,8);
                    if (gold_cycles[f]>100) check(12,2,7);
                    do get(12,s); while(!s[2]);
                    repeat(5) @(negedge clk);
                    check(12,s);
                    get(36,lo); get(40,hi); get(32,c);
                    if ((s & 'hf7)!==5 || {s[3],hi,lo}!==word_in[384:320] || c!==32'(gold_cycles[f]))
                        $fatal(1,"frame %d got %h:%h%h cycles %d expected %d",f,s,hi,lo,c,gold_cycles[f]);
                    $fdisplay(fd,"%0d,%0d,%0d,%h",f,c,s[3],{hi,lo});
                    f++; fails+=s[3]; total+=c; if(c>peak) peak=c;
                    if (c==730 && peak==730 && f<FRAMES) begin
                        wr(8,8); wr(64,0); wr(16,0); wr(8,4); wr(8,8);
                        check(12,34,39); check(64,word_in[31:0]);
                        do get(12,s); while(!s[2]);
                        check(36,lo); check(40,hi); check(32,c); wr(8,2);
                    end
                end
                3: if (i!=WORDS-1) $fatal(1,"early stop");
            endcase
        end
        $fclose(fd);
        wr(28,0); wr(8,8); check(12,64,127); check(24,0);
        wr(8,1); check(28,4095); check(12,256);
        wr(16,stream[0][21:0]); wr(8,4);
        for(int j=1;j<=stream[0][6:0];j++) wr(20,stream[j][15:0]);
        wr(8,8); check(12,5,255); check(32,1);
        if (headers!=31 || f!=877 || fails!=359 || total!=67347 || peak!=730) $fatal(1,"totals");
        $display("PASS tb_axi configs=%0d frames=%0d expected_fail=%0d total=%0d peak=%0d",headers,f,fails,total,peak);
        $finish;
    end
endmodule
