// memreq_axi.v — Dual independent FSMs for concurrent AXI read and write.
//
// Optimization: The original single-FSM design serialized read and write
// (S_READ all -> S_WRITE all), wasting ~33 cycles per 32-word transfer.
// This version splits into two independent FSMs (read + write) so the DMA
// can issue AW/W concurrently with AR/R, overlapping the two phases.
//
// The write FSM's wvalid is gated by wr_data_valid (provided by dma_master)
// to ensure the write never reads stale data_buffer entries — if the write
// pointer catches up to the read pointer, wvalid deasserts until the next
// R beat arrives.
//
// All handshake outputs (rd_beat_valid, rd_done, wr_beat_ack, wr_done) are
// COMBINATIONAL so they assert on the same cycle as the underlying AXI
// handshake. This lets dma_master capture rdata on the same cycle as
// rd_beat_valid, avoiding the 1-cycle data-loss bug that would occur if
// these signals were registered.

module memreq_axi(

    input           clk,
    input           rst_n,

    // Read request interface (from dma_master)
    input           rd_req,
    input    [31:0] rd_addr,
    input    [7:0]  rd_burst_len,   // arlen value (0 = 1 beat)
    output          rd_busy,
    output          rd_beat_valid,   // pulse: one R beat received (combinational)
    output [31:0]   rd_beat_data,
    output          rd_done,         // pulse: rlast received (combinational)

    // Write request interface (from dma_master)
    input           wr_req,
    input    [31:0] wr_addr,
    input    [31:0] wr_data,         // combinational per-beat data
    input           wr_data_valid,   // 1 = data available, 0 = stall write
    input    [7:0]  wr_burst_len,   // awlen value
    output          wr_busy,
    output          wr_beat_ack,     // pulse: one W beat accepted (combinational)
    output          wr_done,         // pulse: B response received (combinational)

    // AXI read address channel
    output   [ 3:0] arid,
    output   [31:0] araddr,
    output   [ 7:0] arlen,
    output   [ 2:0] arsize,
    output   [ 1:0] arburst,
    output          arlock,
    output   [ 3:0] arcache,
    output   [ 2:0] arprot,
    output          arvalid,
    input           arready,
    // AXI read data channel
    input    [ 3:0] rid,
    input    [31:0] rdata,
    input    [ 1:0] rresp,
    input           rlast,
    input           rvalid,
    output          rready,
    // AXI write address channel
    output   [ 3:0] awid,
    output   [31:0] awaddr,
    output   [ 7:0] awlen,
    output   [ 2:0] awsize,
    output   [ 1:0] awburst,
    output          awlock,
    output   [ 3:0] awcache,
    output   [ 2:0] awprot,
    output          awvalid,
    input           awready,
    // AXI write data channel
    output   [ 3:0] wid,
    output   [31:0] wdata,
    output   [ 3:0] wstrb,
    output          wlast,
    output          wvalid,
    input           wready,
    // AXI write response channel
    input    [ 3:0] bid,
    input    [ 1:0] bresp,
    input           bvalid,
    output          bready

    );

    // ===== Read FSM states =====
    localparam R_IDLE = 2'd0;
    localparam R_ADDR = 2'd1;
    localparam R_DATA = 2'd2;

    reg [1:0]  r_state;
    reg [31:0] r_addr_r;
    reg [7:0]  r_burst_len_r;

    // ===== Write FSM states =====
    localparam W_IDLE = 2'd0;
    localparam W_ADDR = 2'd1;
    localparam W_DATA = 2'd2;
    localparam W_RESP = 2'd3;

    reg [1:0]  w_state;
    reg [31:0] w_addr_r;
    reg [7:0]  w_burst_len_r;
    reg [7:0]  w_beat_count;

    // ===== Constant AXI signals =====
    assign arid    = 4'h2;
    assign arsize  = 3'h2;
    assign arburst = 2'h1;    // INCR burst type
    assign arlock  = 1'h0;
    assign arcache = 4'h0;
    assign arprot  = 3'h0;
    assign rready  = 1'b1;
    assign awid    = 4'h2;
    assign awsize  = 3'h2;
    assign awburst = 2'h1;    // INCR burst type
    assign awlock  = 1'h0;
    assign awcache = 4'h0;
    assign awprot  = 3'h0;
    assign wid     = 4'h2;
    assign wstrb   = 4'hf;
    assign bready  = 1'b1;

    // ===== Status signals =====
    assign rd_busy      = (r_state != R_IDLE);
    assign wr_busy      = (w_state != W_IDLE);

    // ===== Combinational handshake outputs =====
    // rd_beat_valid asserts on the same cycle as rvalid (in R_DATA), so
    // dma_master can capture rd_beat_data = rdata without latency.
    wire r_beat_accept = (r_state == R_DATA) && rvalid && (rid == 4'h2) && (rresp == 2'h0);
    assign rd_beat_valid = r_beat_accept;
    assign rd_beat_data  = rdata;
    assign rd_done       = r_beat_accept && rlast;

    assign wr_beat_ack = (w_state == W_DATA) && wready && wr_data_valid;
    assign wr_done     = (w_state == W_RESP) && bvalid && (bid == 4'h2) && (bresp == 2'h0);

    // ===== AXI address outputs (from latched registers) =====
    assign araddr = r_addr_r;
    assign arlen  = r_burst_len_r;
    assign awaddr = w_addr_r;
    assign awlen  = w_burst_len_r;

    // ===== AXI valid/data outputs (combinational) =====
    assign arvalid = (r_state == R_ADDR);
    assign awvalid = (w_state == W_ADDR);
    assign wvalid  = (w_state == W_DATA) && wr_data_valid;
    assign wlast   = (w_state == W_DATA) && (w_beat_count == w_burst_len_r) && wr_data_valid;
    assign wdata   = wr_data;

    // ===== Read FSM (sequential) =====
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            r_state       <= R_IDLE;
            r_addr_r      <= 32'h0;
            r_burst_len_r <= 8'h0;
        end else begin
            case (r_state)
                R_IDLE: begin
                    if (rd_req) begin
                        r_addr_r      <= rd_addr & 32'hffff_fffc;
                        r_burst_len_r <= rd_burst_len;
                        r_state       <= R_ADDR;
                    end
                end
                R_ADDR: begin
                    if (arready)
                        r_state <= R_DATA;
                end
                R_DATA: begin
                    if (r_beat_accept && rlast)
                        r_state <= R_IDLE;
                end
                default: r_state <= R_IDLE;
            endcase
        end
    end

    // ===== Write FSM (sequential) =====
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            w_state       <= W_IDLE;
            w_addr_r      <= 32'h0;
            w_burst_len_r <= 8'h0;
            w_beat_count  <= 8'h0;
        end else begin
            case (w_state)
                W_IDLE: begin
                    if (wr_req) begin
                        w_addr_r      <= wr_addr & 32'hffff_fffc;
                        w_burst_len_r <= wr_burst_len;
                        w_beat_count  <= 8'h0;
                        w_state       <= W_ADDR;
                    end
                end
                W_ADDR: begin
                    if (awready)
                        w_state <= W_DATA;
                end
                W_DATA: begin
                    if (wready && wr_data_valid) begin
                        w_beat_count <= w_beat_count + 8'h1;
                        if (w_beat_count == w_burst_len_r)
                            w_state <= W_RESP;
                    end
                end
                W_RESP: begin
                    if (bvalid && (bid == 4'h2) && (bresp == 2'h0))
                        w_state <= W_IDLE;
                end
                default: w_state <= W_IDLE;
            endcase
        end
    end

endmodule
