`timescale 1ns/1ps
module tb_board_v2;
    import bch_config_pkg::*;
    import board_config_pkg::*;
    logic sys_clk = 0;
    always #10 sys_clk = ~sys_clk; // Actual board clock: 50 MHz.
    logic reset_n = 1;
    wire [3:0] led_n;
    logic [207:0] golden [0:FRAME_COUNT-1];
    integer clock_number = 0, accepted_clock = 0, completions = 0;
    integer measured_cycles, index, cycle_file;
    integer measured_max = 0, measured_total = 0;
    integer expected_failures = 0;
    bit collecting = 1;
    ax7020_top dut (.*);

    // Independent edge timestamps check the hardware latency counter.
    always @(posedge sys_clk) begin
        clock_number++;
        if (dut.rst) begin
            measured_max = 0;
            measured_total = 0;
        end else begin
            if (dut.decoder_start && !dut.decoder_busy) accepted_clock = clock_number;
            if (dut.decoder_done) begin
                measured_cycles = clock_number - accepted_clock - 1;
                index = int'(dut.frame_index);
                if ({dut.decode_fail,dut.message,dut.codeword} !== golden[index][207:155])
                    $fatal(1, "board decoder differs from Python vector %0d", index);
                measured_total += measured_cycles;
                if (measured_cycles > measured_max) measured_max = measured_cycles;
                #1;
                if (dut.last_cycles != CYCLE_W'(measured_cycles))
                    $fatal(1, "board cycle counter frame=%0d got=%0d measured=%0d", index, dut.last_cycles, measured_cycles);
                if (!dut.last_match) $fatal(1, "BIST rejected a correct frame");
                if (collecting) begin
                    completions++;
                    $fdisplay(cycle_file,"%0d,%0d",index,measured_cycles);
                end
            end
        end
    end

    task automatic wait_for_pass;
        wait (dut.complete);
        @(negedge sys_clk);
        if (!dut.all_passed || dut.frame_count != COUNT_W'(FRAME_COUNT) ||
            dut.pass_count != COUNT_W'(FRAME_COUNT) || dut.fail_count != 0 ||
            dut.decode_fail_count != COUNT_W'(expected_failures) || dut.timeout_count != 0 || led_n !== 4'b1001)
            $fatal(1, "board terminal counters/LEDs incorrect");
        if (dut.max_cycles != CYCLE_W'(measured_max) || dut.total_cycles != TOTAL_W'(measured_total))
            $fatal(1, "aggregate counters differ from independent edge timestamps");
        repeat (3) @(negedge sys_clk);
        if (!dut.complete || dut.decoder_start) $fatal(1, "terminal state was not held");
    endtask

    initial begin
        $readmemh("frames.mem", golden);
        for (int frame=0;frame<FRAME_COUNT;frame++) expected_failures += int'(golden[frame][207]);
        cycle_file = $fopen("board_cycles.csv","w");
        $fdisplay(cycle_file,"frame,cycles");
        // Configuration INIT must start the test even without a button press.
        wait_for_pass;
        if (completions != FRAME_COUNT) $fatal(1, "wrong completion count");
        collecting = 0;
        $fclose(cycle_file);
        $display("BOARD frames=%0d pass=%0d fail=%0d expected_decode_fail=%0d max_cycles=%0d total_cycles=%0d",
                 dut.frame_count,dut.pass_count,dut.fail_count,dut.decode_fail_count,dut.max_cycles,dut.total_cycles);
        // KEY1 cancels an active decode and restarts the entire dataset.
        reset_n = 0;
        repeat (5) @(negedge sys_clk);
        reset_n = 1;
        do @(negedge sys_clk);
        while (!(dut.frame_index == FRAME_W'(5) && dut.decoder_busy));
        repeat (2) @(negedge sys_clk);
        reset_n = 0;
        repeat (5) @(negedge sys_clk);
        if (dut.frame_count != 0 || dut.fail_count != 0 || dut.complete)
            $fatal(1, "button reset did not clear the test transaction");
        reset_n = 1;
        wait_for_pass;
        $display("PASS tb_board_v2");
        $finish;
    end
    initial begin
        #12000000;
        $fatal(1, "board test timeout");
    end
endmodule
