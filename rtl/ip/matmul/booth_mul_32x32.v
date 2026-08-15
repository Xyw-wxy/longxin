// 32x32 -> 64 bit unsigned multiplier
// Booth encoding (radix-4) + Wallace tree (3:2 CSA) + CLA adder
// Now dual-pipelined: stage1 after Booth partials, stage2 after Wallace/CLA.
// Inputs x/y -> result appears two cycles later. Cuts critical path for Fmax.

module matmul_YDecoder(
    input yc, yb, ya,
    output negx, x, neg2x, _2x
);
    assign negx = (yc & yb & ~ya) | (yc & ~yb & ya);
    assign x = (~yc & ~yb & ya) | (~yc & yb & ~ya);
    assign neg2x = (yc & ~yb & ~ya);
    assign _2x = (~yc & yb & ya);
endmodule

module matmul_BoothBase(
    input negx, x, neg2x, _2x,
    input InX,
    input PosLastX, NegLastX,
    output PosNextX, NegNextX,
    output OutX
);
    assign OutX = (negx & ~InX) | (x & InX) | (neg2x & NegLastX) | (_2x & PosLastX);
    assign PosNextX = InX;
    assign NegNextX = ~InX;
endmodule

module matmul_BoothInterBase(
    input [2:0] y,
    input [63:0] InX,
    output [63:0] OutX,
    output Carry
);
    wire negx, x, neg2x, _2x;
    wire [1:0] CarrySig [64:0];

    matmul_YDecoder uu(
        .yc(y[2]), .yb(y[1]), .ya(y[0]),
        .negx(negx), .x(x), .neg2x(neg2x), ._2x(_2x)
    );

    matmul_BoothBase fir(
        .negx(negx), .x(x), .neg2x(neg2x), ._2x(_2x),
        .InX(InX[0]), .PosLastX(1'b0), .NegLastX(1'b1),
        .PosNextX(CarrySig[1][0]), .NegNextX(CarrySig[1][1]),
        .OutX(OutX[0])
    );

    genvar i;
    generate
        for (i = 1; i < 64; i = i + 1) begin : gfor
            matmul_BoothBase ui(
                .negx(negx), .x(x), .neg2x(neg2x), ._2x(_2x),
                .InX(InX[i]),
                .PosLastX(CarrySig[i][0]), .NegLastX(CarrySig[i][1]),
                .PosNextX(CarrySig[i+1][0]), .NegNextX(CarrySig[i+1][1]),
                .OutX(OutX[i])
            );
        end
    endgenerate

    assign Carry = negx || neg2x;
endmodule

module matmul_addr(
    input A, B, C,
    output Carry, S
);
    assign S = ~A & ~B & C | ~A & B & ~C | A & ~B & ~C | A & B & C;
    assign Carry = A & B | A & C | B & C;
endmodule

module matmul_WallaceTreeBase(
    input [16:0] InData,
    input [13:0] CIn,
    output [13:0] COut,
    output C, S
);
    wire [4:0] FirSig;
    matmul_addr first1(.A(InData[4]),  .B(InData[3]),  .C(InData[2]),  .Carry(COut[0]),  .S(FirSig[0]));
    matmul_addr first2(.A(InData[7]),  .B(InData[6]),  .C(InData[5]),  .Carry(COut[1]),  .S(FirSig[1]));
    matmul_addr first3(.A(InData[10]), .B(InData[9]),  .C(InData[8]),  .Carry(COut[2]),  .S(FirSig[2]));
    matmul_addr first4(.A(InData[13]), .B(InData[12]), .C(InData[11]), .Carry(COut[3]),  .S(FirSig[3]));
    matmul_addr first5(.A(InData[16]), .B(InData[15]), .C(InData[14]), .Carry(COut[4]),  .S(FirSig[4]));

    wire [3:0] SecSig;
    matmul_addr second1(.A(CIn[2]),     .B(CIn[1]),     .C(CIn[0]),     .Carry(COut[5]),  .S(SecSig[0]));
    matmul_addr second2(.A(InData[0]),  .B(CIn[4]),     .C(CIn[3]),     .Carry(COut[6]),  .S(SecSig[1]));
    matmul_addr second3(.A(FirSig[1]),  .B(FirSig[0]),  .C(InData[1]),  .Carry(COut[7]),  .S(SecSig[2]));
    matmul_addr second4(.A(FirSig[4]),  .B(FirSig[3]),  .C(FirSig[2]),  .Carry(COut[8]),  .S(SecSig[3]));

    wire [1:0] ThiSig;
    matmul_addr third1(.A(SecSig[0]), .B(CIn[6]),  .C(CIn[5]),  .Carry(COut[9]),  .S(ThiSig[0]));
    matmul_addr third2(.A(SecSig[3]), .B(SecSig[2]),.C(SecSig[1]),.Carry(COut[10]), .S(ThiSig[1]));

    wire [1:0] ForSig;
    matmul_addr fourth1(.A(CIn[9]),  .B(CIn[8]),  .C(CIn[7]),  .Carry(COut[11]), .S(ForSig[0]));
    matmul_addr fourth2(.A(ThiSig[1]),.B(ThiSig[0]),.C(CIn[10]), .Carry(COut[12]), .S(ForSig[1]));

    wire FifSig;
    matmul_addr fifth1(.A(ForSig[1]), .B(ForSig[0]), .C(CIn[11]), .Carry(COut[13]), .S(FifSig));

    matmul_addr sixth1(.A(FifSig), .B(CIn[13]), .C(CIn[12]), .Carry(C), .S(S));
