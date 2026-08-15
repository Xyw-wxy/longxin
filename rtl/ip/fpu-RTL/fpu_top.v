`timescale 1ns / 1ps

module fpu_top(
    input        clk,
    input        resetn,
    input  [63:0] a,
    input  [63:0] b,
    input  [4:0]  opcode,
    output [63:0] z,
    input         a_stb,
    input         b_stb,
    output        a_ack,
    output        b_ack,
    output        z_stb,
    input         z_ack
);

    // 参数定义
    parameter add32  = 5'b00001,
              mul32  = 5'b00010,
              div32  = 5'b00100,
              i32f32 = 5'b00011,
              f32i32 = 5'b00110,
              f32d64 = 5'b01001,
              d64f32 = 5'b10100,
              d64l64 = 5'b10001,
              l64d64 = 5'b11110,
              add64  = 5'b11001,
              mul64  = 5'b11010,
              div64  = 5'b11100;

    // 子模块输出信号
    wire [63:0] z_add32, z_mul32, z_div32, z_add64, z_mul64, z_div64;
    wire [63:0] z_d64f32, z_d64l64, z_i32f32, z_f32i32, z_f32d64, z_l64d64;
    
    // 子模块握手信号
    wire a_ack_add32, b_ack_add32, z_stb_add32;
    wire a_ack_mul32, b_ack_mul32, z_stb_mul32;
    wire a_ack_div32, b_ack_div32, z_stb_div32;
    wire a_ack_add64, b_ack_add64, z_stb_add64;
    wire a_ack_mul64, b_ack_mul64, z_stb_mul64;
    wire a_ack_div64, b_ack_div64, z_stb_div64;
    wire a_ack_d64f32, z_stb_d64f32;
    wire a_ack_d64l64, z_stb_d64l64;
    wire a_ack_i32f32, z_stb_i32f32;
    wire a_ack_f32i32, z_stb_f32i32;
    wire a_ack_f32d64, z_stb_f32d64;
    wire a_ack_l64d64, z_stb_l64d64;
    
    // 操作码有效性检测
    wire op_valid = (opcode == add32) || (opcode == mul32) || (opcode == div32) ||
                    (opcode == add64) || (opcode == mul64) || (opcode == div64) ||
                    (opcode == d64f32) || (opcode == d64l64) || (opcode == i32f32) ||
                    (opcode == f32i32) || (opcode == f32d64) || (opcode == l64d64);
    
    // 子模块输入数据（按操作码选择）
    wire [63:0] a_add32  = {32'b0, a[31:0]};  // 32位操作：取低32位
    wire [63:0] b_add32  = {32'b0, b[31:0]};
    wire [63:0] a_mul32  = {32'b0, a[31:0]};
    wire [63:0] b_mul32  = {32'b0, b[31:0]};
    wire [63:0] a_div32  = {32'b0, a[31:0]};
    wire [63:0] b_div32  = {32'b0, b[31:0]};
    wire [63:0] a_add64  = a;                 // 64位操作：直连
    wire [63:0] b_add64  = b;
    wire [63:0] a_mul64  = a;
    wire [63:0] b_mul64  = b;
    wire [63:0] a_div64  = a;
    wire [63:0] b_div64  = b;
    wire [63:0] a_d64f32 = a;                 // 转换操作：仅用a
    wire [63:0] a_d64l64 = a;
    wire [63:0] a_i32f32 = {32'b0, a[31:0]};  // 32位输入
    wire [63:0] a_f32i32 = {32'b0, a[31:0]};
    wire [63:0] a_f32d64 = a;                 // 保持全宽，实际使用低32位
    wire [63:0] a_l64d64 = a;

    // 子模块握手信号使能（仅激活当前opcode对应的模块）
    assign a_stb_add32  = (opcode == add32)  ? a_stb : 1'b0;
    assign b_stb_add32  = (opcode == add32)  ? b_stb : 1'b0;
    assign z_ack_add32  = (opcode == add32)  ? z_ack : 1'b0;
    
    assign a_stb_mul32  = (opcode == mul32)  ? a_stb : 1'b0;
    assign b_stb_mul32  = (opcode == mul32)  ? b_stb : 1'b0;
    assign z_ack_mul32  = (opcode == mul32)  ? z_ack : 1'b0;
    
    assign a_stb_div32  = (opcode == div32)  ? a_stb : 1'b0;
    assign b_stb_div32  = (opcode == div32)  ? b_stb : 1'b0;
    assign z_ack_div32  = (opcode == div32)  ? z_ack : 1'b0;
    
    assign a_stb_add64  = (opcode == add64)  ? a_stb : 1'b0;
    assign b_stb_add64  = (opcode == add64)  ? b_stb : 1'b0;
    assign z_ack_add64  = (opcode == add64)  ? z_ack : 1'b0;
    
    assign a_stb_mul64  = (opcode == mul64)  ? a_stb : 1'b0;
    assign b_stb_mul64  = (opcode == mul64)  ? b_stb : 1'b0;
    assign z_ack_mul64  = (opcode == mul64)  ? z_ack : 1'b0;
    
    assign a_stb_div64  = (opcode == div64)  ? a_stb : 1'b0;
    assign b_stb_div64  = (opcode == div64)  ? b_stb : 1'b0;
    assign z_ack_div64  = (opcode == div64)  ? z_ack : 1'b0;
    
    assign a_stb_d64f32 = (opcode == d64f32) ? a_stb : 1'b0;
    assign z_ack_d64f32 = (opcode == d64f32) ? z_ack : 1'b0;
    
    assign a_stb_d64l64 = (opcode == d64l64) ? a_stb : 1'b0;
    assign z_ack_d64l64 = (opcode == d64l64) ? z_ack : 1'b0;
    
    assign a_stb_i32f32 = (opcode == i32f32) ? a_stb : 1'b0;
    assign z_ack_i32f32 = (opcode == i32f32) ? z_ack : 1'b0;
    
    assign a_stb_f32i32 = (opcode == f32i32) ? a_stb : 1'b0;
    assign z_ack_f32i32 = (opcode == f32i32) ? z_ack : 1'b0;
    
    assign a_stb_f32d64 = (opcode == f32d64) ? a_stb : 1'b0;
    assign z_ack_f32d64 = (opcode == f32d64) ? z_ack : 1'b0;
    
    assign a_stb_l64d64 = (opcode == l64d64) ? a_stb : 1'b0;
    assign z_ack_l64d64 = (opcode == l64d64) ? z_ack : 1'b0;
    
    // 算术运算模块实例化（复位信号极性修正）
    adder add32_mod (
        .clk(clk),
        .rst(!resetn),  // 高有效复位
        .input_a(a_add32),
        .input_b(b_add32),
        .input_a_stb(a_stb_add32),
        .input_b_stb(b_stb_add32),
        .input_a_ack(a_ack_add32),
        .input_b_ack(b_ack_add32),
        .output_z(z_add32),
        .output_z_stb(z_stb_add32),
        .output_z_ack(z_ack_add32)
    );
    
    multiplier mul32_mod (
        .clk(clk),
        .rst(!resetn),
        .input_a(a_mul32),
        .input_b(b_mul32),
        .input_a_stb(a_stb_mul32),
        .input_b_stb(b_stb_mul32),
        .input_a_ack(a_ack_mul32),
        .input_b_ack(b_ack_mul32),
        .output_z(z_mul32),
        .output_z_stb(z_stb_mul32),
        .output_z_ack(z_ack_mul32)
    );
    
    divider div32_mod (
        .clk(clk),
        .rst(!resetn),
        .input_a(a_div32),
        .input_b(b_div32),
        .input_a_stb(a_stb_div32),
        .input_b_stb(b_stb_div32),
        .input_a_ack(a_ack_div32),
        .input_b_ack(b_ack_div32),
        .output_z(z_div32),
        .output_z_stb(z_stb_div32),
        .output_z_ack(z_ack_div32)
    );
    
    double_adder add64_mod (
        .clk(clk),
        .rst(!resetn),
        .input_a(a_add64),
        .input_b(b_add64),
        .input_a_stb(a_stb_add64),
        .input_b_stb(b_stb_add64),
        .input_a_ack(a_ack_add64),
        .input_b_ack(b_ack_add64),
        .output_z(z_add64),
        .output_z_stb(z_stb_add64),
        .output_z_ack(z_ack_add64)
    );
    
    double_multiplier mul64_mod (
        .clk(clk),
        .rst(!resetn),
        .input_a(a_mul64),
        .input_b(b_mul64),
        .input_a_stb(a_stb_mul64),
        .input_b_stb(b_stb_mul64),
        .input_a_ack(a_ack_mul64),
        .input_b_ack(b_ack_mul64),
        .output_z(z_mul64),
        .output_z_stb(z_stb_mul64),
        .output_z_ack(z_ack_mul64)
    );
    
    double_divider div64_mod (
        .clk(clk),
        .rst(!resetn),
        .input_a(a_div64),
        .input_b(b_div64),
        .input_a_stb(a_stb_div64),
        .input_b_stb(b_stb_div64),
        .input_a_ack(a_ack_div64),
        .input_b_ack(b_ack_div64),
        .output_z(z_div64),
        .output_z_stb(z_stb_div64),
        .output_z_ack(z_ack_div64)
    );
    
    // 转换模块实例化（无input_b）
    double_to_float d64f32_mod (
        .clk(clk),
        .rst(!resetn),
        .input_a(a_d64f32),
        .input_a_stb(a_stb_d64f32),
        .input_a_ack(a_ack_d64f32),
        .output_z(z_d64f32),
        .output_z_stb(z_stb_d64f32),
        .output_z_ack(z_ack_d64f32)
    );
    
    double_to_long d64l64_mod (
        .clk(clk),
        .rst(!resetn),
        .input_a(a_d64l64),
        .input_a_stb(a_stb_d64l64),
        .input_a_ack(a_ack_d64l64),
        .output_z(z_d64l64),
        .output_z_stb(z_stb_d64l64),
        .output_z_ack(z_ack_d64l64)
    );
    
    long_to_double l64d64_mod (
        .clk(clk),
        .rst(!resetn),
        .input_a(a_l64d64),
        .input_a_stb(a_stb_l64d64),
        .input_a_ack(a_ack_l64d64),
        .output_z(z_l64d64),
        .output_z_stb(z_stb_l64d64),
        .output_z_ack(z_ack_l64d64)
    );
    
    float_to_double f32d64_mod (
        .clk(clk),
        .rst(!resetn),
        .input_a(a_f32d64),
        .input_a_stb(a_stb_f32d64),
        .input_a_ack(a_ack_f32d64),
        .output_z(z_f32d64),
        .output_z_stb(z_stb_f32d64),
        .output_z_ack(z_ack_f32d64)
    );
    
    float_to_int f32i32_mod (
        .clk(clk),
        .rst(!resetn),
        .input_a(a_f32i32),
        .input_a_stb(a_stb_f32i32),
        .input_a_ack(a_ack_f32i32),
        .output_z(z_f32i32),
        .output_z_stb(z_stb_f32i32),
        .output_z_ack(z_ack_f32i32)
    );
    
    int_to_float i32f32_mod (
        .clk(clk),
        .rst(!resetn),
        .input_a(a_i32f32),
        .input_a_stb(a_stb_i32f32),
        .input_a_ack(a_ack_i32f32),
        .output_z(z_i32f32),
        .output_z_stb(z_stb_i32f32),
        .output_z_ack(z_ack_i32f32)
    );
    
    // 输出寄存器（减少组合逻辑延迟）
    reg [63:0] z_reg;
    always @(posedge clk or negedge resetn) begin
        if(!resetn) begin
            z_reg <= 64'b0;
        end else begin
            case(opcode)
                add32:  if(z_stb_add32)  z_reg <= z_add32;
                mul32:  if(z_stb_mul32)  z_reg <= z_mul32;
                div32:  if(z_stb_div32)  z_reg <= z_div32;
                add64:  if(z_stb_add64)  z_reg <= z_add64;
                mul64:  if(z_stb_mul64)  z_reg <= z_mul64;
                div64:  if(z_stb_div64)  z_reg <= z_div64;
                d64f32: if(z_stb_d64f32) z_reg <= {32'b0, z_d64f32};
                d64l64: if(z_stb_d64l64) z_reg <= z_d64l64;
                i32f32: if(z_stb_i32f32) z_reg <= {32'b0, z_i32f32};
                f32i32: if(z_stb_f32i32) z_reg <= {32'b0, z_f32i32};
                f32d64: if(z_stb_f32d64) z_reg <= z_f32d64;
                l64d64: if(z_stb_l64d64) z_reg <= z_l64d64;
                default: if(z_stb) z_reg <= 64'hDEADBEEF_DEADBEEF;
            endcase
        end
    end
    assign z = z_reg;
    
    // 握手信号多路选择器（添加无效操作码处理）
    assign a_ack = op_valid ? (
        (opcode == add32)  ? a_ack_add32  :
        (opcode == mul32)  ? a_ack_mul32  :
        (opcode == div32)  ? a_ack_div32  :
        (opcode == add64)  ? a_ack_add64  :
        (opcode == mul64)  ? a_ack_mul64  :
        (opcode == div64)  ? a_ack_div64  :
        (opcode == d64f32) ? a_ack_d64f32 :
        (opcode == d64l64) ? a_ack_d64l64 :
        (opcode == i32f32) ? a_ack_i32f32 :
        (opcode == f32i32) ? a_ack_f32i32 :
        (opcode == f32d64) ? a_ack_f32d64 :
        (opcode == l64d64) ? a_ack_l64d64 : 1'b0
    ) : 1'b0;
    
    assign b_ack = op_valid ? (
        (opcode == add32)  ? b_ack_add32  :
        (opcode == mul32)  ? b_ack_mul32  :
        (opcode == div32)  ? b_ack_div32  :
        (opcode == add64)  ? b_ack_add64  :
        (opcode == mul64)  ? b_ack_mul64  :
        (opcode == div64)  ? b_ack_div64  : 1'b0
    ) : 1'b0;
    
    assign z_stb = op_valid ? (
        (opcode == add32)  ? z_stb_add32  :
        (opcode == mul32)  ? z_stb_mul32  :
        (opcode == div32)  ? z_stb_div32  :
        (opcode == add64)  ? z_stb_add64  :
        (opcode == mul64)  ? z_stb_mul64  :
        (opcode == div64)  ? z_stb_div64  :
        (opcode == d64f32) ? z_stb_d64f32 :
        (opcode == d64l64) ? z_stb_d64l64 :
        (opcode == i32f32) ? z_stb_i32f32 :
        (opcode == f32i32) ? z_stb_f32i32 :
        (opcode == f32d64) ? z_stb_f32d64 :
        (opcode == l64d64) ? z_stb_l64d64 : 1'b0
    ) : 1'b0;

endmodule

//region
// module fpu_top(
//     input   clk,
//     input   resetn,
//     input   [63:0] a,
//     input   [63:0] b,
//     input   [4:0] opcode,
//     output  [63:0] z,
//     input   a_stb,
//     input   b_stb,
//     output  a_ack,
//     output  b_ack,
//     output  z_stb,
//     input   z_ack
// );

// // 参数定义
// parameter add32 = 5'b00_001, mul32 = 5'b00_010, div32 = 5'b00_100;
// parameter add64 = 5'b11_001, mul64 = 5'b11_010, div64 = 5'b11_100;
// parameter d64f32 = 5'b10_100, d64l64 = 5'b10_001;
// parameter i32f32 = 5'b00_011, f32i32 = 5'b00_110; 
// parameter f32d64 = 5'b01_001;
// parameter l64d64 = 5'b11_110;

// wire [63:0] z_add32,z_mul32,z_div32,z_add64,z_mul64,z_div64,z_d64f32,z_d64l64,z_i32f32,z_f32i32,z_f32d64,z_l6d64;

// // 算术运算模块实例化
// //region
// adder add32_mod (
//     .clk(clk), 
//     .rst(resetn),
//     .input_a(a_add32), 
//     .input_b(b_add32),  // 只使用低32位
//     .input_a_stb(a_stb_add32),
//     .input_b_stb(b_stb_add32),
//     .input_a_ack(a_ack_add32), 
//     .input_b_ack(b_ack_add32),
//     .output_z(z_add32),
//     .output_z_stb(z_stb_add32),
//     .output_z_ack(z_ack_add32)
// );

// multiplier mul32_mod(
//     .clk(clk), 
//     .rst(resetn),
//     .input_a(a_mul32), 
//     .input_b(b_mul32),  // 只使用低32位
//     .input_a_stb(a_stb_mul32),
//     .input_b_stb(b_stb_mul32),
//     .input_a_ack(a_ack_mul32), 
//     .input_b_ack(b_ack_mul32),
//     .output_z(z_mul32),
//     .output_z_stb(z_stb_mul32),
//     .output_z_ack(z_ack_mul32)
// );

// divider div32_mod(
//     .clk(clk), 
//     .rst(resetn),
//     .input_a(a_div32), 
//     .input_b(b_div32),  // 只使用低32位
//     .input_a_stb(a_stb_div32),
//     .input_b_stb(b_stb_div32),
//     .input_a_ack(a_ack_div32), 
//     .input_b_ack(b_ack_div32),
//     .output_z(z_div32),
//     .output_z_stb(z_stb_div32),
//     .output_z_ack(z_ack_div32)
// );

// double_adder add64_mod (
//     .clk(clk), 
//     .rst(resetn),
//     .input_a(a_add64), 
//     .input_b(b_add64),  // 只使用低32位
//     .input_a_stb(a_stb_add64),
//     .input_b_stb(b_stb_add64),
//     .input_a_ack(a_ack_add64), 
//     .input_b_ack(b_ack_add64),
//     .output_z(z_add64),
//     .output_z_stb(z_stb_add64),
//     .output_z_ack(z_ack_add64)
// );

// double_multiplier mul64_mod(
//     .clk(clk), 
//     .rst(resetn),
//     .input_a(a_mul64), 
//     .input_b(b_mul64),  // 只使用低32位
//     .input_a_stb(a_stb_mul64),
//     .input_b_stb(b_stb_mul64),
//     .input_a_ack(a_ack_mul64), 
//     .input_b_ack(b_ack_mul64),
//     .output_z(z_mul64),
//     .output_z_stb(z_stb_mul64),
//     .output_z_ack(z_ack_mul64)
// );

// double_divider div64_mod(
//     .clk(clk), 
//     .rst(resetn),
//     .input_a(a_div64), 
//     .input_b(b_div64),  // 只使用低32位
//     .input_a_stb(a_stb_div64),
//     .input_b_stb(b_stb_div64),
//     .input_a_ack(a_ack_div64), 
//     .input_b_ack(b_ack_div64),
//     .output_z(z_div64),
//     .output_z_stb(z_stb_div64),
//     .output_z_ack(z_ack_div64)
// );

// double_to_float d64f32_mod(
//     .clk(clk), 
//     .rst(resetn),
//     .input_a(a_d64f32),
//     .input_a_stb(a_stb_d64f32),
//     .input_a_ack(a_ack_d64f32), 
//     .output_z(z_d64f32),
//     .output_z_stb(z_stb_d64f32),
//     .output_z_ack(z_ack_d64f32)
// );

// double_to_long d64l64_mod(
//     .clk(clk), 
//     .rst(resetn),
//     .input_a(a_d64l64),
//     .input_a_stb(a_stb_d64l64),
//     .input_a_ack(a_ack_d64l64), 
//     .output_z(z_d64l64),
//     .output_z_stb(z_stb_d64l64),
//     .output_z_ack(z_ack_d64l64)
// );

// long_to_double l64d64_mod(
//     .clk(clk), 
//     .rst(resetn),
//     .input_a(a_l64d64),
//     .input_a_stb(a_stb_l64d64),
//     .input_a_ack(a_ack_l64d64), 
//     .output_z(z_l64d64),
//     .output_z_stb(z_stb_l64d64),
//     .output_z_ack(z_ack_l64d64)
// );

// float_to_double f32d64_mod(
//     .clk(clk), 
//     .rst(resetn),
//     .input_a(a_f32d64),
//     .input_a_stb(a_stb_f32d64),
//     .input_a_ack(a_ack_f32d64), 
//     .output_z(z_f32d64),
//     .output_z_stb(z_stb_f32d64),
//     .output_z_ack(z_ack_f32d64)
// );

// float_to_int f32i32_mod(
//     .clk(clk), 
//     .rst(resetn),
//     .input_a(a_f32i32),
//     .input_a_stb(a_stb_f32i32),
//     .input_a_ack(a_ack_f32i32), 
//     .output_z(z_f32i32),
//     .output_z_stb(z_stb_f32i32),
//     .output_z_ack(z_ack_f32i32)
// );

// int_to_float i32f32_mod(
//     .clk(clk), 
//     .rst(resetn),
//     .input_a(a_i32f32),
//     .input_a_stb(a_stb_i32f32),
//     .input_a_ack(a_ack_i32f32), 
//     .output_z(z_i32f32),
//     .output_z_stb(z_stb_i32f32),
//     .output_z_ack(z_ack_i32f32)
// );
// //endregion

// assign a_add32 = (opcode == add32) ? a_add32 : 64'b0;
// assign a_mul32 = (opcode == mul32) ? a_mul32 : 64'b0;
// assign a_div32 = (opcode == div32) ? a_div32 : 64'b0;

// assign b_add32 = (opcode == add32) ? b_add32 : 64'b0;
// assign b_mul32 = (opcode == mul32) ? b_mul32 : 64'b0;
// assign b_div32 = (opcode == div32) ? b_div32 : 64'b0;

// assign a_add64 = (opcode == add64) ? a_add64 : 64'b0;
// assign a_mul64 = (opcode == mul64) ? a_mul64 : 64'b0;
// assign a_div64 = (opcode == div64) ? a_div64 : 64'b0;
// assign a =  (opcode == add32) ? a_add32:
//             (opcode == mul32) ? a_mul32:
//             (opcode == div32) ? a_div32:
//             (opcode == add64) ? a_add64:
//             (opcode == mul64) ? a_mul64:
//             (opcode == div64) ? a_div64:
//             (opcode == d64f32)? a_d64f32:
//             (opcode == d64l64)? a_d64l64:
//             (opcode == i32f32)? a_i32f32:
//             (opcode == f32i32)? a_f32i32:
//             (opcode == f32d64)? a_f32d64:
//             (opcode == l64d64)? a_l64d64:
//             64'b0;

// assign b =  (opcode == add32) ? b_add32:
//             (opcode == mul32) ? b_mul32:
//             (opcode == div32) ? b_div32:
//             (opcode == add64) ? b_add64:
//             (opcode == mul64) ? b_mul64:
//             (opcode == div64) ? b_div64:
//             64'b0;            

// assign a_ack = (opcode == add32) ? a_ack_add32:
//             (opcode == mul32) ? a_ack_mul32:
//             (opcode == div32) ? a_ack_div32:
//             (opcode == add64) ? a_ack_add64:
//             (opcode == mul64) ? a_ack_mul64:
//             (opcode == div64) ? a_ack_div64:
//             (opcode == d64f32)? a_ack_d64f32:
//             (opcode == d64l64)? a_ack_d64l64:
//             (opcode == i32f32)? a_ack_i32f32:
//             (opcode == f32i32)? a_ack_f32i32:
//             (opcode == f32d64)? a_ack_f32d64:
//             (opcode == l64d64)? a_ack_l64d64:
//             1'b0;

// assign b_ack = (opcode == add32) ? b_ack_add32:
//             (opcode == mul32) ? b_ack_mul32:
//             (opcode == div32) ? b_ack_div32:
//             (opcode == add64) ? b_ack_add64:
//             (opcode == mul64) ? b_ack_mul64:
//             (opcode == div64) ? b_ack_div64:
//             1'b0;

// assign z =  (opcode == add32) ? z_add32:
//             (opcode == mul32) ? z_mul32:
//             (opcode == div32) ? z_div32:
//             (opcode == add64) ? z_add64:
//             (opcode == mul64) ? z_mul64:
//             (opcode == div64) ? z_div64:
//             (opcode == d64f32)? z_d64f32:
//             (opcode == d64l64)? z_d64l64:
//             (opcode == i32f32)? z_i32f32:
//             (opcode == f32i32)? z_f32i32:
//             (opcode == f32d64)? z_f32d64:
//             (opcode == l64d64)? z_l64d64:
//             64'b0;

// assign z_stb =  (opcode == add32) ? z_stb_add32:
//             (opcode == mul32) ? z_stb_mul32:
//             (opcode == div32) ? z_stb_div32:
//             (opcode == add64) ? z_stb_add64:
//             (opcode == mul64) ? z_stb_mul64:
//             (opcode == div64) ? z_stb_div64:
//             (opcode == d64f32)? z_stb_d64f32:
//             (opcode == d64l64)? z_stb_d64l64:
//             (opcode == i32f32)? z_stb_i32f32:
//             (opcode == f32i32)? z_stb_f32i32:
//             (opcode == f32d64)? z_stb_f32d64:
//             (opcode == l64d64)? z_stb_l64d64:
//             1'b0;

// assign a_stb_add32 = a_stb;
// assign b_stb_add32 = b_stb;
// assign z_ack_add32 = z_ack;

// assign a_stb_mul32 = a_stb;
// assign b_stb_mul32 = b_stb;
// assign z_ack_mul32 = z_ack;

// assign a_stb_div32 = a_stb;
// assign b_stb_div32 = b_stb;
// assign z_ack_div32 = z_ack;

// assign a_stb_add64 = a_stb;
// assign b_stb_add64 = b_stb;
// assign z_ack_add64 = z_ack;

// assign a_stb_mul64 = a_stb;
// assign b_stb_mul64 = b_stb;
// assign z_ack_mul64 = z_ack;

// assign a_stb_div64 = a_stb;
// assign b_stb_div64 = b_stb;
// assign z_ack_div64 = z_ack;

// assign a_stb_d64f32 = a_stb;
// assign z_ack_d64f32 = z_ack;

// assign a_stb_d64l64 = a_stb;
// assign z_ack_d64l64 = z_ack;

// assign a_stb_l64d64 = a_stb;
// assign z_ack_l64d64 = z_ack;

// assign a_stb_f32d64 = a_stb;
// assign z_ack_f32d64 = z_ack;

// assign a_stb_i32f32 = a_stb;
// assign z_ack_i32f32 = z_ack;

// assign a_stb_f32i32 = a_stb;
// assign z_ack_f32i32 = z_ack;

// endmodule
// //endregion