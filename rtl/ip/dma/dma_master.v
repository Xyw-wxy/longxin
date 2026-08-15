// dma_master.v — Concurrent read-write DMA controller.
//
// Optimization: The original DMA FSM serialized read and write phases
// (S_READ all 32 words -> S_WRITE all 32 words), taking ~67 cycles per
// 32-word transfer. This version issues the write burst concurrently with
// the read burst: after the first R beat arrives, the write burst starts,
// and wr_data_valid gates the write to never overtake the read pointer.
//
// FSM: S_IDLE -> S_RW -> S_JUDGE
//   S_IDLE:  init counters, issue rd_req for first packet
//   S_RW:    store R beats into data_buffer[rd_idx], issue wr_req after
//            first beat, track wr_idx on wr_beat_ack, transition when
//            rd_complete && wr_done
//   S_JUDGE: next packet (increment addresses, re-issue rd_req) or finish
//
// Multi-packet support: 48-word transfers split into 32+16 word packets.
// data_buffer is 32 words; each packet fills it then drains via write.

module dma_master(
    input clk,
    input resetn,

    input dma_en,
    input dma_int_clr,
    input [31:0] saddr,
    input [31:0] daddr,
    input [31:0] length,
    output dma_finish,

    //AXI interface
    //Read address channel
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
    //Read data channel
    input    [ 3:0] rid,
    input    [31:0] rdata,
    input    [ 1:0] rresp,
    input           rlast,
    input           rvalid,
    output          rready,
    //Write address channel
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
    //Write data channel
    output   [ 3:0] wid,
    output   [31:0] wdata,
    output   [ 3:0] wstrb,
    output          wlast,
    output          wvalid,
    input           wready,
    //Write response channel
    input    [ 3:0] bid,
    input    [ 1:0] bresp,
    input           bvalid,
    output          bready

    );

    // ===== memreq_axi interface signals =====
    reg         rd_req_r;
    reg  [31:0] rd_addr_r;
    reg  [7:0]  rd_burst_len_r;
    wire        rd_busy;
    wire        rd_beat_valid;
    wire [31:0] rd_beat_data;
    wire        rd_done;

    reg         wr_req_r;
    reg  [31:0] wr_addr_r;
    wire [31:0] wr_data_w;
    wire        wr_data_valid_w;
    reg  [7:0]  wr_burst_len_r;
    wire        wr_busy;
    wire        wr_beat_ack;
    wire        wr_done;

    // ===== FSM states =====
    localparam S_IDLE  = 2'd0;
    localparam S_RW    = 2'd1;
    localparam S_JUDGE = 2'd2;

    reg [1:0] state;

    // ===== data_buffer and pointers =====
    reg [31:0] data_buffer [31:0];
    reg [5:0]  rd_idx;   // 6-bit to avoid wrap at 32
    reg [5:0]  wr_idx;   // 6-bit to avoid wrap at 32
    reg        rd_complete;

    // ===== packet management =====
    wire        length_add = |(length[4:0]);
    wire [31:0] total_packets_w = (length >> 5) + length_add;

    reg  [31:0] remain_packet_count;
    reg  [31:0] total_packet_count;
    reg  [4:0]  last_packet_words;
    reg  [31:0] cur_packet_idx;

    // Burst length for current packet (cur_packet_idx)
    wire cur_is_last = (cur_packet_idx == (total_packet_count - 1)) && (total_packet_count != 0);
    wire [5:0] cur_burst_words  = (cur_is_last && length_add) ? {1'b0, last_packet_words} : 6'd32;
    wire [7:0] cur_burst_len    = cur_burst_words - 6'h1;

    // Burst length for next packet (cur_packet_idx + 1), used in S_JUDGE
    wire [31:0] next_idx_w    = cur_packet_idx + 32'h1;
    wire        next_is_last  = (next_idx_w == (total_packet_count - 1));
    wire [5:0]  next_burst_words = (next_is_last && length_add) ? {1'b0, last_packet_words} : 6'd32;
    wire [7:0]  next_burst_len   = next_burst_words - 6'h1;

    // Burst length for first packet (idx 0), used in S_IDLE
    wire        first_is_last = (total_packets_w == 32'h1);
    wire [5:0]  first_burst_words = (first_is_last && length_add) ? {1'b0, length[4:0]} : 6'd32;
    wire [7:0]  first_burst_len   = first_burst_words - 6'h1;

    // ===== wr_data and wr_data_valid (combinational) =====
    // wr_data: combinational read from data_buffer at wr_idx
    assign wr_data_w = data_buffer[wr_idx[4:0]];
    // wr_data_valid: write can proceed when write pointer hasn't caught up
    // to read pointer, or when all reads are complete (all data in buffer)
    assign wr_data_valid_w = (wr_idx < rd_idx) || rd_complete;

    // ===== FSM (sequential) =====
    always @(posedge clk or negedge resetn) begin
        if (~resetn) begin
            state                <= S_IDLE;
            rd_req_r             <= 1'b0;
            wr_req_r             <= 1'b0;
            rd_addr_r            <= 32'h0;
            wr_addr_r            <= 32'h0;
            rd_burst_len_r       <= 8'h0;
            wr_burst_len_r       <= 8'h0;
            rd_idx               <= 6'h0;
            wr_idx               <= 6'h0;
            rd_complete          <= 1'b0;
            remain_packet_count  <= 32'h0;
            total_packet_count   <= 32'h0;
            cur_packet_idx       <= 32'h0;
            last_packet_words    <= 5'h0;
        end else begin
            case (state)
                S_IDLE: begin
                    rd_req_r <= 1'b0;
                    wr_req_r <= 1'b0;
                    if (dma_en && (length != 32'h0)) begin
                        remain_packet_count <= total_packets_w;
                        total_packet_count  <= total_packets_w;
                        cur_packet_idx      <= 32'h0;
                        last_packet_words   <= length[4:0];
                        rd_addr_r           <= saddr;
                        rd_burst_len_r      <= first_burst_len;
                        rd_req_r            <= 1'b1;
                        rd_idx              <= 6'h0;
                        wr_idx              <= 6'h0;
                        rd_complete         <= 1'b0;
                        state               <= S_RW;
                    end
                end
                S_RW: begin
                    // Clear req signals once busy
                    if (rd_busy) rd_req_r <= 1'b0;
                    if (wr_busy) wr_req_r <= 1'b0;

                    // Store R beats into data_buffer
                    if (rd_beat_valid) begin
                        data_buffer[rd_idx[4:0]] <= rd_beat_data;
                        rd_idx <= rd_idx + 6'h1;
                    end
                    if (rd_done) begin
                        rd_complete <= 1'b1;
                    end

                    // Issue write after first R beat received
                    if ((rd_idx >= 6'h1) && !wr_busy && !wr_req_r) begin
                        wr_req_r       <= 1'b1;
                        wr_addr_r      <= daddr + (cur_packet_idx << 7);
                        wr_burst_len_r <= cur_burst_len;
                    end

                    // Track write beats
                    if (wr_beat_ack) begin
                        wr_idx <= wr_idx + 6'h1;
                    end

                    // Decrement packet count on write completion
                    if (wr_done) begin
                        remain_packet_count <= remain_packet_count - 32'h1;
                    end

                    // Transition when both read and write complete
                    if (rd_complete && wr_done) begin
                        state <= S_JUDGE;
                    end
                end
                S_JUDGE: begin
                    if (remain_packet_count == 32'h0) begin
                        state <= S_IDLE;
                    end else begin
                        cur_packet_idx <= cur_packet_idx + 32'h1;
                        rd_addr_r      <= saddr + (next_idx_w << 7);
                        rd_burst_len_r <= next_burst_len;
                        rd_req_r       <= 1'b1;
                        rd_idx         <= 6'h0;
                        wr_idx         <= 6'h0;
                        rd_complete    <= 1'b0;
                        state          <= S_RW;
                    end
                end
                default: state <= S_IDLE;
            endcase
        end
    end

    // ===== dma_finish =====
    // Combinational: dma_int_clr immediately deasserts dma_finish so the
    // CTRL done bit (set from dma_finish) doesn't get re-asserted in the
    // 1-cycle window before dma_finish_reg is cleared by the sequential logic.
    reg dma_finish_reg;
    assign dma_finish = dma_finish_reg & ~dma_int_clr;

    always @(posedge clk or negedge resetn) begin
        if (~resetn) begin
            dma_finish_reg <= 1'b0;
        end else begin
            if ((state == S_JUDGE) && (remain_packet_count == 32'h0)) begin
                dma_finish_reg <= 1'b1;
            end else if (dma_int_clr) begin
                dma_finish_reg <= 1'b0;
            end
        end
    end

    // ===== memreq_axi instantiation =====
    memreq_axi u_memreq_axi (
        .clk              ( clk             ),
        .rst_n            ( resetn          ),
        // Read interface
        .rd_req           ( rd_req_r        ),
        .rd_addr          ( rd_addr_r       ),
        .rd_burst_len     ( rd_burst_len_r  ),
        .rd_busy          ( rd_busy         ),
        .rd_beat_valid    ( rd_beat_valid   ),
        .rd_beat_data     ( rd_beat_data    ),
        .rd_done          ( rd_done         ),
        // Write interface
        .wr_req           ( wr_req_r        ),
        .wr_addr          ( wr_addr_r       ),
        .wr_data          ( wr_data_w       ),
        .wr_data_valid    ( wr_data_valid_w ),
        .wr_burst_len     ( wr_burst_len_r  ),
        .wr_busy          ( wr_busy         ),
        .wr_beat_ack      ( wr_beat_ack     ),
        .wr_done          ( wr_done         ),
        // AXI read address channel
        .arid             ( arid            ),
        .araddr           ( araddr          ),
        .arlen            ( arlen           ),
        .arsize           ( arsize          ),
        .arburst          ( arburst         ),
        .arlock           ( arlock          ),
        .arcache          ( arcache         ),
        .arprot           ( arprot          ),
        .arvalid          ( arvalid         ),
        .arready          ( arready         ),
        // AXI read data channel
        .rid              ( rid             ),
        .rdata            ( rdata           ),
        .rresp            ( rresp           ),
        .rlast            ( rlast           ),
        .rvalid           ( rvalid          ),
        .rready           ( rready          ),
        // AXI write address channel
        .awid             ( awid            ),
        .awaddr           ( awaddr          ),
        .awlen            ( awlen           ),
        .awsize           ( awsize          ),
        .awburst          ( awburst         ),
        .awlock           ( awlock          ),
        .awcache          ( awcache         ),
        .awprot           ( awprot          ),
        .awvalid          ( awvalid         ),
        .awready          ( awready         ),
        // AXI write data channel
        .wid              ( wid             ),
        .wdata            ( wdata           ),
        .wstrb            ( wstrb           ),
        .wlast            ( wlast           ),
        .wvalid           ( wvalid          ),
        .wready           ( wready          ),
        // AXI write response channel
        .bid              ( bid             ),
        .bresp            ( bresp           ),
        .bvalid           ( bvalid          ),
        .bready           ( bready          )
    );

endmodule
