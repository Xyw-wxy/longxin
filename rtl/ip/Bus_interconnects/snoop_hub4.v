// Write-through snoop hub for 4-core coherency (milestone-1).
// On any store we, broadcast invalidate {tag,index} to the other three.
// If multiple stores in the same cycle, priority: c0 > c1 > c2 > c3
// (losers' snoop payloads are dropped that cycle).

module snoop_hub4 (
    input  wire        clk,
    input  wire        resetn,

    input  wire        c0_we,
    input  wire [31:0] c0_addr,
    input  wire        c1_we,
    input  wire [31:0] c1_addr,
    input  wire        c2_we,
    input  wire [31:0] c2_addr,
    input  wire        c3_we,
    input  wire [31:0] c3_addr,

    output reg         c0_inv,
    output reg  [7:0]  c0_index,
    output reg  [19:0] c0_tag,
    output reg         c1_inv,
    output reg  [7:0]  c1_index,
    output reg  [19:0] c1_tag,
    output reg         c2_inv,
    output reg  [7:0]  c2_index,
    output reg  [19:0] c2_tag,
    output reg         c3_inv,
    output reg  [7:0]  c3_index,
    output reg  [19:0] c3_tag
);

    // Address layout matches openLA500 cache: {tag[31:12], index[11:4], offset[3:0]}
    wire [7:0]  c0_index_w = c0_addr[11:4];
    wire [7:0]  c1_index_w = c1_addr[11:4];
    wire [7:0]  c2_index_w = c2_addr[11:4];
    wire [7:0]  c3_index_w = c3_addr[11:4];
    wire [19:0] c0_tag_w   = c0_addr[31:12];
    wire [19:0] c1_tag_w   = c1_addr[31:12];
    wire [19:0] c2_tag_w   = c2_addr[31:12];
    wire [19:0] c3_tag_w   = c3_addr[31:12];

    wire        any_we = c0_we | c1_we | c2_we | c3_we;
    wire [1:0]  winner = c0_we ? 2'd0 :
                         c1_we ? 2'd1 :
                         c2_we ? 2'd2 : 2'd3;

    wire [7:0]  win_index = (winner == 2'd0) ? c0_index_w :
                            (winner == 2'd1) ? c1_index_w :
                            (winner == 2'd2) ? c2_index_w : c3_index_w;
    wire [19:0] win_tag   = (winner == 2'd0) ? c0_tag_w :
                            (winner == 2'd1) ? c1_tag_w :
                            (winner == 2'd2) ? c2_tag_w : c3_tag_w;

    always @(posedge clk) begin
        if (!resetn) begin
            c0_inv   <= 1'b0;
            c1_inv   <= 1'b0;
            c2_inv   <= 1'b0;
            c3_inv   <= 1'b0;
            c0_index <= 8'b0;
            c1_index <= 8'b0;
            c2_index <= 8'b0;
            c3_index <= 8'b0;
            c0_tag   <= 20'b0;
            c1_tag   <= 20'b0;
            c2_tag   <= 20'b0;
            c3_tag   <= 20'b0;
        end else begin
            c0_inv <= any_we & (winner != 2'd0);
            c1_inv <= any_we & (winner != 2'd1);
            c2_inv <= any_we & (winner != 2'd2);
            c3_inv <= any_we & (winner != 2'd3);
            if (any_we) begin
                if (winner != 2'd0) begin
                    c0_index <= win_index;
                    c0_tag   <= win_tag;
                end
                if (winner != 2'd1) begin
                    c1_index <= win_index;
                    c1_tag   <= win_tag;
                end
                if (winner != 2'd2) begin
                    c2_index <= win_index;
                    c2_tag   <= win_tag;
                end
                if (winner != 2'd3) begin
                    c3_index <= win_index;
                    c3_tag   <= win_tag;
                end
            end
        end
    end

endmodule