endmodule

module booth_mul_32x32 (
    input         clk,
    input         resetn,
    input  [31:0] x,
    input  [31:0] y,
    output [63:0] result
);
    wire [63:0] CalX = {32'b0, x};
    wire [32:0] CalY = {1'b0, y};

    wire [16:0] Carry;
    wire [63:0] BoothRes [16:0];

    matmul_BoothInterBase fir(
        .y({CalY[1], CalY[0], 1'b0}),
        .InX(CalX),
        .OutX(BoothRes[0]),
        .Carry(Carry[0])
    );

    genvar i;
    generate
        for (i = 2; i < 32; i = i + 2) begin : boothfor
            matmul_BoothInterBase ai(
                .y(CalY[i+1:i-1]),
                .InX(CalX << i),
                .OutX(BoothRes[i>>1]),
                .Carry(Carry[i>>1])
            );
        end
    endgenerate

    matmul_BoothInterBase las(
        .y({CalY[32], CalY[32], CalY[31]}),
        .InX(CalX << 32),
        .OutX(BoothRes[16]),
        .Carry(Carry[16])
    );

    // Pipeline stage: cut the long Booth→Wallace→CLA combinational path here.
    // Booth partial products + carry are registered.
    reg [63:0] BoothRes_r [16:0];
    reg [16:0] Carry_r;

    integer k;
    always @(posedge clk) begin
        if (!resetn) begin
            for (k = 0; k < 17; k = k + 1)
                BoothRes_r[k] <= 64'b0;
            Carry_r <= 17'b0;
        end else begin
            for (k = 0; k < 17; k = k + 1)
                BoothRes_r[k] <= BoothRes[k];
            Carry_r <= Carry;
        end
    end

    wire [13:0] WallaceInter [64:0];
    wire [63:0] COut, SOut;

    matmul_WallaceTreeBase firs(
        .InData({
            BoothRes_r[0][0],  BoothRes_r[1][0],  BoothRes_r[2][0],  BoothRes_r[3][0],
            BoothRes_r[4][0],  BoothRes_r[5][0],  BoothRes_r[6][0],  BoothRes_r[7][0],
            BoothRes_r[8][0],  BoothRes_r[9][0],  BoothRes_r[10][0], BoothRes_r[11][0],
            BoothRes_r[12][0], BoothRes_r[13][0], BoothRes_r[14][0], BoothRes_r[15][0],
            BoothRes_r[16][0]
        }),
        .CIn(Carry_r[13:0]),
        .COut(WallaceInter[1]),
        .C(COut[0]),
        .S(SOut[0])
    );

    genvar n;
    generate
        for (n = 1; n < 64; n = n + 1) begin : wallacefor
            matmul_WallaceTreeBase bi(
                .InData({
                    BoothRes_r[0][n],  BoothRes_r[1][n],  BoothRes_r[2][n],  BoothRes_r[3][n],
                    BoothRes_r[4][n],  BoothRes_r[5][n],  BoothRes_r[6][n],  BoothRes_r[7][n],
                    BoothRes_r[8][n],  BoothRes_r[9][n],  BoothRes_r[10][n], BoothRes_r[11][n],
                    BoothRes_r[12][n], BoothRes_r[13][n], BoothRes_r[14][n], BoothRes_r[15][n],
                    BoothRes_r[16][n]
                }),
                .CIn(WallaceInter[n]),
                .COut(WallaceInter[n+1]),
                .C(COut[n]),
                .S(SOut[n])
            );
        end
    endgenerate

    // Pipeline stage 2: register Wallace outputs before the final CLA add.
    // Latency: inputs -> (1) BoothRes_r -> (2) SOut_r -> (3) result_r.
    reg [63:0] SOut_r, COut_r;
    reg        Carry14_r, Carry15_r;
    always @(posedge clk) begin
        if (!resetn) begin
            SOut_r    <= 64'b0;
            COut_r    <= 64'b0;
            Carry14_r <= 1'b0;
            Carry15_r <= 1'b0;
        end else begin
            SOut_r    <= SOut;
            COut_r    <= COut;
            Carry14_r <= Carry_r[14];
            Carry15_r <= Carry_r[15];
        end
    end

    wire [63:0] result_c = SOut_r + {COut_r[62:0], Carry14_r} + Carry15_r;
    reg  [63:0] result_r;
    always @(posedge clk) begin
        if (!resetn)
            result_r <= 64'b0;
        else
            result_r <= result_c;
    end
    assign result = result_r;
endmodule
