// Minimal AXI4 round-robin 2-master -> 1-slave arbiter.
// Matches AxiCrossbar_2x8 master port: 4-bit id, 1-bit lock, no WID.
// At most one outstanding AR and one outstanding write (AW/W/B).

module axi_rr_2to1 (
    input  wire        clk,
    input  wire        resetn,

    // ---- master 0 ----
    input  wire        m0_awvalid,
    output wire        m0_awready,
    input  wire [31:0] m0_awaddr,
    input  wire [3:0]  m0_awid,
    input  wire [7:0]  m0_awlen,
    input  wire [2:0]  m0_awsize,
    input  wire [1:0]  m0_awburst,
    input  wire        m0_awlock,
    input  wire [3:0]  m0_awcache,
    input  wire [2:0]  m0_awprot,
    input  wire        m0_wvalid,
    output wire        m0_wready,
    input  wire [31:0] m0_wdata,
    input  wire [3:0]  m0_wstrb,
    input  wire        m0_wlast,
    output wire        m0_bvalid,
    input  wire        m0_bready,
    output wire [3:0]  m0_bid,
    output wire [1:0]  m0_bresp,
    input  wire        m0_arvalid,
    output wire        m0_arready,
    input  wire [31:0] m0_araddr,
    input  wire [3:0]  m0_arid,
    input  wire [7:0]  m0_arlen,
    input  wire [2:0]  m0_arsize,
    input  wire [1:0]  m0_arburst,
    input  wire        m0_arlock,
    input  wire [3:0]  m0_arcache,
    input  wire [2:0]  m0_arprot,
    output wire        m0_rvalid,
    input  wire        m0_rready,
    output wire [31:0] m0_rdata,
    output wire [3:0]  m0_rid,
    output wire [1:0]  m0_rresp,
    output wire        m0_rlast,

    // ---- master 1 ----
    input  wire        m1_awvalid,
    output wire        m1_awready,
    input  wire [31:0] m1_awaddr,
    input  wire [3:0]  m1_awid,
    input  wire [7:0]  m1_awlen,
    input  wire [2:0]  m1_awsize,
    input  wire [1:0]  m1_awburst,
    input  wire        m1_awlock,
    input  wire [3:0]  m1_awcache,
    input  wire [2:0]  m1_awprot,
    input  wire        m1_wvalid,
    output wire        m1_wready,
    input  wire [31:0] m1_wdata,
    input  wire [3:0]  m1_wstrb,
    input  wire        m1_wlast,
    output wire        m1_bvalid,
    input  wire        m1_bready,
    output wire [3:0]  m1_bid,
    output wire [1:0]  m1_bresp,
    input  wire        m1_arvalid,
    output wire        m1_arready,
    input  wire [31:0] m1_araddr,
    input  wire [3:0]  m1_arid,
    input  wire [7:0]  m1_arlen,
    input  wire [2:0]  m1_arsize,
    input  wire [1:0]  m1_arburst,
    input  wire        m1_arlock,
    input  wire [3:0]  m1_arcache,
    input  wire [2:0]  m1_arprot,
    output wire        m1_rvalid,
    input  wire        m1_rready,
    output wire [31:0] m1_rdata,
    output wire [3:0]  m1_rid,
    output wire [1:0]  m1_rresp,
    output wire        m1_rlast,

    // ---- slave ----
    output wire        s_awvalid,
    input  wire        s_awready,
    output wire [31:0] s_awaddr,
    output wire [3:0]  s_awid,
    output wire [7:0]  s_awlen,
    output wire [2:0]  s_awsize,
    output wire [1:0]  s_awburst,
    output wire        s_awlock,
    output wire [3:0]  s_awcache,
    output wire [2:0]  s_awprot,
    output wire        s_wvalid,
    input  wire        s_wready,
    output wire [31:0] s_wdata,
    output wire [3:0]  s_wstrb,
    output wire        s_wlast,
    input  wire        s_bvalid,
    output wire        s_bready,
    input  wire [3:0]  s_bid,
    input  wire [1:0]  s_bresp,
    output wire        s_arvalid,
    input  wire        s_arready,
    output wire [31:0] s_araddr,
    output wire [3:0]  s_arid,
    output wire [7:0]  s_arlen,
    output wire [2:0]  s_arsize,
    output wire [1:0]  s_arburst,
    output wire        s_arlock,
    output wire [3:0]  s_arcache,
    output wire [2:0]  s_arprot,
    input  wire        s_rvalid,
    output wire        s_rready,
    input  wire [31:0] s_rdata,
    input  wire [3:0]  s_rid,
    input  wire [1:0]  s_rresp,
    input  wire        s_rlast
);

    // ---------------- AR / R ----------------
    reg  ar_busy;
    reg  ar_sel;       // owner of outstanding read
    reg  ar_rr_pri;    // 1 -> prefer m1 next when both request

    wire ar_idle   = ~ar_busy;
    wire ar_req    = m0_arvalid | m1_arvalid;
    wire ar_pick1  = (m0_arvalid & m1_arvalid) ? ar_rr_pri : m1_arvalid;
    wire ar_sel_c  = ar_idle ? ar_pick1 : ar_sel;

    assign s_arvalid = ar_idle & ar_req;
    assign s_araddr  = ar_sel_c ? m1_araddr  : m0_araddr;
    assign s_arid    = ar_sel_c ? m1_arid    : m0_arid;
    assign s_arlen   = ar_sel_c ? m1_arlen   : m0_arlen;
    assign s_arsize  = ar_sel_c ? m1_arsize  : m0_arsize;
    assign s_arburst = ar_sel_c ? m1_arburst : m0_arburst;
    assign s_arlock  = ar_sel_c ? m1_arlock  : m0_arlock;
    assign s_arcache = ar_sel_c ? m1_arcache : m0_arcache;
    assign s_arprot  = ar_sel_c ? m1_arprot  : m0_arprot;

    assign m0_arready = ar_idle & ~ar_sel_c & s_arready & m0_arvalid;
    assign m1_arready = ar_idle &  ar_sel_c & s_arready & m1_arvalid;

    assign m0_rvalid = ar_busy & ~ar_sel & s_rvalid;
    assign m1_rvalid = ar_busy &  ar_sel & s_rvalid;
    assign m0_rdata  = s_rdata;
    assign m1_rdata  = s_rdata;
    assign m0_rid    = s_rid;
    assign m1_rid    = s_rid;
    assign m0_rresp  = s_rresp;
    assign m1_rresp  = s_rresp;
    assign m0_rlast  = s_rlast;
    assign m1_rlast  = s_rlast;
    assign s_rready  = ar_busy & (ar_sel ? m1_rready : m0_rready);

    always @(posedge clk) begin
        if (!resetn) begin
            ar_busy   <= 1'b0;
            ar_sel    <= 1'b0;
            ar_rr_pri <= 1'b0;
        end else if (ar_idle & ar_req & s_arready) begin
            ar_busy   <= 1'b1;
            ar_sel    <= ar_sel_c;
            ar_rr_pri <= ~ar_sel_c;
        end else if (ar_busy & s_rvalid & s_rready & s_rlast) begin
            ar_busy   <= 1'b0;
        end
    end

    // ---------------- AW / W / B ----------------
    localparam [1:0] W_IDLE = 2'd0;
    localparam [1:0] W_DATA = 2'd1;
    localparam [1:0] W_RESP = 2'd2;

    reg  [1:0] w_state;
    reg        w_sel;
    reg        aw_rr_pri;

    wire aw_req0  = m0_awvalid;
    wire aw_req1  = m1_awvalid;
    wire aw_pick1 = (aw_req0 & aw_req1) ? aw_rr_pri : aw_req1;
    wire aw_sel_c = (w_state == W_IDLE) ? aw_pick1 : w_sel;

    assign s_awvalid = (w_state == W_IDLE) & (aw_req0 | aw_req1);
    assign s_awaddr  = aw_sel_c ? m1_awaddr  : m0_awaddr;
    assign s_awid    = aw_sel_c ? m1_awid    : m0_awid;
    assign s_awlen   = aw_sel_c ? m1_awlen   : m0_awlen;
    assign s_awsize  = aw_sel_c ? m1_awsize  : m0_awsize;
    assign s_awburst = aw_sel_c ? m1_awburst : m0_awburst;
    assign s_awlock  = aw_sel_c ? m1_awlock  : m0_awlock;
    assign s_awcache = aw_sel_c ? m1_awcache : m0_awcache;
    assign s_awprot  = aw_sel_c ? m1_awprot  : m0_awprot;

    assign m0_awready = (w_state == W_IDLE) & ~aw_sel_c & s_awready & aw_req0;
    assign m1_awready = (w_state == W_IDLE) &  aw_sel_c & s_awready & aw_req1;

    assign s_wvalid = (w_state == W_DATA) & (w_sel ? m1_wvalid : m0_wvalid);
    assign s_wdata  = w_sel ? m1_wdata : m0_wdata;
    assign s_wstrb  = w_sel ? m1_wstrb : m0_wstrb;
    assign s_wlast  = w_sel ? m1_wlast : m0_wlast;
    assign m0_wready = (w_state == W_DATA) & ~w_sel & s_wready;
    assign m1_wready = (w_state == W_DATA) &  w_sel & s_wready;

    assign m0_bvalid = (w_state == W_RESP) & ~w_sel & s_bvalid;
    assign m1_bvalid = (w_state == W_RESP) &  w_sel & s_bvalid;
    assign m0_bid    = s_bid;
    assign m1_bid    = s_bid;
    assign m0_bresp  = s_bresp;
    assign m1_bresp  = s_bresp;
    assign s_bready  = (w_state == W_RESP) & (w_sel ? m1_bready : m0_bready);

    always @(posedge clk) begin
        if (!resetn) begin
            w_state   <= W_IDLE;
            w_sel     <= 1'b0;
            aw_rr_pri <= 1'b0;
        end else begin
            case (w_state)
                W_IDLE: begin
                    if ((aw_req0 | aw_req1) & s_awready) begin
                        w_sel     <= aw_sel_c;
                        aw_rr_pri <= ~aw_sel_c;
                        w_state   <= W_DATA;
                    end
                end
                W_DATA: begin
                    if (s_wvalid & s_wready & s_wlast)
                        w_state <= W_RESP;
                end
                W_RESP: begin
                    if (s_bvalid & s_bready)
                        w_state <= W_IDLE;
                end
                default: w_state <= W_IDLE;
            endcase
        end
    end

endmodule
