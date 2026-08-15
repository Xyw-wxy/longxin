module APB_FPU_Top(
    // APB �ӿ��ź�
    input         sys_clk,       // ��Ӧ PCLK
    input         sys_resetn,    // ��Ӧ PRST_ (����Ч)
    input         apb_psel,      // ��Ӧ PSEL
    input         apb_enab,      // ��Ӧ PENABLE
    input         apb_rw,        // ��д���� (0=д, 1=��)
    input  [7:0]  apb_addr,      // ��ַ����
    input  [31:0] apb_datai,     // д����
    output [31:0] apb_datao,     // ������
    output        apb_ack,       // ������Ӧ (READY)
    
    // FPU �ж��ź�
    output        fpu_irq        
);

//---------------- �ڲ������ź� (UART ���) ------------------
wire rst = !sys_resetn;                 // �ڲ�����Ч��λ 
wire we  = apb_psel & apb_enab &  apb_rw; // дʹ��: PSEL & PENABLE & !PWRITE 
wire re  = apb_psel & apb_enab &  !apb_rw; // ��ʹ�� 

//---------------- �Ĵ������� ------------------
reg [31:0] fpu_a1, fpu_a2;   // ������ A (64λ��Ϊ����32λ)
reg [31:0] fpu_b1, fpu_b2;   // ������ B
reg [4:0]  fpu_opcode;       // ������ [cite: 363]
reg        fpu_a_stb;        // A ѡͨ�ź�
reg        fpu_b_stb;        // B ѡͨ�ź�
reg        fpu_z_ack;        // �����Ӧ�ź�

// FPU �����������
wire [63:0] fpu_z;
wire        fpu_a_ack, fpu_b_ack, fpu_z_stb;

//---------------- �Ĵ�����ַӳ�� ------------------
localparam ADDR_A1   = 8'h00;  // A HI [63:32]
localparam ADDR_A2   = 8'h04;  // A LO [31:0]
localparam ADDR_B1   = 8'h08;  // B HI [63:32]
localparam ADDR_B2   = 8'h0C;  // B LO [31:0]
localparam ADDR_OP   = 8'h10;  // OPCODE
localparam ADDR_CTRL = 8'h14;  // ���ƼĴ��� (Pulse signals)
localparam ADDR_STAT = 8'h18;  // ״̬�Ĵ��� (Ack/Stb status)
localparam ADDR_Z1   = 8'h1C;  // Z HI [63:32]
localparam ADDR_Z2   = 8'h20;  // Z LO [31:0]

//---------------- д�߼� (UART ���) ------------------
always @(posedge sys_clk) begin
    if (rst) begin
        fpu_a1     <= 32'b0;
        fpu_a2     <= 32'b0;
        fpu_b1     <= 32'b0;
        fpu_b2     <= 32'b0;
        fpu_opcode <= 5'b0;
        fpu_a_stb  <= 1'b0;
        fpu_b_stb  <= 1'b0;
        fpu_z_ack  <= 1'b0;
    end else if (we) begin
        // ģ�� uart_regs.v �� if(we && addr == ...) д�� [cite: 54, 86]
        if (apb_addr == ADDR_A1)   fpu_a1 <= apb_datai;
        if (apb_addr == ADDR_A2)   fpu_a2 <= apb_datai;
        if (apb_addr == ADDR_B1)   fpu_b1 <= apb_datai;
        if (apb_addr == ADDR_B2)   fpu_b2 <= apb_datai;
        if (apb_addr == ADDR_OP)   fpu_opcode <= apb_datai[4:0];
        if (apb_addr == ADDR_CTRL) begin
            fpu_a_stb <= apb_datai[0];
            fpu_b_stb <= apb_datai[1];
            fpu_z_ack <= apb_datai[2];
        end
    end else begin
        // �Զ������������ (��ѡ)
        if (fpu_a_ack) fpu_a_stb <= 1'b0;
        if (fpu_b_ack) fpu_b_stb <= 1'b0;
    end
end

