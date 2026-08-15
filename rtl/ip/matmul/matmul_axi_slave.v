// Lightweight stub: keep AXI slave/master ports so CoreMark/UART SoC can bitgen
// without the huge Booth/Wallace matmul that caused RTSTAT-6 route conflicts.
// Functional matmul is not required for remote four-core CoreMark bring-up.

`timescale 1ns / 1ps

module test_matmul_axi_slave (
    input             clk,
    input             resetn,
    input             group_done,
    output            irq,
    output     [31:0] crc_result,

    input      [4:0]  s_axi_awid,
    input      [31:0] s_axi_awaddr,
    input      [7:0]  s_axi_awlen,
    input      [2:0]  s_axi_awsize,
    input      [1:0]  s_axi_awburst,
    input             s_axi_awlock,
    input      [3:0]  s_axi_awcache,
    input      [2:0]  s_axi_awprot,
    input             s_axi_awvalid,
    output            s_axi_awready,

    input      [4:0]  s_axi_wid,
    input      [31:0] s_axi_wdata,
    input      [3:0]  s_axi_wstrb,
    input             s_axi_wlast,
    input             s_axi_wvalid,
    output            s_axi_wready,

    output reg [4:0]  s_axi_bid,
    output     [1:0]  s_axi_bresp,
    output reg        s_axi_bvalid,
    input             s_axi_bready,

    input      [4:0]  s_axi_arid,
    input      [31:0] s_axi_araddr,
    input      [7:0]  s_axi_arlen,
    input      [2:0]  s_axi_arsize,
    input      [1:0]  s_axi_arburst,
    input             s_axi_arlock,
    input      [3:0]  s_axi_arcache,
    input      [2:0]  s_axi_arprot,
    input             s_axi_arvalid,
    output            s_axi_arready,

    output reg [4:0]  s_axi_rid,
    output reg [31:0] s_axi_rdata,
    output     [1:0]  s_axi_rresp,
    output            s_axi_rlast,
    output reg        s_axi_rvalid,
    input             s_axi_rready,

    output     [3:0]  m_axi_arid,
    output     [31:0] m_axi_araddr,
    output     [7:0]  m_axi_arlen,
    output     [2:0]  m_axi_arsize,
    output     [1:0]  m_axi_arburst,
    output            m_axi_arlock,
    output     [3:0]  m_axi_arcache,
    output     [2:0]  m_axi_arprot,
    output            m_axi_arvalid,
    input             m_axi_arready,
    input      [3:0]  m_axi_rid,
    input      [31:0] m_axi_rdata,
    input      [1:0]  m_axi_rresp,
    input             m_axi_rlast,
    input             m_axi_rvalid,
    output            m_axi_rready
);

    assign irq        = 1'b0;
    assign crc_result = 32'h0;

    // Accept and discard slave writes; return OKAY.
    assign s_axi_awready = s_axi_awvalid & ~s_axi_bvalid;
    assign s_axi_wready  = s_axi_wvalid & ~s_axi_bvalid;
assign s_axi_bresp   = 2'b00;
    assign s_axi_arready = s_axi_arvalid & ~s_axi_rvalid;
assign s_axi_rresp   = 2'b00;
    assign s_axi_rlast   = 1'b1;

    always @(posedge clk or negedge resetn) begin
    if (!resetn) begin
            s_axi_bvalid <= 1'b0;
            s_axi_bid    <= 5'b0;
            s_axi_rvalid <= 1'b0;
            s_axi_rid    <= 5'b0;
            s_axi_rdata  <= 32'h0;
    end else begin
            if (s_axi_awready & s_axi_wready)
                s_axi_bid <= s_axi_awid;
            if (s_axi_awready & s_axi_wready)
                s_axi_bvalid <= 1'b1;
            else if (s_axi_bready)
            s_axi_bvalid <= 1'b0;

            if (s_axi_arready) begin
                s_axi_rid    <= s_axi_arid;
                s_axi_rdata  <= 32'h0;
                s_axi_rvalid <= 1'b1;
            end else if (s_axi_rready) begin
                s_axi_rvalid <= 1'b0;
            end
        end
    end

    // Idle master (no ExtRAM DMA).
    assign m_axi_arid    = 4'b0;
    assign m_axi_araddr  = 32'b0;
    assign m_axi_arlen   = 8'b0;
    assign m_axi_arsize  = 3'b010;
    assign m_axi_arburst = 2'b01;
    assign m_axi_arlock  = 1'b0;
    assign m_axi_arcache = 4'b0;
    assign m_axi_arprot  = 3'b0;
    assign m_axi_arvalid = 1'b0;
    assign m_axi_rready  = 1'b1;

    // Silence unused inputs
    wire unused = group_done | s_axi_awlock | (|s_axi_awcache) | (|s_axi_awprot) |
                  (|s_axi_wid) | (|s_axi_wstrb) | s_axi_wlast | s_axi_arlock |
                  (|s_axi_arcache) | (|s_axi_arprot) | (|s_axi_awlen) |
                  (|s_axi_awsize) | (|s_axi_awburst) | (|s_axi_arlen) |
                  (|s_axi_arsize) | (|s_axi_arburst) | (|s_axi_awaddr) |
                  (|s_axi_wdata) | (|s_axi_araddr) | m_axi_arready |
                  (|m_axi_rid) | (|m_axi_rdata) | (|m_axi_rresp) | m_axi_rlast |
                  m_axi_rvalid;
endmodule

module matmul_score_uart #(
    parameter CLK_HZ = 50000000,
    parameter BAUD   = 115200
)(
    input         clk,
    input         resetn,
    input         all_done,
    input  [31:0] crc_val,
    output        txd,
    output        active
);
    assign txd    = 1'b1;
    assign active = 1'b0;
    wire unused = all_done | (|crc_val) | resetn | clk;
endmodule
