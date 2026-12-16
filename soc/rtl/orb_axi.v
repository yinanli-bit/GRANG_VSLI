// Verilog-2001 module reference for Vivado IP Integrator. One outstanding
// transfer per direction. Neither READY depends on the other channel's VALID.
`timescale 1ns/1ps
module orb_axi #(parameter integer DEBOUNCE = 1000000) (
    (* X_INTERFACE_PARAMETER="ASSOCIATED_BUSIF S_AXI, ASSOCIATED_RESET aresetn" *)
    (* X_INTERFACE_INFO="xilinx.com:signal:clock:1.0 aclk CLK" *)
    input wire aclk,
    (* X_INTERFACE_PARAMETER="POLARITY ACTIVE_LOW" *)
    (* X_INTERFACE_INFO="xilinx.com:signal:reset:1.0 aresetn RST" *)
    input wire aresetn,
    (* X_INTERFACE_PARAMETER="XIL_INTERFACENAME S_AXI, PROTOCOL AXI4LITE, DATA_WIDTH 32, ADDR_WIDTH 16" *)
    input wire [15:0] s_axi_awaddr,
    input wire [2:0] s_axi_awprot,
    input wire s_axi_awvalid,
    output wire s_axi_awready,
    input wire [31:0] s_axi_wdata,
    input wire [3:0] s_axi_wstrb,
    input wire s_axi_wvalid,
    output wire s_axi_wready,
    output reg [1:0] s_axi_bresp,
    output reg s_axi_bvalid,
    input wire s_axi_bready,
    input wire [15:0] s_axi_araddr,
    input wire [2:0] s_axi_arprot,
    input wire s_axi_arvalid,
    output wire s_axi_arready,
    output reg [31:0] s_axi_rdata,
    output reg [1:0] s_axi_rresp,
    output reg s_axi_rvalid,
    input wire s_axi_rready,
    input wire key_n,
    output wire [3:0] led_n,
    output wire [127:0] trace_bus
);
    reg aw_full, w_full;
    reg [15:0] addr;
    reg [31:0] data;
    reg [3:0] strb;
    wire commit = aw_full && w_full;
    wire [31:0] read_data;
    wire wr_fault, rd_fault;
    assign s_axi_awready = !aw_full && !s_axi_bvalid;
    assign s_axi_wready = !w_full && !s_axi_bvalid;
    assign s_axi_arready = !s_axi_rvalid;

    always @(posedge aclk) begin
        if (!aresetn) begin
            aw_full <= 0;
            w_full <= 0;
            s_axi_bvalid <= 0;
            s_axi_rvalid <= 0;
        end else begin
            if (s_axi_awready && s_axi_awvalid) begin
                aw_full <= 1;
                addr <= s_axi_awaddr;
            end
            if (s_axi_wready && s_axi_wvalid) begin
                w_full <= 1;
                data <= s_axi_wdata;
                strb <= s_axi_wstrb;
            end
            if (commit) begin
                aw_full <= 0;
                w_full <= 0;
                s_axi_bvalid <= 1;
                s_axi_bresp <= wr_fault ? 2'b10 : 2'b00;
            end else if (s_axi_bready) s_axi_bvalid <= 0;
            if (s_axi_arready && s_axi_arvalid) begin
                s_axi_rdata <= rd_fault ? 0 : read_data;
                s_axi_rresp <= rd_fault ? 2'b10 : 2'b00;
                s_axi_rvalid <= 1;
            end else if (s_axi_rready) s_axi_rvalid <= 0;
        end
    end
    orb_regs #(.DEBOUNCE(DEBOUNCE)) regs (
        .clk(aclk), .rst(!aresetn), .commit(commit), .addr(addr),
        .data(data), .strb(strb), .wr_fault(wr_fault),
        .read_addr(s_axi_araddr), .read_data(read_data), .rd_fault(rd_fault),
        .key_n(key_n), .led_n(led_n), .trace_bus(trace_bus)
    );
endmodule