//---------------- ���߼� (UART ���) ------------------
reg [31:0] prdata;
always @(*) begin
    // ģ�� uart_regs.v �� case(addr) д�� [cite: 74]
    case (apb_addr)
        ADDR_A1:   prdata = fpu_a1;
        ADDR_A2:   prdata = fpu_a2;
        ADDR_B1:   prdata = fpu_b1;
        ADDR_B2:   prdata = fpu_b2;
        ADDR_OP:   prdata = {27'b0, fpu_opcode};
        ADDR_CTRL: prdata = {29'b0, fpu_z_ack, fpu_b_stb, fpu_a_stb};
        ADDR_STAT: prdata = {29'b0, fpu_z_stb, fpu_b_ack, fpu_a_ack};
        ADDR_Z1:   prdata = fpu_z[63:32];
        ADDR_Z2:   prdata = fpu_z[31:0];
        default:   prdata = 32'b0;
    endcase
end

assign apb_datao = prdata;
assign apb_ack   = apb_psel & apb_enab; // ����Ӧ 
assign fpu_irq   = fpu_z_stb;            // FPU ������ɴ����ж�

//---------------- �����߼�ʵ���� ------------------
fpu_top u_fpu_core (
    .clk(sys_clk),
    .resetn(sys_resetn),
    .a({fpu_a1, fpu_a2}),
    .b({fpu_b1, fpu_b2}),
    .opcode(fpu_opcode),
    .z(fpu_z),
    .a_stb(fpu_a_stb),
    .b_stb(fpu_b_stb),
    .a_ack(fpu_a_ack),
    .b_ack(fpu_b_ack),
    .z_stb(fpu_z_stb),
    .z_ack(fpu_z_ack)
);

endmodule

//module APB_FPU_Top(
//    // APB接口
//    input         sys_clk,       // 系统时钟
//    input         sys_resetn,    // 系统复位 (低有�?)
//    input         apb_psel,      // 设备选择
//    input         apb_enab,      // 传输使能
//    input         apb_rw,        // 读写控制 (0=�?, 1=�?)
//    input  [7:0]  apb_addr,      // 地址总线
//    input  [31:0] apb_datai,     // 写数�?
//    output [31:0] apb_datao,     // 读数�?
//    output        apb_ack,       // 传输响应
    
//    // 可�?�的FPU中断信号
//    output        fpu_irq        // FPU操作完成中断
//);

////---------------- APB_FPU接口信号 ------------------
//wire [31:0] fpu_a1;
//wire [31:0] fpu_a2;
//wire        fpu_a_stb;
//wire        fpu_a_ack;

//wire [31:0] fpu_b1;
//wire [31:0] fpu_b2;
//wire        fpu_b_stb;
//wire        fpu_b_ack;

//wire [4:0]  fpu_opcode;

//wire [31:0] fpu_z1;
//wire [31:0] fpu_z2;
//wire        fpu_z_ack;
//wire        fpu_z_stb;

////---------------- FPU核心接口信号 ------------------
//wire [63:0] fpu_a = {fpu_a1, fpu_a2};  // 64位操作数a
//wire [63:0] fpu_b = {fpu_b1, fpu_b2};  // 64位操作数b
//wire [63:0] fpu_z;                     // 64位结果z

////---------------- 模块实例�? ------------------

//// APB_FPU接口模块
//APB_FPU u_apb_fpu (
//    .sys_clk(sys_clk),
//    .sys_resetn(sys_resetn),
    
//    // APB接口
//    .apb_psel(apb_psel),
//    .apb_enab(apb_enab),
//    .apb_rw(apb_rw),
//    .apb_addr(apb_addr),
//    .apb_datai(apb_datai),
//    .apb_datao(apb_datao),
//    .apb_ack(apb_ack),
    
//    // FPU接口
//    .fpu_a1(fpu_a1),
//    .fpu_a2(fpu_a2),
//    .fpu_a_stb(fpu_a_stb),
//    .fpu_a_ack(fpu_a_ack),
    
//    .fpu_b1(fpu_b1),
//    .fpu_b2(fpu_b2),
//    .fpu_b_stb(fpu_b_stb),
//    .fpu_b_ack(fpu_b_ack),
    
//    .fpu_opcode(fpu_opcode),
    
//    .fpu_z1(fpu_z1),
//    .fpu_z2(fpu_z2),
//    .fpu_z_ack(fpu_z_ack),
//    .fpu_z_stb(fpu_z_stb)
//);

//// FPU计算核心
//fpu_top u_fpu_top (
//    .clk(sys_clk),
//    .resetn(sys_resetn),
    
//    // 操作�?
//    .a(fpu_a),      // 64位输入a
//    .b(fpu_b),      // 64位输入b
//    .opcode(fpu_opcode), // 5位操作码
    
//    // 结果
//    .z(fpu_z),      // 64位输出z
    
//    // 握手信号
//    .a_stb(fpu_a_stb),
//    .b_stb(fpu_b_stb),
//    .a_ack(fpu_a_ack),
//    .b_ack(fpu_b_ack),
//    .z_stb(fpu_z_stb),
//    .z_ack(fpu_z_ack)
//);

//// �?64位结果拆分为两个32位部�?
//assign fpu_z1 = fpu_z[31:0];   // z的低32�?
//assign fpu_z2 = fpu_z[63:32];  // z的高32�?

//// 中断生成逻辑（可选）
//reg z_stb_delayed;
//always @(posedge sys_clk or negedge sys_resetn) begin
//    if (!sys_resetn) begin
//        z_stb_delayed <= 1'b0;
//    end else begin
//        z_stb_delayed <= fpu_z_stb;
//    end
//end

//// 在z_stb上升沿产生中断脉�?
//assign fpu_irq = fpu_z_stb & ~z_stb_delayed;

//endmodule