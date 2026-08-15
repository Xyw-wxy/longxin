// Copyright 2018 ETH Zurich and University of Bologna.
// Copyright and related rights are licensed under the Solderpad Hardware
// License, Version 0.51 (the "License"); you may not use this file except in
// compliance with the License.  You may obtain a copy of the License at
// http://solderpad.org/licenses/SHL-0.51. Unless required by applicable law
// or agreed to in writing, software, hardware and materials distributed under
// this License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR
// CONDITIONS OF ANY KIND, either express or implied. See the License for the
// specific language governing permissions and limitations under the License.
//
// ----------------------------
// AXI to SRAM Adapter
// ----------------------------
// Author: Florian Zaruba (zarubaf@iis.ee.ethz.ch)
//
// Description: Manages AXI transactions
//              Supports all burst accesses but only on aligned addresses and with full data width.
//              Assertions should guide you if there is something unsupported happening.
//
module axi2sram_sp_external #(
    parameter AXI_ID_WIDTH      = 5,
    parameter AXI_ADDR_WIDTH    = 32,
    parameter AXI_DATA_WIDTH    = 32,
    /* 1: accept next AR on penultimate beat (matmul ExtRAM only).
     * Keep 0 on BaseRAM/CPU path — early AR broke I-fetch at 59MHz. */
    parameter ENABLE_EARLY_AR_PEND = 0
)(
    input                         clk,
    input                         resetn,

    input     [AXI_ADDR_WIDTH-1:0] s_araddr ,
    input     [1               :0] s_arburst,
    input     [3               :0] s_arcache,
    input     [AXI_ID_WIDTH-1  :0] s_arid   ,
    input     [7               :0] s_arlen  ,
    input                          s_arlock ,
    input     [2               :0] s_arprot ,
    output reg                        s_arready,
    input     [2               :0] s_arsize ,
    input                          s_arvalid,
    input     [AXI_ADDR_WIDTH-1:0] s_awaddr ,
    input     [1               :0] s_awburst,
    input     [3               :0] s_awcache,
    input     [AXI_ID_WIDTH-1  :0] s_awid   ,
    input     [7               :0] s_awlen  ,
    input                          s_awlock ,
    input     [2               :0] s_awprot ,
    output reg                        s_awready,
    input     [2               :0] s_awsize ,
    input                          s_awvalid,
    output reg   [AXI_ID_WIDTH-1  :0] s_bid    ,
    input                          s_bready ,
    output reg   [1               :0] s_bresp  ,
    output reg                        s_bvalid ,
    output reg   [AXI_DATA_WIDTH-1:0] s_rdata  ,
    output reg   [AXI_ID_WIDTH-1    :0] s_rid    ,
    output reg                        s_rlast  ,
    input                          s_rready ,
    output reg   [1               :0] s_rresp  ,
    output reg                        s_rvalid ,
    input     [AXI_DATA_WIDTH-1:0] s_wdata  ,
    input                          s_wlast  ,
    output reg                        s_wready ,
    input     [AXI_DATA_WIDTH/8-1:0] s_wstrb  ,
    input                          s_wvalid ,

    output  reg                       req_o,
    output  reg                       we_o,
    output  reg [AXI_ADDR_WIDTH-1:0]   addr_o,
    output  reg [AXI_DATA_WIDTH/8-1:0] be_o,
    output  reg [AXI_DATA_WIDTH-1:0]   data_o,
    input   [AXI_DATA_WIDTH-1:0]   data_i
);
    // AXI has the following rules governing the use of bursts:
    // - for wrapping bursts, the burst length must be 2, 4, 8, or 16
    // - a burst must not cross a 4KB address boundary
    // - early termination of bursts is not supported.

    localparam LOG_NR_BYTES = $clog2(AXI_DATA_WIDTH/8);

    reg [AXI_ID_WIDTH-1:0]   ax_req_d_id;
    reg [AXI_ADDR_WIDTH-1:0] ax_req_d_addr;
    reg [7:0]                ax_req_d_len;
    reg [2:0]                ax_req_d_size;
    reg [1:0]                ax_req_d_burst;

    reg [AXI_ID_WIDTH-1:0]   ax_req_q_id;
    reg [AXI_ADDR_WIDTH-1:0] ax_req_q_addr;
    reg [7:0]                ax_req_q_len;
    reg [2:0]                ax_req_q_size;
    reg [1:0]                ax_req_q_burst;

    reg [2:0]                state_d;
    reg [2:0]                state_q;

    localparam              IDLE        = 3'h0;
    localparam              READ        = 3'h1;
    localparam              WRITE       = 3'h2;
    localparam              SEND_B      = 3'h3;
    localparam              WAIT_WVALID = 3'h4;
    localparam              WRITE_NOP   = 3'h5;
    localparam              READ_ADDR   = 3'h6;

    localparam              FIXED       = 2'b00;
    localparam              INCR        = 2'b01;
    localparam              WRAP        = 2'b10;
    
    reg [AXI_ADDR_WIDTH-1:0] req_addr_d, req_addr_q;
    reg [7:0]                cnt_d, cnt_q;
    reg [AXI_DATA_WIDTH-1:0] rdata_q;
    /* Pre-register wrap math so len/CARRY is not on the same-cycle addr_o path. */
    reg [AXI_ADDR_WIDTH-1:0] wrap_boundary_q;
    reg [AXI_ADDR_WIDTH-1:0] upper_wrap_boundary_q;
    reg [AXI_ADDR_WIDTH-1:0] wrap_boundary_d;
    reg [AXI_ADDR_WIDTH-1:0] upper_wrap_boundary_d;

    function automatic [AXI_ADDR_WIDTH-1:0] get_wrap_boundary;
        input [AXI_ADDR_WIDTH-1:0] unaligned_address;
        input [7:0] len;
    begin
        get_wrap_boundary = 'h0;
        //  for wrapping transfers ax_len can only be of size 1, 3, 7 or 15
        if (len == 4'b1)
            get_wrap_boundary[AXI_ADDR_WIDTH-1:1+LOG_NR_BYTES] = unaligned_address[AXI_ADDR_WIDTH-1:1+LOG_NR_BYTES];
        else if (len == 4'b11)
            get_wrap_boundary[AXI_ADDR_WIDTH-1:2+LOG_NR_BYTES] = unaligned_address[AXI_ADDR_WIDTH-1:2+LOG_NR_BYTES];
        else if (len == 4'b111)
            get_wrap_boundary[AXI_ADDR_WIDTH-1:3+LOG_NR_BYTES] = unaligned_address[AXI_ADDR_WIDTH-3:2+LOG_NR_BYTES];
        else if (len == 4'b1111)
            get_wrap_boundary[AXI_ADDR_WIDTH-1:4+LOG_NR_BYTES] = unaligned_address[AXI_ADDR_WIDTH-3:4+LOG_NR_BYTES];
    end
    endfunction

    reg [AXI_ADDR_WIDTH-1:0] aligned_address;
    reg [AXI_ADDR_WIDTH-1:0] cons_addr;
    reg [AXI_ADDR_WIDTH-1:0] next_addr;
    /* ahead_addr_q = next beat address, computed one cycle early so READ/WRITE
     * can switch pins with FF->OBUF timing (keeps same-cycle advance semantics). */
    reg [AXI_ADDR_WIDTH-1:0] ahead_addr_q, ahead_addr_d;

    /* Accept next AR one beat before rlast so master may drop arvalid
     * after early handshake (matmul m_ar_queued) without an IDLE bubble. */
    reg                        ar_pend_q, ar_pend_d;
    reg [AXI_ID_WIDTH-1:0]     pend_id_q, pend_id_d;
    reg [AXI_ADDR_WIDTH-1:0]   pend_addr_q, pend_addr_d;
    reg [7:0]                  pend_len_q, pend_len_d;
    reg [2:0]                  pend_size_q, pend_size_d;
    reg [1:0]                  pend_burst_q, pend_burst_d;
    reg [AXI_ADDR_WIDTH-1:0]   pend_wrap_lo_q, pend_wrap_lo_d;
    reg [AXI_ADDR_WIDTH-1:0]   pend_wrap_hi_q, pend_wrap_hi_d;

    function automatic [AXI_ADDR_WIDTH-1:0] calc_beat_addr;
        input [AXI_ADDR_WIDTH-1:0] base_addr;
        input [7:0]                beat_cnt;
        input [1:0]                burst;
        input [7:0]                len;
        input [AXI_ADDR_WIDTH-1:0] wrap_lo;
        input [AXI_ADDR_WIDTH-1:0] wrap_hi;
        reg   [AXI_ADDR_WIDTH-1:0] aligned, cons;
    begin
        aligned = {base_addr[AXI_ADDR_WIDTH-1:LOG_NR_BYTES], {LOG_NR_BYTES{1'b0}}};
        cons = aligned + (beat_cnt << LOG_NR_BYTES);
        if (burst == WRAP) begin
            if (cons == wrap_hi)
                calc_beat_addr = wrap_lo;
            else if (cons > wrap_hi)
                calc_beat_addr = base_addr + ((beat_cnt - len) << LOG_NR_BYTES);
            else
                calc_beat_addr = cons;
        end else begin
            calc_beat_addr = cons;
        end
    end
    endfunction

    always @ (*) begin
        // address generation (INCR/FIXED: no ax_req_q_len in this adder)
        aligned_address = {ax_req_q_addr[AXI_ADDR_WIDTH-1:LOG_NR_BYTES], {{LOG_NR_BYTES}{1'b0}}};
        cons_addr = aligned_address + (cnt_q << LOG_NR_BYTES);
        next_addr = calc_beat_addr(ax_req_q_addr, cnt_q, ax_req_q_burst, ax_req_q_len,
                                   wrap_boundary_q, upper_wrap_boundary_q);

        // Transaction attributes
        // default assignments
        state_d         = state_q;
        ax_req_d_id     = ax_req_q_id;
        ax_req_d_addr   = ax_req_q_addr;
        ax_req_d_len    = ax_req_q_len;
        ax_req_d_size   = ax_req_q_size;
        ax_req_d_burst  = ax_req_q_burst;
        req_addr_d      = req_addr_q;
        cnt_d           = cnt_q;
        ahead_addr_d    = ahead_addr_q;
        wrap_boundary_d = wrap_boundary_q;
        upper_wrap_boundary_d = upper_wrap_boundary_q;
        ar_pend_d       = ar_pend_q;
        pend_id_d       = pend_id_q;
        pend_addr_d     = pend_addr_q;
        pend_len_d      = pend_len_q;
        pend_size_d     = pend_size_q;
        pend_burst_d    = pend_burst_q;
        pend_wrap_lo_d  = pend_wrap_lo_q;
        pend_wrap_hi_d  = pend_wrap_hi_q;
        // Memory default assignments
        data_o = s_wdata;
        be_o   = s_wstrb;
        we_o   = 1'b0;
        req_o  = 1'b0;
        addr_o = 'h0;
        // AXI assignments
        // request
        s_awready = 1'b0;
        s_arready = 1'b0;
        // read response channel
        s_rvalid  = 1'b0;
        s_rresp   = 'h0;
        s_rlast   = 1'b0;
        s_rid     = ax_req_q_id;
        s_rdata   = rdata_q;
        // slave write data channel
        s_wready  = 1'b0;
        // write response channel
        s_bvalid  = 1'b0;
        s_bresp   = 1'b0;
        s_bid     = 1'b0;

        case (state_q)

            IDLE: begin
                // Wait for a read or write
                // ------------
                // Read
                // ------------
                if (s_arvalid) begin
                    s_arready = 1'b1;
                    // sample ax
                    ax_req_d_id     = s_arid;
                    ax_req_d_addr   = s_araddr;
                    ax_req_d_len    = s_arlen;
                    ax_req_d_size   = s_arsize;
                    ax_req_d_burst  = s_arburst;
                    wrap_boundary_d = get_wrap_boundary(s_araddr, s_arlen);
                    upper_wrap_boundary_d = get_wrap_boundary(s_araddr, s_arlen)
                                            + ((s_arlen + 8'd1) << LOG_NR_BYTES);
                    state_d        = READ;
                    //  we can request the first address, this saves us time
                    req_o          = 1'b1;
                    addr_o         = s_araddr;
                    // save the address
                    req_addr_d     = s_araddr;
                    // save the ar_len
                    cnt_d          = 1;
                    // Precompute beat-1 address for next advance (FF->pin)
                    ahead_addr_d   = calc_beat_addr(s_araddr, 8'd1, s_arburst, s_arlen,
                                                    wrap_boundary_d, upper_wrap_boundary_d);
                // ------------
                // Write
                // ------------
                end else if (s_awvalid) begin
                    s_awready = 1'b1;
                    s_wready  = 1'b1;
                    addr_o         = s_awaddr;
                    // sample ax
                    ax_req_d_id     = s_awid;
                    ax_req_d_addr   = s_awaddr;
                    ax_req_d_len    = s_awlen;
                    ax_req_d_size   = s_awsize;
                    ax_req_d_burst  = s_awburst;
                    wrap_boundary_d = get_wrap_boundary(s_awaddr, s_awlen);
                    upper_wrap_boundary_d = get_wrap_boundary(s_awaddr, s_awlen)
                                            + ((s_awlen + 8'd1) << LOG_NR_BYTES);
                    // we've got our first w_valid so start the write process
                    if (s_wvalid) begin
                        req_o          = 1'b1;
                        we_o           = 1'b1;
                        state_d        = (s_wlast) ? SEND_B : WRITE_NOP;
                        cnt_d          = 1;
                        ahead_addr_d   = calc_beat_addr(s_awaddr, 8'd1, s_awburst, s_awlen,
                                                        wrap_boundary_d, upper_wrap_boundary_d);
                    // we still have to wait for the first w_valid to arrive
                    end else
                        state_d = WAIT_WVALID;
                end
            end

            // ~> we are still missing a w_valid
            WAIT_WVALID: begin
                s_wready = 1'b1;
                addr_o = ax_req_q_addr;
                // we can now make our first request
                if (s_wvalid) begin
                    req_o          = 1'b1;
                    we_o           = 1'b1;
                    state_d        = (s_wlast) ? SEND_B : WRITE;
                    cnt_d          = 1;
                    ahead_addr_d   = calc_beat_addr(ax_req_q_addr, 8'd1, ax_req_q_burst, ax_req_q_len,
                                                    wrap_boundary_q, upper_wrap_boundary_q);
                end
            end

            READ: begin
                // keep request to memory high
                req_o  = 1'b1;
                addr_o = req_addr_q;
                // send the response (registered data from previous cycle)
                s_rvalid = 1'b1;
                s_rid    = ax_req_q_id;
                s_rlast  = (cnt_q == ax_req_q_len + 1);
                /* Early-accept next AR into pend_* any mid-burst beat
                 * (cnt 2..len). Wide window so a registered m_pre_ar that
                 * rises a few cycles late still hits before rlast — avoids
                 * IDLE bubbles. ExtRAM path only (ENABLE_EARLY_AR_PEND). */
                if (ENABLE_EARLY_AR_PEND && !ar_pend_q && s_arvalid &&
                    (ax_req_q_len >= 8'd2) &&
                    (cnt_q >= 8'd2) && (cnt_q <= ax_req_q_len)) begin
                    s_arready      = 1'b1;
                    ar_pend_d      = 1'b1;
                    pend_id_d      = s_arid;
                    pend_addr_d    = s_araddr;
                    pend_len_d     = s_arlen;
                    pend_size_d    = s_arsize;
                    pend_burst_d   = s_arburst;
                    pend_wrap_lo_d = get_wrap_boundary(s_araddr, s_arlen);
                    pend_wrap_hi_d = get_wrap_boundary(s_araddr, s_arlen)
                                     + ((s_arlen + 8'd1) << LOG_NR_BYTES);
                end
                // check that the master is ready
                if (s_rready) begin
                    if (s_rlast) begin
                        if (ENABLE_EARLY_AR_PEND && ar_pend_q) begin
                            // Next burst was early-accepted — zero IDLE gap
                            ax_req_d_id     = pend_id_q;
                            ax_req_d_addr   = pend_addr_q;
                            ax_req_d_len    = pend_len_q;
                            ax_req_d_size   = pend_size_q;
                            ax_req_d_burst  = pend_burst_q;
                            wrap_boundary_d = pend_wrap_lo_q;
                            upper_wrap_boundary_d = pend_wrap_hi_q;
                            req_addr_d      = pend_addr_q;
                            cnt_d           = 1;
                            addr_o          = pend_addr_q;
                            ahead_addr_d    = calc_beat_addr(pend_addr_q, 8'd1, pend_burst_q,
                                                             pend_len_q, pend_wrap_lo_q,
                                                             pend_wrap_hi_q);
                            ar_pend_d       = 1'b0;
                            state_d         = READ;
                        end else if (s_arvalid) begin
                            // Back-to-back burst: accept AR on rlast
                            s_arready       = 1'b1;
                            ax_req_d_id     = s_arid;
                            ax_req_d_addr   = s_araddr;
                            ax_req_d_len    = s_arlen;
                            ax_req_d_size   = s_arsize;
                            ax_req_d_burst  = s_arburst;
                            wrap_boundary_d = get_wrap_boundary(s_araddr, s_arlen);
                            upper_wrap_boundary_d = get_wrap_boundary(s_araddr, s_arlen)
                                                    + ((s_arlen + 8'd1) << LOG_NR_BYTES);
                            req_addr_d      = s_araddr;
                            cnt_d           = 1;
                            addr_o          = s_araddr;
                            ahead_addr_d    = calc_beat_addr(s_araddr, 8'd1, s_arburst, s_arlen,
                                                             wrap_boundary_d, upper_wrap_boundary_d);
                            state_d         = READ;
                        end else begin
                            ar_pend_d = 1'b0;
                            state_d   = IDLE;
                        end
                    end
                    else begin
                        // Same-cycle advance via pre-registered ahead_addr (FF->pin).
                        addr_o     = ahead_addr_q;
                        cnt_d      = cnt_q + 1;
                        req_addr_d = ahead_addr_q;
                        ahead_addr_d = calc_beat_addr(ax_req_q_addr, cnt_q + 8'd1,
                                                      ax_req_q_burst, ax_req_q_len,
                                                      wrap_boundary_q, upper_wrap_boundary_q);
                        state_d    = READ;
                    end
                end
            end

            READ_ADDR: begin
                // keep request to memory high
                req_o  = 1'b1;
                // send the response
                s_rvalid = 1'b0;
                addr_o     = ahead_addr_q;
                cnt_d      = cnt_q + 1;
                req_addr_d = ahead_addr_q;
                ahead_addr_d = calc_beat_addr(ax_req_q_addr, cnt_q + 8'd1,
                                              ax_req_q_burst, ax_req_q_len,
                                              wrap_boundary_q, upper_wrap_boundary_q);
                state_d    = READ;
            end

            //ext SRAM need nop between continuous write operations
            WRITE_NOP: begin
                s_wready = 1'b0;
                state_d  = WRITE;
            end

            // ~> we already wrote the first word here
            WRITE: begin

                s_wready = 1'b1;
                state_d  = WRITE_NOP;

                // consume a word here
                if (s_wvalid) begin
                    req_o         = 1'b1;
                    we_o          = 1'b1;
                    addr_o        = ahead_addr_q;
                    req_addr_d    = ahead_addr_q;
                    cnt_d         = cnt_q + 1;
                    ahead_addr_d  = calc_beat_addr(ax_req_q_addr, cnt_q + 8'd1,
                                                   ax_req_q_burst, ax_req_q_len,
                                                   wrap_boundary_q, upper_wrap_boundary_q);

                    if (s_wlast)
                        state_d = SEND_B;
                end
            end
            // ~> send a write acknowledge back
            SEND_B: begin
                s_bvalid = 1'b1;
                s_bid    = ax_req_q_id;
                if (s_bready)
                    state_d = IDLE;
            end

        endcase
    end

    // --------------
    // Registers
    // --------------
    always @(posedge clk or negedge resetn) begin
        if (~resetn) begin
            state_q         <= IDLE;
            ax_req_q_addr   <= 32'h0;
            ax_req_q_burst  <= 2'h0;
            ax_req_q_id     <= 'h0;
            ax_req_q_len    <= 8'h0;
            ax_req_q_size   <= 3'h0;
            req_addr_q      <= 'h0;
            cnt_q           <= 8'h0;
            ahead_addr_q    <= 'h0;
            rdata_q         <= 'h0;
            wrap_boundary_q <= 'h0;
            upper_wrap_boundary_q <= 'h0;
            ar_pend_q       <= 1'b0;
            pend_id_q       <= 'h0;
            pend_addr_q     <= 'h0;
            pend_len_q      <= 8'h0;
            pend_size_q     <= 3'h0;
            pend_burst_q    <= 2'h0;
            pend_wrap_lo_q  <= 'h0;
            pend_wrap_hi_q  <= 'h0;
        end else begin
            state_q         <= state_d;
            ax_req_q_addr   <= ax_req_d_addr;
            ax_req_q_burst  <= ax_req_d_burst;
            ax_req_q_id     <= ax_req_d_id;
            ax_req_q_len    <= ax_req_d_len;
            ax_req_q_size   <= ax_req_d_size;
            req_addr_q      <= req_addr_d;
            cnt_q           <= cnt_d;
            ahead_addr_q    <= ahead_addr_d;
            rdata_q         <= data_i;
            wrap_boundary_q <= wrap_boundary_d;
            upper_wrap_boundary_q <= upper_wrap_boundary_d;
            ar_pend_q       <= ar_pend_d;
            pend_id_q       <= pend_id_d;
            pend_addr_q     <= pend_addr_d;
            pend_len_q      <= pend_len_d;
            pend_size_q     <= pend_size_d;
            pend_burst_q    <= pend_burst_d;
            pend_wrap_lo_q  <= pend_wrap_lo_d;
            pend_wrap_hi_q  <= pend_wrap_hi_d;
        end
    end


    // always @(posedge clk or negedge resetn) begin
    //     if (~resetn) begin
    //         s_rdata         <= 'h0;     
    //     end else begin
    //         if(req_o == 1'b1 && we_o == 1'b0)
    //             s_rdata     <= data_i;
    //         else
    //             s_rdata     <= s_rdata;
    //     end
    // end

endmodule

