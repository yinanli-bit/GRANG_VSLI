`timescale 1ns/1ps
// U18 stays at 50 MHz. The only user clock is the buffered MMCM output.
module ax7020_l8_100 (
    input wire sys_clk, reset_n,
    output wire [3:0] led_n
);
    wire feedback, fb_buf, clk_raw, clk_100, locked;
    MMCME2_BASE #(
        .CLKIN1_PERIOD(20.0), .DIVCLK_DIVIDE(1),
        .CLKFBOUT_MULT_F(20.0), .CLKOUT0_DIVIDE_F(10.0)
    ) mmcm (
        .CLKIN1(sys_clk), .CLKFBIN(fb_buf), .CLKFBOUT(feedback),
        .CLKOUT0(clk_raw), .LOCKED(locked), .RST(1'b0), .PWRDWN(1'b0)
    );
    BUFG feedback_buf (.I(feedback), .O(fb_buf));
    BUFG clk100_buf (.I(clk_raw), .O(clk_100));

    // Losing lock holds the BIST in reset even if the clock stops.
    // KEY1 only reaches the existing two-stage reset pipe, never MMCM.RST.
    (* ASYNC_REG="TRUE" *) logic [1:0] lock_pipe=0;
    always_ff @(posedge clk_100 or negedge locked)
        if (!locked) lock_pipe <= 0;
        else lock_pipe <= {lock_pipe[0],1'b1};

    ax7020_general #(.LANES(8)) bist (
        .sys_clk(clk_100), .reset_n(reset_n && lock_pipe[1]), .led_n
    );
endmodule
