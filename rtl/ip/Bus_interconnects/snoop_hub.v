// Write-through snoop hub for dual-core coherency.
// When core A stores, pulse invalidate on core B with {tag,index} so D$
// can match tags (index-only invalidates thrash private stacks).
module snoop_hub (
    input  wire        clk,
    input  wire        resetn,

    input  wire        c0_we,
    input  wire [31:0] c0_addr,
    input  wire        c1_we,
    input  wire [31:0] c1_addr,

    output reg         c0_inv,
    output reg  [7:0]  c0_index,
    output reg  [19:0] c0_tag,
    output reg         c1_inv,
    output reg  [7:0]  c1_index,
    output reg  [19:0] c1_tag
);

    // Address layout matches openLA500 cache: {tag[31:12], index[11:4], offset[3:0]}
    wire [7:0]  c0_index_w = c0_addr[11:4];
    wire [7:0]  c1_index_w = c1_addr[11:4];
    wire [19:0] c0_tag_w   = c0_addr[31:12];
    wire [19:0] c1_tag_w   = c1_addr[31:12];

    always @(posedge clk) begin
        if (!resetn) begin
            c0_inv   <= 1'b0;
            c1_inv   <= 1'b0;
            c0_index <= 8'b0;
            c1_index <= 8'b0;
            c0_tag   <= 20'b0;
            c1_tag   <= 20'b0;
        end else begin
            // default deassert; pulse one cycle per remote store
            c0_inv <= c1_we;
            c1_inv <= c0_we;
            if (c1_we) begin
                c0_index <= c1_index_w;
                c0_tag   <= c1_tag_w;
            end
            if (c0_we) begin
                c1_index <= c0_index_w;
                c1_tag   <= c0_tag_w;
            end
        end
    end

endmodule
