/*------------------------------------------------------------------------------
--------------------------------------------------------------------------------
Copyright (c) 2016, Loongson Technology Corporation Limited.

All rights reserved.

Redistribution and use in source and binary forms, with or without modification,
are permitted provided that the following conditions are met:

1. Redistributions of source code must retain the above copyright notice, this 
list of conditions and the following disclaimer.

2. Redistributions in binary form must reproduce the above copyright notice, 
this list of conditions and the following disclaimer in the documentation and/or
other materials provided with the distribution.

3. Neither the name of Loongson Technology Corporation Limited nor the names of 
its contributors may be used to endorse or promote products derived from this 
software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND 
ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED 
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE 
DISCLAIMED. IN NO EVENT SHALL LOONGSON TECHNOLOGY CORPORATION LIMITED BE LIABLE
TO ANY PARTY FOR DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR 
CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE 
GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) 
HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT 
LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF
THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
--------------------------------------------------------------------------------
------------------------------------------------------------------------------*/

//1f00_0000 apb
//1f10_0000 dvi
//1f20_0000 confreg
//1f30_0000 dma

`include "config.h"

module soc_top #(parameter SIMULATION=1'b0)
(
    input           clk,
    input           reset,

    //图像输出信号
    output [2:0]    video_red,          //红色像素，3位
    output [2:0]    video_green,        //绿色像素，3位
    output [1:0]    video_blue,         //蓝色像素，2位
    output          video_hsync,        //行同步（水平同步）信号
    output          video_vsync,        //场同步（垂直同步）信号
    output          video_clk,          //像素时钟输出
    output          video_de,           //行数据有效信号，用于区分消隐区

    input  [3:0]    touch_btn,          //BTN1~BTN4，按钮开关，按下时为1
    input  [31:0]   dip_sw,             //32位拨码开关，拨到“ON”时为1
    output [15:0]   leds,               //16位LED，输出时1点亮
    output [7:0]    dpy0,               //数码管低位信号，包括小数点，输出1点亮
    output [7:0]    dpy1,               //数码管高位信号，包括小数点，输出1点亮

    //BaseRAM信号
    inout  [31:0]   base_ram_data,      //BaseRAM数据，低8位与CPLD串口控制器共享
    output [19:0]   base_ram_addr,      //BaseRAM地址
    output [ 3:0]   base_ram_be_n,      //BaseRAM字节使能，低有效。如果不使用字节使能，请保持为0
    output          base_ram_ce_n,      //BaseRAM片选，低有效
    output          base_ram_oe_n,      //BaseRAM读使能，低有效
    output          base_ram_we_n,      //BaseRAM写使能，低有效
    //ExtRAM信号
    inout  [31:0]   ext_ram_data,       //ExtRAM数据
    output [19:0]   ext_ram_addr,       //ExtRAM地址
    output [ 3:0]   ext_ram_be_n,       //ExtRAM字节使能，低有效。如果不使用字节使能，请保持为0
    output          ext_ram_ce_n,       //ExtRAM片选，低有效
    output          ext_ram_oe_n,       //ExtRAM读使能，低有效
    output          ext_ram_we_n,       //ExtRAM写使能，低有效

    //------uart-------
    inout           UART_RX,            //串口RX接收
    inout           UART_TX             //串口TX发送
`ifdef AV_DEMO
    ,
    output wire     mic_clk,
    output wire     mic_ws,
    input  wire     mic_so,
    /* UAC (USB Audio Class) — second FS PHY */
    output wire     usb_dp_pull,
    inout           usb_dp,
    inout           usb_dn,
    /* UVC (USB Video Class) + OV5640 */
    output wire     cam_usb_dp_pull,
    inout           cam_usb_dp,
    inout           cam_usb_dn,
    output wire     cam_uart_tx,
    input  wire     cam_pclk,
    input  wire     cam_vsync,
    input  wire     cam_href,
    input  wire [7:0] cam_data,
    output wire     cam_rst_n,
    output wire     cam_pwdn,
    output wire     cam_scl,
    inout           cam_sda,
    output wire     cam_led,
    input  wire     cam_button
`endif
);

wire cpu_clk;
wire cpu_resetn;
wire sys_clk;
wire sys_resetn;
wire pll_locked;

generate if(SIMULATION) begin: sim_clk
    //simulation clk.
    reg clk_sim;
    initial begin
        clk_sim = 1'b0;
    end
    always #15 clk_sim = ~clk_sim;

    assign cpu_clk = clk_sim;
    assign sys_clk = clk;
    rst_sync u_rst_sys(
        .clk(sys_clk),
        .rst_n_in(~reset),
        .rst_n_out(sys_resetn)
    );
    rst_sync u_rst_cpu(
        .clk(cpu_clk),
        .rst_n_in(sys_resetn),
        .rst_n_out(cpu_resetn)
    );
end
else 
begin: pll_clk
    clk_pll  u_clk_pll(
        .cpu_clk    (cpu_clk),
        .sys_clk    (sys_clk),
        .resetn     (~reset),
        .locked     (pll_locked),
        .clk_in1    (clk)
    );
    rst_sync u_rst_sys(
        .clk(sys_clk),
        .rst_n_in(pll_locked),
        .rst_n_out(sys_resetn)
    );
    rst_sync u_rst_cpu(
        .clk(cpu_clk),
        .rst_n_in(sys_resetn),
        .rst_n_out(cpu_resetn)
    );
end
endgenerate

// Soft-reset: CPU1/2/3 held until confreg CPU_CTRL[0/1/2]; CPU0 always runs
wire        confreg_cpu1_resetn;
wire        confreg_cpu2_resetn;
wire        confreg_cpu3_resetn;
wire        cpu1_resetn;
wire        cpu2_resetn;
wire        cpu3_resetn;
rst_sync u_rst_cpu1(
    .clk(cpu_clk),
    .rst_n_in(cpu_resetn & confreg_cpu1_resetn),
    .rst_n_out(cpu1_resetn)
);
rst_sync u_rst_cpu2(
    .clk(cpu_clk),
    .rst_n_in(cpu_resetn & confreg_cpu2_resetn),
    .rst_n_out(cpu2_resetn)
);
rst_sync u_rst_cpu3(
    .clk(cpu_clk),
    .rst_n_in(cpu_resetn & confreg_cpu3_resetn),
    .rst_n_out(cpu3_resetn)
);

//debug signals
wire [31:0] debug_wb_pc;
wire [31:0] debug_wb_inst;
wire [3 :0] debug_wb_rf_wen;
wire [4 :0] debug_wb_rf_wnum;
wire [31:0] debug_wb_rf_wdata;
wire [31:0] debug1_wb_pc;
wire [31:0] debug1_wb_inst;
wire [3 :0] debug1_wb_rf_wen;
wire [4 :0] debug1_wb_rf_wnum;
wire [31:0] debug1_wb_rf_wdata;

//cpu axi
wire [3 :0] cpu_arid   ;
wire [31:0] cpu_araddr ;
wire [7 :0] cpu_arlen  ;
wire [2 :0] cpu_arsize ;
wire [1 :0] cpu_arburst;
wire [1 :0] cpu_arlock ;
wire [3 :0] cpu_arcache;
wire [2 :0] cpu_arprot ;
wire        cpu_arvalid;
wire        cpu_arready;
wire [3 :0] cpu_rid    ;
wire [31:0] cpu_rdata  ;
wire [1 :0] cpu_rresp  ;
wire        cpu_rlast  ;
wire        cpu_rvalid ;
wire        cpu_rready ;
wire [3 :0] cpu_awid   ;
wire [31:0] cpu_awaddr ;
wire [7 :0] cpu_awlen  ;
wire [2 :0] cpu_awsize ;
wire [1 :0] cpu_awburst;
wire [1 :0] cpu_awlock ;
wire [3 :0] cpu_awcache;
wire [2 :0] cpu_awprot ;
wire        cpu_awvalid;
wire        cpu_awready;
wire [3 :0] cpu_wid    ;
wire [31:0] cpu_wdata  ;
wire [3 :0] cpu_wstrb  ;
wire        cpu_wlast  ;
wire        cpu_wvalid ;
wire        cpu_wready ;
wire [3 :0] cpu_bid    ;
wire [1 :0] cpu_bresp  ;
wire        cpu_bvalid ;
wire        cpu_bready ;
wire        cpu_sync_awid_4 ;
wire        cpu_bid_4  ;
wire        cpu_sync_arid_4 ;
wire        cpu_rid_4  ;

//cpu axi sync
wire [3 :0] cpu_sync_arid   ;
wire [31:0] cpu_sync_araddr ;
wire [7 :0] cpu_sync_arlen  ;
wire [2 :0] cpu_sync_arsize ;
wire [1 :0] cpu_sync_arburst;
wire        cpu_sync_arlock ;
wire [3 :0] cpu_sync_arcache;
wire [2 :0] cpu_sync_arprot ;
wire        cpu_sync_arvalid;
wire        cpu_sync_arready;
wire [3 :0] cpu_sync_rid    ;
wire [31:0] cpu_sync_rdata  ;
wire [1 :0] cpu_sync_rresp  ;
wire        cpu_sync_rlast  ;
wire        cpu_sync_rvalid ;
wire        cpu_sync_rready ;
wire [3 :0] cpu_sync_awid   ;
wire [31:0] cpu_sync_awaddr ;
wire [7 :0] cpu_sync_awlen  ;
wire [2 :0] cpu_sync_awsize ;
wire [1 :0] cpu_sync_awburst;
wire        cpu_sync_awlock ;
wire [3 :0] cpu_sync_awcache;
wire [2 :0] cpu_sync_awprot ;
wire        cpu_sync_awvalid;
wire        cpu_sync_awready;
wire [3 :0] cpu_sync_wid    ;
wire [31:0] cpu_sync_wdata  ;
wire [3 :0] cpu_sync_wstrb  ;
wire        cpu_sync_wlast  ;
wire        cpu_sync_wvalid ;
wire        cpu_sync_wready ;
wire [3 :0] cpu_sync_bid    ;
wire [1 :0] cpu_sync_bresp  ;
wire        cpu_sync_bvalid ;
wire        cpu_sync_bready ;

//cpu1 axi
wire [3 :0] cpu1_arid   ;
wire [31:0] cpu1_araddr ;
wire [7 :0] cpu1_arlen  ;
wire [2 :0] cpu1_arsize ;
wire [1 :0] cpu1_arburst;
wire [1 :0] cpu1_arlock ;
wire [3 :0] cpu1_arcache;
wire [2 :0] cpu1_arprot ;
wire        cpu1_arvalid;
wire        cpu1_arready;
wire [3 :0] cpu1_rid    ;
wire [31:0] cpu1_rdata  ;
wire [1 :0] cpu1_rresp  ;
wire        cpu1_rlast  ;
wire        cpu1_rvalid ;
wire        cpu1_rready ;
wire [3 :0] cpu1_awid   ;
wire [31:0] cpu1_awaddr ;
wire [7 :0] cpu1_awlen  ;
wire [2 :0] cpu1_awsize ;
wire [1 :0] cpu1_awburst;
wire [1 :0] cpu1_awlock ;
wire [3 :0] cpu1_awcache;
wire [2 :0] cpu1_awprot ;
wire        cpu1_awvalid;
wire        cpu1_awready;
wire [31:0] cpu1_wdata  ;
wire [3 :0] cpu1_wstrb  ;
wire        cpu1_wlast  ;
wire        cpu1_wvalid ;
wire        cpu1_wready ;
wire [3 :0] cpu1_bid    ;
wire [1 :0] cpu1_bresp  ;
wire        cpu1_bvalid ;
wire        cpu1_bready ;

//cpu1 axi sync (after CDC)
wire [3 :0] cpu1_sync_arid   ;
wire [31:0] cpu1_sync_araddr ;
wire [7 :0] cpu1_sync_arlen  ;
wire [2 :0] cpu1_sync_arsize ;
wire [1 :0] cpu1_sync_arburst;
wire        cpu1_sync_arlock ;
wire [3 :0] cpu1_sync_arcache;
wire [2 :0] cpu1_sync_arprot ;
wire        cpu1_sync_arvalid;
wire        cpu1_sync_arready;
wire [3 :0] cpu1_sync_rid    ;
wire [31:0] cpu1_sync_rdata  ;
wire [1 :0] cpu1_sync_rresp  ;
wire        cpu1_sync_rlast  ;
wire        cpu1_sync_rvalid ;
wire        cpu1_sync_rready ;
wire [3 :0] cpu1_sync_awid   ;
wire [31:0] cpu1_sync_awaddr ;
wire [7 :0] cpu1_sync_awlen  ;
wire [2 :0] cpu1_sync_awsize ;
wire [1 :0] cpu1_sync_awburst;
wire        cpu1_sync_awlock ;
wire [3 :0] cpu1_sync_awcache;
wire [2 :0] cpu1_sync_awprot ;
wire        cpu1_sync_awvalid;
wire        cpu1_sync_awready;
wire [31:0] cpu1_sync_wdata  ;
wire [3 :0] cpu1_sync_wstrb  ;
wire        cpu1_sync_wlast  ;
wire        cpu1_sync_wvalid ;
wire        cpu1_sync_wready ;
wire [3 :0] cpu1_sync_bid    ;
wire [1 :0] cpu1_sync_bresp  ;
wire        cpu1_sync_bvalid ;
wire        cpu1_sync_bready ;

// Intermediate arbiter outs: even=RR(CPU0,CPU2), odd=RR(CPU1,CPU3); then RR into axiIn_0.
// axiIn_1 path never booted on cloud (odd cores silent); fold all masters onto axiIn_0.
wire [3 :0] even_arb_arid   ;
wire [31:0] even_arb_araddr ;
wire [7 :0] even_arb_arlen  ;
wire [2 :0] even_arb_arsize ;
wire [1 :0] even_arb_arburst;
wire        even_arb_arlock ;
wire [3 :0] even_arb_arcache;
wire [2 :0] even_arb_arprot ;
wire        even_arb_arvalid;
wire        even_arb_arready;
wire [3 :0] even_arb_rid    ;
wire [31:0] even_arb_rdata  ;
wire [1 :0] even_arb_rresp  ;
wire        even_arb_rlast  ;
wire        even_arb_rvalid ;
wire        even_arb_rready ;
wire [3 :0] even_arb_awid   ;
wire [31:0] even_arb_awaddr ;
wire [7 :0] even_arb_awlen  ;
wire [2 :0] even_arb_awsize ;
wire [1 :0] even_arb_awburst;
wire        even_arb_awlock ;
wire [3 :0] even_arb_awcache;
wire [2 :0] even_arb_awprot ;
wire        even_arb_awvalid;
wire        even_arb_awready;
wire [31:0] even_arb_wdata  ;
wire [3 :0] even_arb_wstrb  ;
wire        even_arb_wlast  ;
wire        even_arb_wvalid ;
wire        even_arb_wready ;
wire [3 :0] even_arb_bid    ;
wire [1 :0] even_arb_bresp  ;
wire        even_arb_bvalid ;
wire        even_arb_bready ;


// Per-core CDC outputs (before 2:1 RR into axiIn_0 / axiIn_1)
// cpu_sync_* / cpu1_sync_* remain the crossbar axiIn_* ports (arbiter outs).
wire [3 :0] cpu0_cdc_arid   ;
wire [31:0] cpu0_cdc_araddr ;
wire [7 :0] cpu0_cdc_arlen  ;
wire [2 :0] cpu0_cdc_arsize ;
wire [1 :0] cpu0_cdc_arburst;
wire        cpu0_cdc_arlock ;
wire [3 :0] cpu0_cdc_arcache;
wire [2 :0] cpu0_cdc_arprot ;
wire        cpu0_cdc_arvalid;
wire        cpu0_cdc_arready;
wire [3 :0] cpu0_cdc_rid    ;
wire [31:0] cpu0_cdc_rdata  ;
wire [1 :0] cpu0_cdc_rresp  ;
wire        cpu0_cdc_rlast  ;
wire        cpu0_cdc_rvalid ;
wire        cpu0_cdc_rready ;
wire [3 :0] cpu0_cdc_awid   ;
wire [31:0] cpu0_cdc_awaddr ;
wire [7 :0] cpu0_cdc_awlen  ;
wire [2 :0] cpu0_cdc_awsize ;
wire [1 :0] cpu0_cdc_awburst;
wire        cpu0_cdc_awlock ;
wire [3 :0] cpu0_cdc_awcache;
wire [2 :0] cpu0_cdc_awprot ;
wire        cpu0_cdc_awvalid;
wire        cpu0_cdc_awready;
wire [31:0] cpu0_cdc_wdata  ;
wire [3 :0] cpu0_cdc_wstrb  ;
wire        cpu0_cdc_wlast  ;
wire        cpu0_cdc_wvalid ;
wire        cpu0_cdc_wready ;
wire [3 :0] cpu0_cdc_bid    ;
wire [1 :0] cpu0_cdc_bresp  ;
wire        cpu0_cdc_bvalid ;
wire        cpu0_cdc_bready ;

wire [3 :0] cpu1_cdc_arid   ;
wire [31:0] cpu1_cdc_araddr ;
wire [7 :0] cpu1_cdc_arlen  ;
wire [2 :0] cpu1_cdc_arsize ;
wire [1 :0] cpu1_cdc_arburst;
wire        cpu1_cdc_arlock ;
wire [3 :0] cpu1_cdc_arcache;
wire [2 :0] cpu1_cdc_arprot ;
wire        cpu1_cdc_arvalid;
wire        cpu1_cdc_arready;
wire [3 :0] cpu1_cdc_rid    ;
wire [31:0] cpu1_cdc_rdata  ;
wire [1 :0] cpu1_cdc_rresp  ;
wire        cpu1_cdc_rlast  ;
wire        cpu1_cdc_rvalid ;
wire        cpu1_cdc_rready ;
wire [3 :0] cpu1_cdc_awid   ;
wire [31:0] cpu1_cdc_awaddr ;
wire [7 :0] cpu1_cdc_awlen  ;
wire [2 :0] cpu1_cdc_awsize ;
wire [1 :0] cpu1_cdc_awburst;
wire        cpu1_cdc_awlock ;
wire [3 :0] cpu1_cdc_awcache;
wire [2 :0] cpu1_cdc_awprot ;
wire        cpu1_cdc_awvalid;
wire        cpu1_cdc_awready;
wire [31:0] cpu1_cdc_wdata  ;
wire [3 :0] cpu1_cdc_wstrb  ;
wire        cpu1_cdc_wlast  ;
wire        cpu1_cdc_wvalid ;
wire        cpu1_cdc_wready ;
wire [3 :0] cpu1_cdc_bid    ;
wire [1 :0] cpu1_cdc_bresp  ;
wire        cpu1_cdc_bvalid ;
wire        cpu1_cdc_bready ;

//cpu2 axi
wire [3 :0] cpu2_arid   ;
wire [31:0] cpu2_araddr ;
wire [7 :0] cpu2_arlen  ;
wire [2 :0] cpu2_arsize ;
wire [1 :0] cpu2_arburst;
wire [1 :0] cpu2_arlock ;
wire [3 :0] cpu2_arcache;
wire [2 :0] cpu2_arprot ;
wire        cpu2_arvalid;
wire        cpu2_arready;
wire [3 :0] cpu2_rid    ;
wire [31:0] cpu2_rdata  ;
wire [1 :0] cpu2_rresp  ;
wire        cpu2_rlast  ;
wire        cpu2_rvalid ;
wire        cpu2_rready ;
wire [3 :0] cpu2_awid   ;
wire [31:0] cpu2_awaddr ;
wire [7 :0] cpu2_awlen  ;
wire [2 :0] cpu2_awsize ;
wire [1 :0] cpu2_awburst;
wire [1 :0] cpu2_awlock ;
wire [3 :0] cpu2_awcache;
wire [2 :0] cpu2_awprot ;
wire        cpu2_awvalid;
wire        cpu2_awready;
wire [31:0] cpu2_wdata  ;
wire [3 :0] cpu2_wstrb  ;
wire        cpu2_wlast  ;
wire        cpu2_wvalid ;
wire        cpu2_wready ;
wire [3 :0] cpu2_bid    ;
wire [1 :0] cpu2_bresp  ;
wire        cpu2_bvalid ;
wire        cpu2_bready ;

wire [3 :0] cpu2_cdc_arid   ;
wire [31:0] cpu2_cdc_araddr ;
wire [7 :0] cpu2_cdc_arlen  ;
wire [2 :0] cpu2_cdc_arsize ;
wire [1 :0] cpu2_cdc_arburst;
wire        cpu2_cdc_arlock ;
wire [3 :0] cpu2_cdc_arcache;
wire [2 :0] cpu2_cdc_arprot ;
wire        cpu2_cdc_arvalid;
wire        cpu2_cdc_arready;
wire [3 :0] cpu2_cdc_rid    ;
wire [31:0] cpu2_cdc_rdata  ;
wire [1 :0] cpu2_cdc_rresp  ;
wire        cpu2_cdc_rlast  ;
wire        cpu2_cdc_rvalid ;
wire        cpu2_cdc_rready ;
wire [3 :0] cpu2_cdc_awid   ;
wire [31:0] cpu2_cdc_awaddr ;
wire [7 :0] cpu2_cdc_awlen  ;
wire [2 :0] cpu2_cdc_awsize ;
wire [1 :0] cpu2_cdc_awburst;
wire        cpu2_cdc_awlock ;
wire [3 :0] cpu2_cdc_awcache;
wire [2 :0] cpu2_cdc_awprot ;
wire        cpu2_cdc_awvalid;
wire        cpu2_cdc_awready;
wire [31:0] cpu2_cdc_wdata  ;
wire [3 :0] cpu2_cdc_wstrb  ;
wire        cpu2_cdc_wlast  ;
wire        cpu2_cdc_wvalid ;
wire        cpu2_cdc_wready ;
wire [3 :0] cpu2_cdc_bid    ;
wire [1 :0] cpu2_cdc_bresp  ;
wire        cpu2_cdc_bvalid ;
wire        cpu2_cdc_bready ;

//cpu3 axi
wire [3 :0] cpu3_arid   ;
wire [31:0] cpu3_araddr ;
wire [7 :0] cpu3_arlen  ;
wire [2 :0] cpu3_arsize ;
wire [1 :0] cpu3_arburst;
wire [1 :0] cpu3_arlock ;
wire [3 :0] cpu3_arcache;
wire [2 :0] cpu3_arprot ;
wire        cpu3_arvalid;
wire        cpu3_arready;
wire [3 :0] cpu3_rid    ;
wire [31:0] cpu3_rdata  ;
wire [1 :0] cpu3_rresp  ;
wire        cpu3_rlast  ;
wire        cpu3_rvalid ;
wire        cpu3_rready ;
wire [3 :0] cpu3_awid   ;
wire [31:0] cpu3_awaddr ;
wire [7 :0] cpu3_awlen  ;
wire [2 :0] cpu3_awsize ;
wire [1 :0] cpu3_awburst;
wire [1 :0] cpu3_awlock ;
wire [3 :0] cpu3_awcache;
wire [2 :0] cpu3_awprot ;
wire        cpu3_awvalid;
wire        cpu3_awready;
wire [31:0] cpu3_wdata  ;
wire [3 :0] cpu3_wstrb  ;
wire        cpu3_wlast  ;
wire        cpu3_wvalid ;
wire        cpu3_wready ;
wire [3 :0] cpu3_bid    ;
wire [1 :0] cpu3_bresp  ;
wire        cpu3_bvalid ;
wire        cpu3_bready ;

wire [3 :0] cpu3_cdc_arid   ;
wire [31:0] cpu3_cdc_araddr ;
wire [7 :0] cpu3_cdc_arlen  ;
wire [2 :0] cpu3_cdc_arsize ;
wire [1 :0] cpu3_cdc_arburst;
wire        cpu3_cdc_arlock ;
wire [3 :0] cpu3_cdc_arcache;
wire [2 :0] cpu3_cdc_arprot ;
wire        cpu3_cdc_arvalid;
wire        cpu3_cdc_arready;
wire [3 :0] cpu3_cdc_rid    ;
wire [31:0] cpu3_cdc_rdata  ;
wire [1 :0] cpu3_cdc_rresp  ;
wire        cpu3_cdc_rlast  ;
wire        cpu3_cdc_rvalid ;
wire        cpu3_cdc_rready ;
wire [3 :0] cpu3_cdc_awid   ;
wire [31:0] cpu3_cdc_awaddr ;
wire [7 :0] cpu3_cdc_awlen  ;
wire [2 :0] cpu3_cdc_awsize ;
wire [1 :0] cpu3_cdc_awburst;
wire        cpu3_cdc_awlock ;
wire [3 :0] cpu3_cdc_awcache;
wire [2 :0] cpu3_cdc_awprot ;
wire        cpu3_cdc_awvalid;
wire        cpu3_cdc_awready;
wire [31:0] cpu3_cdc_wdata  ;
wire [3 :0] cpu3_cdc_wstrb  ;
wire        cpu3_cdc_wlast  ;
wire        cpu3_cdc_wvalid ;
wire        cpu3_cdc_wready ;
wire [3 :0] cpu3_cdc_bid    ;
wire [1 :0] cpu3_cdc_bresp  ;
wire        cpu3_cdc_bvalid ;
wire        cpu3_cdc_bready ;

// snoop coherency (4-way)
wire        cpu0_snoop_we;
wire [31:0] cpu0_snoop_addr;
wire        cpu1_snoop_we;
wire [31:0] cpu1_snoop_addr;
wire        cpu2_snoop_we;
wire [31:0] cpu2_snoop_addr;
wire        cpu3_snoop_we;
wire [31:0] cpu3_snoop_addr;
wire        cpu0_snoop_inv;
wire [7:0]  cpu0_snoop_index;
wire [19:0] cpu0_snoop_tag;
wire        cpu1_snoop_inv;
wire [7:0]  cpu1_snoop_index;
wire [19:0] cpu1_snoop_tag;
wire        cpu2_snoop_inv;
wire [7:0]  cpu2_snoop_index;
wire [19:0] cpu2_snoop_tag;
wire        cpu3_snoop_inv;
wire [7:0]  cpu3_snoop_index;
wire [19:0] cpu3_snoop_tag;

//axi ram
wire [4 :0] ram_arid   ;
wire [31:0] ram_araddr ;
wire [7 :0] ram_arlen  ;
wire [2 :0] ram_arsize ;
wire [1 :0] ram_arburst;
wire        ram_arlock ;
wire [3 :0] ram_arcache;
wire [2 :0] ram_arprot ;
wire        ram_arvalid;
wire        ram_arready;
wire [4 :0] ram_rid    ;
wire [31:0] ram_rdata  ;
wire [1 :0] ram_rresp  ;
wire        ram_rlast  ;
wire        ram_rvalid ;
wire        ram_rready ;
wire [4 :0] ram_awid   ;
wire [31:0] ram_awaddr ;
wire [7 :0] ram_awlen  ;
wire [2 :0] ram_awsize ;
wire [1 :0] ram_awburst;
wire        ram_awlock ;
wire [3 :0] ram_awcache;
wire [2 :0] ram_awprot ;
wire        ram_awvalid;
wire        ram_awready;
wire [4 :0] ram_wid    ;
wire [31:0] ram_wdata  ;
wire [3 :0] ram_wstrb  ;
wire        ram_wlast  ;
wire        ram_wvalid ;
wire        ram_wready ;
wire [4 :0] ram_bid    ;
wire [1 :0] ram_bresp  ;
wire        ram_bvalid ;
wire        ram_bready ;

//uart axi
wire  uart_arready;
wire  [ 4:0]  uart_rid;
wire  [31:0]  uart_rdata;
wire  [ 1:0]  uart_rresp;
wire  uart_rlast;
wire  uart_rvalid;
wire  uart_awready;
wire  uart_wready;
wire  [ 4:0]  uart_bid;
wire  [ 1:0]  uart_bresp;
wire  uart_bvalid;
wire  [ 4:0]  uart_arid;
wire  [31:0]  uart_araddr;
wire  [ 7:0]  uart_arlen;
wire  [ 2:0]  uart_arsize;
wire  [ 1:0]  uart_arburst;
wire          uart_arlock;
wire  [ 3:0]  uart_arcache;
wire  [ 2:0]  uart_arprot;
wire  uart_arvalid;
wire  uart_rready;
wire  [ 4:0]  uart_awid;
wire  [31:0]  uart_awaddr;
wire  [ 7:0]  uart_awlen;
wire  [ 2:0]  uart_awsize;
wire  [ 1:0]  uart_awburst;
wire          uart_awlock;
wire  [ 3:0]  uart_awcache;
wire  [ 2:0]  uart_awprot;
wire  uart_awvalid;
wire  [ 4:0]  uart_wid;
wire  [31:0]  uart_wdata;
wire  [ 3:0]  uart_wstrb;
wire  uart_wlast;
wire  uart_wvalid;
wire  uart_bready;
wire  irq_rx;

//uart
wire UART_CTS,   UART_RTS;
wire UART_DTR,   UART_DSR;
wire UART_RI,    UART_DCD;
assign UART_CTS = 1'b0;
assign UART_DSR = 1'b0;
assign UART_DCD = 1'b0;
assign UART_RI  = 1'b0;
wire uart0_int   ;
wire uart0_txd_o ;
wire uart0_txd_i ;
wire uart0_txd_oe;
wire uart0_rxd_o ;
wire uart0_rxd_i ;
wire uart0_rxd_oe;
wire uart0_rts_o ;
wire uart0_cts_i ;
wire uart0_dsr_i ;
wire uart0_dcd_i ;
wire uart0_dtr_o ;
wire uart0_ri_i  ;
wire        score_uart_txd;
wire        score_uart_active;
wire [31:0] matmul_crc_result;
wire       score_uart_txd_unused = score_uart_txd;
wire       score_uart_active_unused = score_uart_active;
`ifdef BOARD_SPLIT_UART
/* USB board: unidirectional uart_rxd/uart_txd (same as root rtl/soc_top).
 * Wrapper drives UART_RX from uart_rxd; SoC must not fight the RX pad. */
assign     UART_RX     = 1'bz;
assign     UART_TX     = uart0_txd_o;
assign     uart0_rxd_i = UART_RX;
assign     uart0_txd_i = UART_TX;
`else
assign     UART_RX     = uart0_rxd_oe ? 1'bz : uart0_rxd_o ;
// Cloud dual_coremark: keep CPU UART on TX (do not let matmul score UART steal the pin).
assign     UART_TX     = (uart0_txd_oe ? 1'bz : uart0_txd_o);
assign     uart0_txd_i = UART_TX;
assign     uart0_rxd_i = UART_RX;
`endif
assign     UART_RTS    = uart0_rts_o ;
assign     UART_DTR    = uart0_dtr_o ;
assign     uart0_cts_i = UART_CTS;
assign     uart0_dcd_i = UART_DCD;
assign     uart0_dsr_i = UART_DSR;
assign     uart0_ri_i  = UART_RI ;

//dma master axi
wire [3 :0] dma_m_arid   ;
wire [31:0] dma_m_araddr ;
wire [7 :0] dma_m_arlen  ;
wire [2 :0] dma_m_arsize ;
wire [1 :0] dma_m_arburst;
wire        dma_m_arlock ;
wire [3 :0] dma_m_arcache;
wire [2 :0] dma_m_arprot ;
wire        dma_m_arvalid;
wire        dma_m_arready;
wire [3 :0] dma_m_rid    ;
wire [4 :0] dma_m_rid_pad;
wire [31:0] dma_m_rdata  ;
wire [1 :0] dma_m_rresp  ;
wire        dma_m_rlast  ;
wire        dma_m_rvalid ;
wire        dma_m_rready ;
assign dma_m_rid = dma_m_rid_pad[3:0];
wire [3 :0] dma_m_awid   ;
wire [31:0] dma_m_awaddr ;
wire [7 :0] dma_m_awlen  ;
wire [2 :0] dma_m_awsize ;
wire [1 :0] dma_m_awburst;
wire        dma_m_awlock ;
wire [3 :0] dma_m_awcache;
wire [2 :0] dma_m_awprot ;
wire        dma_m_awvalid;
wire        dma_m_awready;
wire [3 :0] dma_m_wid    ;
wire [31:0] dma_m_wdata  ;
wire [3 :0] dma_m_wstrb  ;
wire        dma_m_wlast  ;
wire        dma_m_wvalid ;
wire        dma_m_wready ;
wire [3 :0] dma_m_bid    ;
wire [1 :0] dma_m_bresp  ;
wire        dma_m_bvalid ;
wire        dma_m_bready ;

// master1 write channels tied off — matmul master is read-only.
// Read channels (dma_m_ar*, dma_m_r*) driven by u_matmul_axi_slave.
assign dma_m_awid       = 4'b0;
assign dma_m_awaddr     = 32'h0;
assign dma_m_awlen      = 8'b0;
assign dma_m_awsize     = 3'b0;
assign dma_m_awburst    = 2'b0;
assign dma_m_awlock     = 1'b0;
assign dma_m_awcache    = 4'b0;
assign dma_m_awprot     = 3'b0;
assign dma_m_awvalid    = 1'b0;
assign dma_m_wid        = 4'b0;
assign dma_m_wdata      = 32'h0;
assign dma_m_wstrb      = 4'b0;
assign dma_m_wlast      = 1'b0;
assign dma_m_wvalid     = 1'b0;
assign dma_m_bready     = 1'b0;

// assign dma_m_arid       = 4'b0  ;
// assign dma_m_araddr     = 32'h0;
// assign dma_m_arlen      = 8'b0  ;
// assign dma_m_arsize     = 3'b0 ;
// assign dma_m_arburst    = 2'b0;
// assign dma_m_arlock     = 1'b0;
// assign dma_m_arcache    = 4'b0;
// assign dma_m_arprot     = 3'b0;
// assign dma_m_arvalid    = 1'b0;
// assign dma_m_rready     = 1'b1;
// assign dma_m_awid       = 4'b0;
// assign dma_m_awaddr     = 32'b0;
// assign dma_m_awlen      = 8'b0;
// assign dma_m_awsize     = 3'b0;
// assign dma_m_awburst    = 2'b0;
// assign dma_m_awlock     = 1'b0;
// assign dma_m_awcache    = 4'b0;
// assign dma_m_awprot     = 3'b0;
// assign dma_m_awvalid    = 1'b1;
// assign dma_m_wid        = 4'b0;
// assign dma_m_wdata      = 32'b0;
// assign dma_m_wstrb      = 4'b0;
// assign dma_m_wlast      = 1'b0;
// assign dma_m_wvalid     = 1'b0;
// assign dma_m_bready     = 1'b1;

wire [4 :0] dma_s_arid   ;
wire [31:0] dma_s_araddr ;
wire [7 :0] dma_s_arlen  ;
wire [2 :0] dma_s_arsize ;
wire [1 :0] dma_s_arburst;
wire        dma_s_arlock ;
wire [3 :0] dma_s_arcache;
wire [2 :0] dma_s_arprot ;
wire        dma_s_arvalid;
wire        dma_s_arready;
wire [4 :0] dma_s_rid    ;
wire [31:0] dma_s_rdata  ;
wire [1 :0] dma_s_rresp  ;
wire        dma_s_rlast  ;
wire        dma_s_rvalid ;
wire        dma_s_rready ;
wire [4 :0] dma_s_awid   ;
wire [31:0] dma_s_awaddr ;
wire [7 :0] dma_s_awlen  ;
wire [2 :0] dma_s_awsize ;
wire [1 :0] dma_s_awburst;
wire        dma_s_awlock ;
wire [3 :0] dma_s_awcache;
wire [2 :0] dma_s_awprot ;
wire        dma_s_awvalid;
wire        dma_s_awready;
wire [31:0] dma_s_wdata  ;
wire [3 :0] dma_s_wstrb  ;
wire        dma_s_wlast  ;
wire        dma_s_wvalid ;
wire        dma_s_wready ;
wire [4 :0] dma_s_bid    ;
wire [1 :0] dma_s_bresp  ;
wire        dma_s_bvalid ;
wire        dma_s_bready ;
wire        dma_finish   ;
wire        dma_group_done;
wire        matmul_irq   ;

// DMA slave (axiOut_5, 0x1f300000) tie-offs — DMA instance removed;
// master1 now routes to matmul. Slave outputs forced to safe values
// so the crossbar never sees floating AXI responses on slave 5.
assign dma_finish    = 1'b0;
assign dma_s_awready = 1'b0;
assign dma_s_wready  = 1'b0;
assign dma_s_bvalid  = 1'b0;
assign dma_s_bid     = 5'b0;
assign dma_s_bresp   = 2'b0;
assign dma_s_arready = 1'b0;
assign dma_s_rid     = 5'b0;
assign dma_s_rdata   = 32'b0;
assign dma_s_rresp   = 2'b0;
assign dma_s_rlast   = 1'b0;
assign dma_s_rvalid  = 1'b0;

// assign dma_s_arready    = 1'b1;
// assign dma_s_rid        = 5'b0;
// assign dma_s_rdata      = 32'b0;
// assign dma_s_rresp      = 2'b0;
// assign dma_s_rlast      = 1'b0;
// assign dma_s_rvalid     = 1'b0;
// assign dma_s_awready    = 1'b1;
// assign dma_s_wready     = 1'b1;
// assign dma_s_bid        = 5'b0;
// assign dma_s_bresp      = 2'b0;
// assign dma_s_bvalid     = 1'b0;

// reserved
wire [4 :0] axiOut_1_arid   ;
wire [31:0] axiOut_1_araddr ;
wire [7 :0] axiOut_1_arlen  ;
wire [2 :0] axiOut_1_arsize ;
wire [1 :0] axiOut_1_arburst;
wire        axiOut_1_arlock ;
wire [3 :0] axiOut_1_arcache;
wire [2 :0] axiOut_1_arprot ;
wire        axiOut_1_arvalid;
wire        axiOut_1_arready;
wire [4 :0] axiOut_1_rid    ;
wire [31:0] axiOut_1_rdata  ;
wire [1 :0] axiOut_1_rresp  ;
wire        axiOut_1_rlast  ;
wire        axiOut_1_rvalid ;
wire        axiOut_1_rready ;
wire [4 :0] axiOut_1_awid   ;
wire [31:0] axiOut_1_awaddr ;
wire [7 :0] axiOut_1_awlen  ;
wire [2 :0] axiOut_1_awsize ;
wire [1 :0] axiOut_1_awburst;
wire        axiOut_1_awlock ;
wire [3 :0] axiOut_1_awcache;
wire [2 :0] axiOut_1_awprot ;
wire        axiOut_1_awvalid;
wire        axiOut_1_awready;
wire [4 :0] axiOut_1_wid    ;
wire [31:0] axiOut_1_wdata  ;
wire [3 :0] axiOut_1_wstrb  ;
wire        axiOut_1_wlast  ;
wire        axiOut_1_wvalid ;
wire        axiOut_1_wready ;
wire [4 :0] axiOut_1_bid    ;
wire [1 :0] axiOut_1_bresp  ;
wire        axiOut_1_bvalid ;
wire        axiOut_1_bready ;

assign axiOut_1_arready = 1'b1;
assign axiOut_1_rid    = 5'b0;
assign axiOut_1_rdata  = 32'b0;
assign axiOut_1_rresp  = 2'b0;
assign axiOut_1_rlast  = 1'b0;
assign axiOut_1_rvalid = 1'b0;
assign axiOut_1_awready = 1'b1;
assign axiOut_1_wready = 1'b1;
assign axiOut_1_bid    = 5'b0;
assign axiOut_1_bresp = 2'b0;
assign axiOut_1_bvalid = 1'b0;


//axi dvi
wire [4 :0] dvi_arid   ;
wire [31:0] dvi_araddr ;
wire [7 :0] dvi_arlen  ;
wire [2 :0] dvi_arsize ;
wire [1 :0] dvi_arburst;
wire [1 :0] dvi_arlock ;
wire [3 :0] dvi_arcache;
wire [2 :0] dvi_arprot ;
wire        dvi_arvalid;
wire        dvi_arready;
wire [4 :0] dvi_rid    ;
wire [31:0] dvi_rdata  ;
wire [1 :0] dvi_rresp  ;
wire        dvi_rlast  ;
wire        dvi_rvalid ;
wire        dvi_rready ;
wire [4 :0] dvi_awid   ;
wire [31:0] dvi_awaddr ;
wire [7 :0] dvi_awlen  ;
wire [2 :0] dvi_awsize ;
wire [1 :0] dvi_awburst;
wire [1 :0] dvi_awlock ;
wire [3 :0] dvi_awcache;
wire [2 :0] dvi_awprot ;
wire        dvi_awvalid;
wire        dvi_awready;
wire [4 :0] dvi_wid    ;
wire [31:0] dvi_wdata  ;
wire [3 :0] dvi_wstrb  ;
wire        dvi_wlast  ;
wire        dvi_wvalid ;
wire        dvi_wready ;
wire [4 :0] dvi_bid    ;
wire [1 :0] dvi_bresp  ;
wire        dvi_bvalid ;
wire        dvi_bready ;

// assign dvi_arready  = 1'b1;
// assign dvi_rid      = 5'b0;
// assign dvi_rdata    = 32'b0;
// assign dvi_rresp    = 2'b0;
// assign dvi_rlast    = 1'b0;
// assign dvi_rvalid   = 1'b0;
// assign dvi_awready  = 1'b1;
// assign dvi_wready   = 1'b1;
// assign dvi_bid      = 5'b0;
// assign dvi_bresp    = 2'b0;
// assign dvi_bvalid   = 1'b0;

//axi confreg
wire [4 :0] confreg_arid   ;
wire [31:0] confreg_araddr ;
wire [7 :0] confreg_arlen  ;
wire [2 :0] confreg_arsize ;
wire [1 :0] confreg_arburst;
wire        confreg_arlock ;
wire [3 :0] confreg_arcache;
wire [2 :0] confreg_arprot ;
wire        confreg_arvalid;
wire        confreg_arready;
wire [4 :0] confreg_rid    ;
wire [31:0] confreg_rdata  ;
wire [1 :0] confreg_rresp  ;
wire        confreg_rlast  ;
wire        confreg_rvalid ;
wire        confreg_rready ;
wire [4 :0] confreg_awid   ;
wire [31:0] confreg_awaddr ;
wire [7 :0] confreg_awlen  ;
wire [2 :0] confreg_awsize ;
wire [1 :0] confreg_awburst;
wire        confreg_awlock ;
wire [3 :0] confreg_awcache;
wire [2 :0] confreg_awprot ;
wire        confreg_awvalid;
wire        confreg_awready;
wire [4 :0] confreg_wid    ;
wire [31:0] confreg_wdata  ;
wire [3 :0] confreg_wstrb  ;
wire        confreg_wlast  ;
wire        confreg_wvalid ;
wire        confreg_wready ;
wire [4 :0] confreg_bid    ;
wire [1 :0] confreg_bresp  ;
wire        confreg_bvalid ;
wire        confreg_bready ;

//slave 6 FFT/IFFT
wire [4 :0] fft_arid   ;
wire [31:0] fft_araddr ;
wire [7 :0] fft_arlen  ;
wire [2 :0] fft_arsize ;
wire [1 :0] fft_arburst;
wire        fft_arlock ;
wire [3 :0] fft_arcache;
wire [2 :0] fft_arprot ;
wire        fft_arvalid;
wire        fft_arready;
wire [4 :0] fft_rid    ;
wire [31:0] fft_rdata  ;
wire [1 :0] fft_rresp  ;
wire        fft_rlast  ;
wire        fft_rvalid ;
wire        fft_rready ;
wire [4 :0] fft_awid   ;
wire [31:0] fft_awaddr ;
wire [7 :0] fft_awlen  ;
wire [2 :0] fft_awsize ;
wire [1 :0] fft_awburst;
wire        fft_awlock ;
wire [3 :0] fft_awcache;
wire [2 :0] fft_awprot ;
wire        fft_awvalid;
wire        fft_awready;
wire [4 :0] fft_wid    ;
wire [31:0] fft_wdata  ;
wire [3 :0] fft_wstrb  ;
wire        fft_wlast  ;
wire        fft_wvalid ;
wire        fft_wready ;
wire [4 :0] fft_bid    ;
wire [1 :0] fft_bresp  ;
wire        fft_bvalid ;
wire        fft_bready ;
wire        fft_finish ;

assign fft_arready = 1'b1;
assign fft_rid    = 5'b0;
assign fft_rdata  = 32'b0;
assign fft_rresp  = 2'b0;
assign fft_rlast  = 1'b0;
assign fft_rvalid = 1'b0;
assign fft_awready = 1'b1;
assign fft_wready = 1'b1;
assign fft_bid    = 5'b0;
assign fft_bresp = 2'b0;
assign fft_bvalid = 1'b0;
assign fft_finish = 1'b0;

//slave 7 - matmul
wire [4 :0] multi_awid   ;
wire [31:0] multi_awaddr ;
wire [7 :0] multi_awlen  ;
wire [2 :0] multi_awsize ;
wire [1 :0] multi_awburst;
wire        multi_awlock ;
wire [3 :0] multi_awcache;
wire [2 :0] multi_awprot ;
wire        multi_awvalid;
wire        multi_awready;
wire [4 :0] multi_wid    ;
wire [31:0] multi_wdata  ;
wire [3 :0] multi_wstrb  ;
wire        multi_wlast  ;
wire        multi_wvalid ;
wire        multi_wready ;
wire        multi_bready ;
wire [4 :0] multi_bid    ;
wire [1 :0] multi_bresp  ;
wire        multi_bvalid ;
wire [4 :0] multi_arid   ;
wire [31:0] multi_araddr ;
wire [7 :0] multi_arlen  ;
wire [2 :0] multi_arsize ;
wire [1 :0] multi_arburst;
wire        multi_arlock ;
wire [3 :0] multi_arcache;
wire [2 :0] multi_arprot ;
wire        multi_arvalid;
wire        multi_arready;
wire        multi_rready ;
wire [4 :0] multi_rid    ;
wire [31:0] multi_rdata  ;
wire [1 :0] multi_rresp  ;
wire        multi_rlast  ;
wire        multi_rvalid ;



wire confreg_int;

AxiCrossbar_2x8  u_AxiCrossbar_2x8 (
    .clk                     ( sys_clk             ),
    .resetn                  ( sys_resetn          ),
    
    //master 0
    //aw
    .axiIn_0_awvalid         ( cpu_sync_awvalid    ),
    .axiIn_0_awready         ( cpu_sync_awready    ),
    .axiIn_0_awaddr          ( cpu_sync_awaddr     ),
    .axiIn_0_awid            ( cpu_sync_awid       ),
    .axiIn_0_awlen           ( cpu_sync_awlen      ),
    .axiIn_0_awsize          ( cpu_sync_awsize     ),
    .axiIn_0_awburst         ( cpu_sync_awburst    ),
    .axiIn_0_awlock          ( cpu_sync_awlock     ),
    .axiIn_0_awcache         ( cpu_sync_awcache    ),
    .axiIn_0_awprot          ( cpu_sync_awprot     ),
    //w
    .axiIn_0_wvalid          ( cpu_sync_wvalid     ),
    .axiIn_0_wready          ( cpu_sync_wready     ),
    .axiIn_0_wdata           ( cpu_sync_wdata      ),
    .axiIn_0_wstrb           ( cpu_sync_wstrb      ),
    .axiIn_0_wlast           ( cpu_sync_wlast      ),
    //b
    .axiIn_0_bready          ( cpu_sync_bready     ),
    .axiIn_0_bvalid          ( cpu_sync_bvalid     ),
    .axiIn_0_bid             ( cpu_sync_bid        ),
    .axiIn_0_bresp           ( cpu_sync_bresp      ),
    //ar
    .axiIn_0_arvalid         ( cpu_sync_arvalid    ),
    .axiIn_0_arready         ( cpu_sync_arready    ),
    .axiIn_0_araddr          ( cpu_sync_araddr     ),
    .axiIn_0_arid            ( cpu_sync_arid       ),
    .axiIn_0_arlen           ( cpu_sync_arlen      ),
    .axiIn_0_arsize          ( cpu_sync_arsize     ),
    .axiIn_0_arburst         ( cpu_sync_arburst    ),
    .axiIn_0_arlock          ( cpu_sync_arlock     ),
    .axiIn_0_arcache         ( cpu_sync_arcache    ),
    .axiIn_0_arprot          ( cpu_sync_arprot     ),
    //r
    .axiIn_0_rvalid          ( cpu_sync_rvalid     ),
    .axiIn_0_rready          ( cpu_sync_rready     ),
    .axiIn_0_rdata           ( cpu_sync_rdata      ),
    .axiIn_0_rid             ( cpu_sync_rid        ),
    .axiIn_0_rresp           ( cpu_sync_rresp      ),
    .axiIn_0_rlast           ( cpu_sync_rlast      ),

    //master 1 — tied off: all CPUs folded onto axiIn_0 via RR tree (axiIn_1 never booted CPU1/3 on cloud)
    //aw
    .axiIn_1_awvalid         ( 1'b0                ),
    .axiIn_1_awready         (                     ),
    .axiIn_1_awaddr          ( 32'b0               ),
    .axiIn_1_awid            ( 4'b0                ),
    .axiIn_1_awlen           ( 8'b0                ),
    .axiIn_1_awsize          ( 3'b0                ),
    .axiIn_1_awburst         ( 2'b0                ),
    .axiIn_1_awlock          ( 1'b0                ),
    .axiIn_1_awcache         ( 4'b0                ),
    .axiIn_1_awprot          ( 3'b0                ),
    //w
    .axiIn_1_wvalid          ( 1'b0                ),
    .axiIn_1_wready          (                     ),
    .axiIn_1_wdata           ( 32'b0               ),
    .axiIn_1_wstrb           ( 4'b0                ),
    .axiIn_1_wlast           ( 1'b0                ),
    //b
    .axiIn_1_bready          ( 1'b1                ),
    .axiIn_1_bvalid          (                     ),
    .axiIn_1_bid             (                     ),
    .axiIn_1_bresp           (                     ),
    //ar
    .axiIn_1_arvalid         ( 1'b0                ),
    .axiIn_1_arready         (                     ),
    .axiIn_1_araddr          ( 32'b0               ),
    .axiIn_1_arid            ( 4'b0                ),
    .axiIn_1_arlen           ( 8'b0                ),
    .axiIn_1_arsize          ( 3'b0                ),
    .axiIn_1_arburst         ( 2'b0                ),
    .axiIn_1_arlock          ( 1'b0                ),
    .axiIn_1_arcache         ( 4'b0                ),
    .axiIn_1_arprot          ( 3'b0                ),
    //r
    .axiIn_1_rvalid          (                     ),
    .axiIn_1_rready          ( 1'b1                ),
    .axiIn_1_rdata           (                     ),
    .axiIn_1_rid             (                     ),
    .axiIn_1_rresp           (                     ),
    .axiIn_1_rlast           (                     ),

    //slave 0
    //aw
    .axiOut_0_awvalid        ( ram_awvalid   ),
    .axiOut_0_awready        ( ram_awready   ),
    .axiOut_0_awaddr         ( ram_awaddr    ),
    .axiOut_0_awid           ( ram_awid      ),
    .axiOut_0_awlen          ( ram_awlen     ),
    .axiOut_0_awsize         ( ram_awsize    ),
    .axiOut_0_awburst        ( ram_awburst   ),
    .axiOut_0_awlock         ( ram_awlock    ),
    .axiOut_0_awcache        ( ram_awcache   ),
    .axiOut_0_awprot         ( ram_awprot    ),
    //w
    .axiOut_0_wvalid         ( ram_wvalid    ),
    .axiOut_0_wready         ( ram_wready    ),
    .axiOut_0_wdata          ( ram_wdata     ),
    .axiOut_0_wstrb          ( ram_wstrb     ),
    .axiOut_0_wlast          ( ram_wlast     ),
    //b
    .axiOut_0_bready         ( ram_bready    ),
    .axiOut_0_bvalid         ( ram_bvalid    ),
    .axiOut_0_bid            ( ram_bid       ),
    .axiOut_0_bresp          ( ram_bresp     ),
    //ar
    .axiOut_0_arvalid        ( ram_arvalid   ),
    .axiOut_0_arready        ( ram_arready   ),
    .axiOut_0_araddr         ( ram_araddr    ),
    .axiOut_0_arid           ( ram_arid      ),
    .axiOut_0_arlen          ( ram_arlen     ),
    .axiOut_0_arsize         ( ram_arsize    ),
    .axiOut_0_arburst        ( ram_arburst   ),
    .axiOut_0_arlock         ( ram_arlock    ),
    .axiOut_0_arcache        ( ram_arcache   ),
    .axiOut_0_arprot         ( ram_arprot    ),
    //r
    .axiOut_0_rvalid         ( ram_rvalid    ),
    .axiOut_0_rready         ( ram_rready    ),
    .axiOut_0_rdata          ( ram_rdata     ),
    .axiOut_0_rid            ( ram_rid       ),
    .axiOut_0_rresp          ( ram_rresp     ),
    .axiOut_0_rlast          ( ram_rlast     ),

    //slave 1
    //aw
    .axiOut_1_awvalid        ( axiOut_1_awvalid   ),
    .axiOut_1_awready        ( axiOut_1_awready   ),
    .axiOut_1_awaddr         ( axiOut_1_awaddr    ),
    .axiOut_1_awid           ( axiOut_1_awid      ),
    .axiOut_1_awlen          ( axiOut_1_awlen     ),
    .axiOut_1_awsize         ( axiOut_1_awsize    ),
    .axiOut_1_awburst        ( axiOut_1_awburst   ),
    .axiOut_1_awlock         ( axiOut_1_awlock    ),
    .axiOut_1_awcache        ( axiOut_1_awcache   ),
    .axiOut_1_awprot         ( axiOut_1_awprot    ),
    //w
    .axiOut_1_wvalid         ( axiOut_1_wvalid    ),
    .axiOut_1_wready         ( axiOut_1_wready    ),
    .axiOut_1_wdata          ( axiOut_1_wdata     ),
    .axiOut_1_wstrb          ( axiOut_1_wstrb     ),
    .axiOut_1_wlast          ( axiOut_1_wlast     ),
    //b
    .axiOut_1_bready         ( axiOut_1_bready    ),
    .axiOut_1_bvalid         ( axiOut_1_bvalid    ),
    .axiOut_1_bid            ( axiOut_1_bid       ),
    .axiOut_1_bresp          ( axiOut_1_bresp     ),
    //ar
    .axiOut_1_arvalid        ( axiOut_1_arvalid   ),
    .axiOut_1_arready        ( axiOut_1_arready   ),
    .axiOut_1_araddr         ( axiOut_1_araddr    ),
    .axiOut_1_arid           ( axiOut_1_arid      ),
    .axiOut_1_arlen          ( axiOut_1_arlen     ),
    .axiOut_1_arsize         ( axiOut_1_arsize    ),
    .axiOut_1_arburst        ( axiOut_1_arburst   ),
    .axiOut_1_arlock         ( axiOut_1_arlock    ),
    .axiOut_1_arcache        ( axiOut_1_arcache   ),
    .axiOut_1_arprot         ( axiOut_1_arprot    ),
    //r
    .axiOut_1_rvalid         ( axiOut_1_rvalid    ),
    .axiOut_1_rready         ( axiOut_1_rready    ),
    .axiOut_1_rdata          ( axiOut_1_rdata     ),
    .axiOut_1_rid            ( axiOut_1_rid       ),
    .axiOut_1_rresp          ( axiOut_1_rresp     ),
    .axiOut_1_rlast          ( axiOut_1_rlast     ),

    //slave 2
    //aw
    .axiOut_2_awvalid        ( uart_awvalid   ),
    .axiOut_2_awready        ( uart_awready   ),
    .axiOut_2_awaddr         ( uart_awaddr    ),
    .axiOut_2_awid           ( uart_awid      ),
    .axiOut_2_awlen          ( uart_awlen     ),
    .axiOut_2_awsize         ( uart_awsize    ),
    .axiOut_2_awburst        ( uart_awburst   ),
    .axiOut_2_awlock         ( uart_awlock    ),
    .axiOut_2_awcache        ( uart_awcache   ),
    .axiOut_2_awprot         ( uart_awprot    ),
    //w
    .axiOut_2_wvalid         ( uart_wvalid    ),
    .axiOut_2_wready         ( uart_wready    ),
    .axiOut_2_wdata          ( uart_wdata     ),
    .axiOut_2_wstrb          ( uart_wstrb     ),
    .axiOut_2_wlast          ( uart_wlast     ),
    //b
    .axiOut_2_bready         ( uart_bready    ),
    .axiOut_2_bvalid         ( uart_bvalid    ),
    .axiOut_2_bid            ( uart_bid       ),
    .axiOut_2_bresp          ( uart_bresp     ),
    //ar
    .axiOut_2_arvalid        ( uart_arvalid   ),
    .axiOut_2_arready        ( uart_arready   ),
    .axiOut_2_araddr         ( uart_araddr    ),
    .axiOut_2_arid           ( uart_arid      ),
    .axiOut_2_arlen          ( uart_arlen     ),
    .axiOut_2_arsize         ( uart_arsize    ),
    .axiOut_2_arburst        ( uart_arburst   ),
    .axiOut_2_arlock         ( uart_arlock    ),
    .axiOut_2_arcache        ( uart_arcache   ),
    .axiOut_2_arprot         ( uart_arprot    ),
    //r
    .axiOut_2_rvalid         ( uart_rvalid    ),
    .axiOut_2_rready         ( uart_rready    ),
    .axiOut_2_rdata          ( uart_rdata     ),
    .axiOut_2_rid            ( uart_rid       ),
    .axiOut_2_rresp          ( uart_rresp     ),
    .axiOut_2_rlast          ( uart_rlast     ),

    //slave 3
    //aw
    .axiOut_3_awvalid        ( dvi_awvalid   ),
    .axiOut_3_awready        ( dvi_awready   ),
    .axiOut_3_awaddr         ( dvi_awaddr    ),
    .axiOut_3_awid           ( dvi_awid      ),
    .axiOut_3_awlen          ( dvi_awlen     ),
    .axiOut_3_awsize         ( dvi_awsize    ),
    .axiOut_3_awburst        ( dvi_awburst   ),
    .axiOut_3_awlock         ( dvi_awlock    ),
    .axiOut_3_awcache        ( dvi_awcache   ),
    .axiOut_3_awprot         ( dvi_awprot    ),
    //w
    .axiOut_3_wvalid         ( dvi_wvalid    ),
    .axiOut_3_wready         ( dvi_wready    ),
    .axiOut_3_wdata          ( dvi_wdata     ),
    .axiOut_3_wstrb          ( dvi_wstrb     ),
    .axiOut_3_wlast          ( dvi_wlast     ),
    //b
    .axiOut_3_bready         ( dvi_bready    ),
    .axiOut_3_bvalid         ( dvi_bvalid    ),
    .axiOut_3_bid            ( dvi_bid       ),
    .axiOut_3_bresp          ( dvi_bresp     ),
    //ar
    .axiOut_3_arvalid        ( dvi_arvalid   ),
    .axiOut_3_arready        ( dvi_arready   ),
    .axiOut_3_araddr         ( dvi_araddr    ),
    .axiOut_3_arid           ( dvi_arid      ),
    .axiOut_3_arlen          ( dvi_arlen     ),
    .axiOut_3_arsize         ( dvi_arsize    ),
    .axiOut_3_arburst        ( dvi_arburst   ),
    .axiOut_3_arlock         ( dvi_arlock    ),
    .axiOut_3_arcache        ( dvi_arcache   ),
    .axiOut_3_arprot         ( dvi_arprot    ),
    //r
    .axiOut_3_rvalid         ( dvi_rvalid    ),
    .axiOut_3_rready         ( dvi_rready    ),
    .axiOut_3_rdata          ( dvi_rdata     ),
    .axiOut_3_rid            ( dvi_rid       ),
    .axiOut_3_rresp          ( dvi_rresp     ),
    .axiOut_3_rlast          ( dvi_rlast     ),


    //slave 4
    //aw
    .axiOut_4_awvalid        ( confreg_awvalid   ),
    .axiOut_4_awready        ( confreg_awready   ),
    .axiOut_4_awaddr         ( confreg_awaddr    ),
    .axiOut_4_awid           ( confreg_awid      ),
    .axiOut_4_awlen          ( confreg_awlen     ),
    .axiOut_4_awsize         ( confreg_awsize    ),
    .axiOut_4_awburst        ( confreg_awburst   ),
    .axiOut_4_awlock         ( confreg_awlock    ),
    .axiOut_4_awcache        ( confreg_awcache   ),
    .axiOut_4_awprot         ( confreg_awprot    ),
    //w
    .axiOut_4_wvalid         ( confreg_wvalid    ),
    .axiOut_4_wready         ( confreg_wready    ),
    .axiOut_4_wdata          ( confreg_wdata     ),
    .axiOut_4_wstrb          ( confreg_wstrb     ),
    .axiOut_4_wlast          ( confreg_wlast     ),
    //b
    .axiOut_4_bready         ( confreg_bready    ),
    .axiOut_4_bvalid         ( confreg_bvalid    ),
    .axiOut_4_bid            ( confreg_bid       ),
    .axiOut_4_bresp          ( confreg_bresp     ),
    //ar
    .axiOut_4_arvalid        ( confreg_arvalid   ),
    .axiOut_4_arready        ( confreg_arready   ),
    .axiOut_4_araddr         ( confreg_araddr    ),
    .axiOut_4_arid           ( confreg_arid      ),
    .axiOut_4_arlen          ( confreg_arlen     ),
    .axiOut_4_arsize         ( confreg_arsize    ),
    .axiOut_4_arburst        ( confreg_arburst   ),
    .axiOut_4_arlock         ( confreg_arlock    ),
    .axiOut_4_arcache        ( confreg_arcache   ),
    .axiOut_4_arprot         ( confreg_arprot    ),
    //r
    .axiOut_4_rvalid         ( confreg_rvalid    ),
    .axiOut_4_rready         ( confreg_rready    ),
    .axiOut_4_rdata          ( confreg_rdata     ),
    .axiOut_4_rid            ( confreg_rid       ),
    .axiOut_4_rresp          ( confreg_rresp     ),
    .axiOut_4_rlast          ( confreg_rlast     ),

    //slave 5
    //aw
    .axiOut_5_awvalid        ( dma_s_awvalid   ),
    .axiOut_5_awready        ( dma_s_awready   ),
    .axiOut_5_awaddr         ( dma_s_awaddr    ),
    .axiOut_5_awid           ( dma_s_awid      ),
    .axiOut_5_awlen          ( dma_s_awlen     ),
    .axiOut_5_awsize         ( dma_s_awsize    ),
    .axiOut_5_awburst        ( dma_s_awburst   ),
    .axiOut_5_awlock         ( dma_s_awlock    ),
    .axiOut_5_awcache        ( dma_s_awcache   ),
    .axiOut_5_awprot         ( dma_s_awprot    ),
    //w
    .axiOut_5_wvalid         ( dma_s_wvalid    ),
    .axiOut_5_wready         ( dma_s_wready    ),
    .axiOut_5_wdata          ( dma_s_wdata     ),
    .axiOut_5_wstrb          ( dma_s_wstrb     ),
    .axiOut_5_wlast          ( dma_s_wlast     ),
    //b
    .axiOut_5_bready         ( dma_s_bready    ),
    .axiOut_5_bvalid         ( dma_s_bvalid    ),
    .axiOut_5_bid            ( dma_s_bid       ),
    .axiOut_5_bresp          ( dma_s_bresp     ),
    //ar
    .axiOut_5_arvalid        ( dma_s_arvalid   ),
    .axiOut_5_arready        ( dma_s_arready   ),
    .axiOut_5_araddr         ( dma_s_araddr    ),
    .axiOut_5_arid           ( dma_s_arid      ),
    .axiOut_5_arlen          ( dma_s_arlen     ),
    .axiOut_5_arsize         ( dma_s_arsize    ),
    .axiOut_5_arburst        ( dma_s_arburst   ),
    .axiOut_5_arlock         ( dma_s_arlock    ),
    .axiOut_5_arcache        ( dma_s_arcache   ),
    .axiOut_5_arprot         ( dma_s_arprot    ),
    //r
    .axiOut_5_rvalid         ( dma_s_rvalid    ),
    .axiOut_5_rready         ( dma_s_rready    ),
    .axiOut_5_rdata          ( dma_s_rdata     ),
    .axiOut_5_rid            ( dma_s_rid       ),
    .axiOut_5_rresp          ( dma_s_rresp     ),
    .axiOut_5_rlast          ( dma_s_rlast     ),

    //slave 6
    //aw
    .axiOut_6_awvalid        ( fft_awvalid     ),
    .axiOut_6_awready        ( fft_awready     ),
    .axiOut_6_awaddr         ( fft_awaddr      ),
    .axiOut_6_awid           ( fft_awid        ),
    .axiOut_6_awlen          ( fft_awlen       ),
    .axiOut_6_awsize         ( fft_awsize      ),
    .axiOut_6_awburst        ( fft_awburst     ),
    .axiOut_6_awlock         ( fft_awlock      ),
    .axiOut_6_awcache        ( fft_awcache     ),
    .axiOut_6_awprot         ( fft_awprot      ),
    //w
    .axiOut_6_wvalid         ( fft_wvalid      ),
    .axiOut_6_wready         ( fft_wready      ),
    .axiOut_6_wdata          ( fft_wdata       ),
    .axiOut_6_wstrb          ( fft_wstrb       ),
    .axiOut_6_wlast          ( fft_wlast       ),
    //b
    .axiOut_6_bready         ( fft_bready      ),
    .axiOut_6_bvalid         ( fft_bvalid      ),
    .axiOut_6_bid            ( fft_bid         ),
    .axiOut_6_bresp          ( fft_bresp       ),
    //ar
    .axiOut_6_arvalid        ( fft_arvalid     ),
    .axiOut_6_arready        ( fft_arready     ),
    .axiOut_6_araddr         ( fft_araddr      ),
    .axiOut_6_arid           ( fft_arid        ),
    .axiOut_6_arlen          ( fft_arlen       ),
    .axiOut_6_arsize         ( fft_arsize      ),
    .axiOut_6_arburst        ( fft_arburst     ),
    .axiOut_6_arlock         ( fft_arlock      ),
    .axiOut_6_arcache        ( fft_arcache     ),
    .axiOut_6_arprot         ( fft_arprot      ),
    //r
    .axiOut_6_rvalid         ( fft_rvalid      ),
    .axiOut_6_rready         ( fft_rready      ),
    .axiOut_6_rdata          ( fft_rdata       ),
    .axiOut_6_rid            ( fft_rid         ),
    .axiOut_6_rresp          ( fft_rresp       ),
    .axiOut_6_rlast          ( fft_rlast       ),

    //slave 7
    //aw
    .axiOut_7_awvalid        ( multi_awvalid   ),
    .axiOut_7_awready        ( multi_awready   ),
    .axiOut_7_awaddr         ( multi_awaddr    ),
    .axiOut_7_awid           ( multi_awid      ),
    .axiOut_7_awlen          ( multi_awlen     ),
    .axiOut_7_awsize         ( multi_awsize    ),
    .axiOut_7_awburst        ( multi_awburst   ),
    .axiOut_7_awlock         ( multi_awlock    ),
    .axiOut_7_awcache        ( multi_awcache   ),
    .axiOut_7_awprot         ( multi_awprot    ),
    //w
    .axiOut_7_wvalid         ( multi_wvalid    ),
    .axiOut_7_wready         ( multi_wready    ),
    .axiOut_7_wdata          ( multi_wdata     ),
    .axiOut_7_wstrb          ( multi_wstrb     ),
    .axiOut_7_wlast          ( multi_wlast     ),
    //b
    .axiOut_7_bready         ( multi_bready    ),
    .axiOut_7_bvalid         ( multi_bvalid    ),
    .axiOut_7_bid            ( multi_bid       ),
    .axiOut_7_bresp          ( multi_bresp     ),
    //ar
    .axiOut_7_arvalid        ( multi_arvalid   ),
    .axiOut_7_arready        ( multi_arready   ),
    .axiOut_7_araddr         ( multi_araddr    ),
    .axiOut_7_arid           ( multi_arid      ),
    .axiOut_7_arlen          ( multi_arlen     ),
    .axiOut_7_arsize         ( multi_arsize    ),
    .axiOut_7_arburst        ( multi_arburst   ),
    .axiOut_7_arlock         ( multi_arlock    ),
    .axiOut_7_arcache        ( multi_arcache   ),
    .axiOut_7_arprot         ( multi_arprot    ),
    //r
    .axiOut_7_rvalid         ( multi_rvalid    ),
    .axiOut_7_rready         ( multi_rready    ),
    .axiOut_7_rdata          ( multi_rdata     ),
    .axiOut_7_rid            ( multi_rid       ),
    .axiOut_7_rresp          ( multi_rresp     ),
    .axiOut_7_rlast          ( multi_rlast     )

);

//dma_dma — REMOVED: master1 now routes to matmul master (read-only AXI)
/*
dma_top u_dma_top (
.aclk ( sys_clk ),
.aresetn ( sys_resetn ),

.s_awid ( dma_s_awid ),
.s_awaddr ( dma_s_awaddr ),
.s_awlen ( dma_s_awlen ),
.s_awsize ( dma_s_awsize ),
.s_awburst ( dma_s_awburst ),
.s_awlock ( dma_s_awlock ),
.s_awcache ( dma_s_awcache ),
.s_awprot ( dma_s_awprot ),
.s_awvalid ( dma_s_awvalid ),
//.s_wid ( dma_s_wid ),
.s_wdata ( dma_s_wdata ),
.s_wstrb ( dma_s_wstrb ),
.s_wlast ( dma_s_wlast ),
.s_wvalid ( dma_s_wvalid ),
.s_bready ( dma_s_bready ),
.s_arid ( dma_s_arid ),
.s_araddr ( dma_s_araddr ),
.s_arlen ( dma_s_arlen ),
.s_arsize ( dma_s_arsize ),
.s_arburst ( dma_s_arburst ),
.s_arlock ( dma_s_arlock ),
.s_arcache ( dma_s_arcache ),
.s_arprot ( dma_s_arprot ),
.s_arvalid ( dma_s_arvalid ),
.s_rready ( dma_s_rready ),
.m_arready ( dma_m_arready ),
.m_rid ( dma_m_rid ),
.m_rdata ( dma_m_rdata ),
.m_rresp ( dma_m_rresp ),
.m_rlast ( dma_m_rlast ),
.m_rvalid ( dma_m_rvalid ),
.m_awready ( dma_m_awready ),
.m_wready ( dma_m_wready ),
.m_bid ( dma_m_bid ),
.m_bresp ( dma_m_bresp ),
.m_bvalid ( dma_m_bvalid ),

.dma_finish ( dma_finish ),
.group_done ( dma_group_done ),
.s_awready ( dma_s_awready ),
.s_wready ( dma_s_wready ),
.s_bid ( dma_s_bid ),
.s_bresp ( dma_s_bresp ),
.s_bvalid ( dma_s_bvalid ),
.s_arready ( dma_s_arready ),
.s_rid ( dma_s_rid ),
.s_rdata ( dma_s_rdata ),
.s_rresp ( dma_s_rresp ),
.s_rlast ( dma_s_rlast ),
.s_rvalid ( dma_s_rvalid ),
.m_arid ( dma_m_arid ),
.m_araddr ( dma_m_araddr ),
.m_arlen ( dma_m_arlen ),
.m_arsize ( dma_m_arsize ),
.m_arburst ( dma_m_arburst ),
.m_arlock ( dma_m_arlock ),
.m_arcache ( dma_m_arcache ),
.m_arprot ( dma_m_arprot ),

.m_arvalid ( dma_m_arvalid ),
.m_rready ( dma_m_rready ),
.m_awid ( dma_m_awid ),
.m_awaddr ( dma_m_awaddr ),
.m_awlen ( dma_m_awlen ),
.m_awsize ( dma_m_awsize ),
.m_awburst ( dma_m_awburst ),
.m_awlock ( dma_m_awlock ),
.m_awcache ( dma_m_awcache ),
.m_awprot ( dma_m_awprot ),
.m_awvalid ( dma_m_awvalid ),
.m_wdata ( dma_m_wdata ),
.m_wstrb ( dma_m_wstrb ),
.m_wlast ( dma_m_wlast ),
.m_wvalid ( dma_m_wvalid ),
.m_bready ( dma_m_bready )
); 
*/

//endregion

//create the CPUCORE cpu0
//#region
core_top #(.CORE_ID(0)) u_cpu(
.intrpt ({7'h0,confreg_int}), //high active

.aclk (cpu_clk),
.aresetn (cpu_resetn), //low active

.snoop_inv   (cpu0_snoop_inv),
.snoop_index (cpu0_snoop_index),
.snoop_tag   (cpu0_snoop_tag),
.snoop_we    (cpu0_snoop_we),
.snoop_addr  (cpu0_snoop_addr),

.arid (cpu_arid ),
.araddr (cpu_araddr ),
.arlen (cpu_arlen ),
.arsize (cpu_arsize ),
.arburst (cpu_arburst ),
.arlock (cpu_arlock ),
.arcache (cpu_arcache),
.arprot (cpu_arprot ),
.arvalid (cpu_arvalid),
.arready (cpu_arready ),

.rid (cpu_rid ),
.rdata (cpu_rdata ),
.rresp (cpu_rresp ),
.rlast (cpu_rlast ),
.rvalid (cpu_rvalid ),
.rready (cpu_rready ),

.awid (cpu_awid ),
.awaddr (cpu_awaddr ),
.awlen (cpu_awlen ),
.awsize (cpu_awsize ),
.awburst (cpu_awburst ),
.awlock (cpu_awlock ),
.awcache (cpu_awcache ),
.awprot (cpu_awprot ),
.awvalid (cpu_awvalid ),
.awready (cpu_awready ),

.wid (),
.wdata (cpu_wdata ),
.wstrb (cpu_wstrb ),
.wlast (cpu_wlast ),
.wvalid (cpu_wvalid ),
.wready (cpu_wready ),

.bid (cpu_bid ),
.bresp (cpu_bresp ),
.bvalid (cpu_bvalid ),
.bready (cpu_bready ),

.break_point (1'b0 ),
.infor_flag (1'b0 ),
.reg_num (5'b0 ),
.ws_valid ( ),
.rf_rdata ( ),

.debug0_wb_pc (debug_wb_pc ),
.debug0_wb_inst (debug_wb_inst ),
.debug0_wb_rf_wen (debug_wb_rf_wen ),
.debug0_wb_rf_wnum (debug_wb_rf_wnum ),
.debug0_wb_rf_wdata (debug_wb_rf_wdata )
);
//#endregion

//create the CPUCORE cpu1
//#region
core_top #(.CORE_ID(1)) u_cpu1(
.intrpt (8'h0), // peripherals interrupt CPU0 only for now

.aclk (cpu_clk),
.aresetn (cpu1_resetn),

.snoop_inv   (cpu1_snoop_inv),
.snoop_index (cpu1_snoop_index),
.snoop_tag   (cpu1_snoop_tag),
.snoop_we    (cpu1_snoop_we),
.snoop_addr  (cpu1_snoop_addr),

.arid (cpu1_arid ),
.araddr (cpu1_araddr ),
.arlen (cpu1_arlen ),
.arsize (cpu1_arsize ),
.arburst (cpu1_arburst ),
.arlock (cpu1_arlock ),
.arcache (cpu1_arcache),
.arprot (cpu1_arprot ),
.arvalid (cpu1_arvalid),
.arready (cpu1_arready ),

.rid (cpu1_rid ),
.rdata (cpu1_rdata ),
.rresp (cpu1_rresp ),
.rlast (cpu1_rlast ),
.rvalid (cpu1_rvalid ),
.rready (cpu1_rready ),

.awid (cpu1_awid ),
.awaddr (cpu1_awaddr ),
.awlen (cpu1_awlen ),
.awsize (cpu1_awsize ),
.awburst (cpu1_awburst ),
.awlock (cpu1_awlock ),
.awcache (cpu1_awcache ),
.awprot (cpu1_awprot ),
.awvalid (cpu1_awvalid ),
.awready (cpu1_awready ),

.wid (),
.wdata (cpu1_wdata ),
.wstrb (cpu1_wstrb ),
.wlast (cpu1_wlast ),
.wvalid (cpu1_wvalid ),
.wready (cpu1_wready ),

.bid (cpu1_bid ),
.bresp (cpu1_bresp ),
.bvalid (cpu1_bvalid ),
.bready (cpu1_bready ),

.break_point (1'b0 ),
.infor_flag (1'b0 ),
.reg_num (5'b0 ),
.ws_valid ( ),
.rf_rdata ( ),

.debug0_wb_pc (debug1_wb_pc ),
.debug0_wb_inst (debug1_wb_inst ),
.debug0_wb_rf_wen (debug1_wb_rf_wen ),
.debug0_wb_rf_wnum (debug1_wb_rf_wnum ),
.debug0_wb_rf_wdata (debug1_wb_rf_wdata )
);
//#endregion

//create the CPUCORE cpu2 (paired with CPU0 on axiIn_0)
//#region
`ifndef DUAL_CORE
core_top #(.CORE_ID(2)) u_cpu2(
.intrpt (8'h0),

.aclk (cpu_clk),
.aresetn (cpu2_resetn),

.snoop_inv   (cpu2_snoop_inv),
.snoop_index (cpu2_snoop_index),
.snoop_tag   (cpu2_snoop_tag),
.snoop_we    (cpu2_snoop_we),
.snoop_addr  (cpu2_snoop_addr),

.arid (cpu2_arid ),
.araddr (cpu2_araddr ),
.arlen (cpu2_arlen ),
.arsize (cpu2_arsize ),
.arburst (cpu2_arburst ),
.arlock (cpu2_arlock ),
.arcache (cpu2_arcache),
.arprot (cpu2_arprot ),
.arvalid (cpu2_arvalid),
.arready (cpu2_arready ),

.rid (cpu2_rid ),
.rdata (cpu2_rdata ),
.rresp (cpu2_rresp ),
.rlast (cpu2_rlast ),
.rvalid (cpu2_rvalid ),
.rready (cpu2_rready ),

.awid (cpu2_awid ),
.awaddr (cpu2_awaddr ),
.awlen (cpu2_awlen ),
.awsize (cpu2_awsize ),
.awburst (cpu2_awburst ),
.awlock (cpu2_awlock ),
.awcache (cpu2_awcache ),
.awprot (cpu2_awprot ),
.awvalid (cpu2_awvalid ),
.awready (cpu2_awready ),

.wid (),
.wdata (cpu2_wdata ),
.wstrb (cpu2_wstrb ),
.wlast (cpu2_wlast ),
.wvalid (cpu2_wvalid ),
.wready (cpu2_wready ),

.bid (cpu2_bid ),
.bresp (cpu2_bresp ),
.bvalid (cpu2_bvalid ),
.bready (cpu2_bready ),

.break_point (1'b0 ),
.infor_flag (1'b0 ),
.reg_num (5'b0 ),
.ws_valid ( ),
.rf_rdata ( ),

.debug0_wb_pc ( ),
.debug0_wb_inst ( ),
.debug0_wb_rf_wen ( ),
.debug0_wb_rf_wnum ( ),
.debug0_wb_rf_wdata ( )
);
//#endregion

//create the CPUCORE cpu3 (paired with CPU1 on axiIn_1)
//#region
core_top #(.CORE_ID(3)) u_cpu3(
.intrpt (8'h0),

.aclk (cpu_clk),
.aresetn (cpu3_resetn),

.snoop_inv   (cpu3_snoop_inv),
.snoop_index (cpu3_snoop_index),
.snoop_tag   (cpu3_snoop_tag),
.snoop_we    (cpu3_snoop_we),
.snoop_addr  (cpu3_snoop_addr),

.arid (cpu3_arid ),
.araddr (cpu3_araddr ),
.arlen (cpu3_arlen ),
.arsize (cpu3_arsize ),
.arburst (cpu3_arburst ),
.arlock (cpu3_arlock ),
.arcache (cpu3_arcache),
.arprot (cpu3_arprot ),
.arvalid (cpu3_arvalid),
.arready (cpu3_arready ),

.rid (cpu3_rid ),
.rdata (cpu3_rdata ),
.rresp (cpu3_rresp ),
.rlast (cpu3_rlast ),
.rvalid (cpu3_rvalid ),
.rready (cpu3_rready ),

.awid (cpu3_awid ),
.awaddr (cpu3_awaddr ),
.awlen (cpu3_awlen ),
.awsize (cpu3_awsize ),
.awburst (cpu3_awburst ),
.awlock (cpu3_awlock ),
.awcache (cpu3_awcache ),
.awprot (cpu3_awprot ),
.awvalid (cpu3_awvalid ),
.awready (cpu3_awready ),

.wid (),
.wdata (cpu3_wdata ),
.wstrb (cpu3_wstrb ),
.wlast (cpu3_wlast ),
.wvalid (cpu3_wvalid ),
.wready (cpu3_wready ),

.bid (cpu3_bid ),
.bresp (cpu3_bresp ),
.bvalid (cpu3_bvalid ),
.bready (cpu3_bready ),

.break_point (1'b0 ),
.infor_flag (1'b0 ),
.reg_num (5'b0 ),
.ws_valid ( ),
.rf_rdata ( ),

.debug0_wb_pc ( ),
.debug0_wb_inst ( ),
.debug0_wb_rf_wen ( ),
.debug0_wb_rf_wnum ( ),
.debug0_wb_rf_wdata ( )
);
//#endregion
`else
/* DUAL_CORE: idle CPU2/CPU3 AXI masters (no core_top). */
assign cpu2_arid    = 4'b0;
assign cpu2_araddr  = 32'b0;
assign cpu2_arlen   = 8'b0;
assign cpu2_arsize  = 3'b0;
assign cpu2_arburst = 2'b0;
assign cpu2_arlock  = 2'b0;
assign cpu2_arcache = 4'b0;
assign cpu2_arprot  = 3'b0;
assign cpu2_arvalid = 1'b0;
assign cpu2_rready  = 1'b1;
assign cpu2_awid    = 4'b0;
assign cpu2_awaddr  = 32'b0;
assign cpu2_awlen   = 8'b0;
assign cpu2_awsize  = 3'b0;
assign cpu2_awburst = 2'b0;
assign cpu2_awlock  = 2'b0;
assign cpu2_awcache = 4'b0;
assign cpu2_awprot  = 3'b0;
assign cpu2_awvalid = 1'b0;
assign cpu2_wdata   = 32'b0;
assign cpu2_wstrb   = 4'b0;
assign cpu2_wlast   = 1'b0;
assign cpu2_wvalid  = 1'b0;
assign cpu2_bready  = 1'b1;
assign cpu2_snoop_we   = 1'b0;
assign cpu2_snoop_addr = 32'b0;

assign cpu3_arid    = 4'b0;
assign cpu3_araddr  = 32'b0;
assign cpu3_arlen   = 8'b0;
assign cpu3_arsize  = 3'b0;
assign cpu3_arburst = 2'b0;
assign cpu3_arlock  = 2'b0;
assign cpu3_arcache = 4'b0;
assign cpu3_arprot  = 3'b0;
assign cpu3_arvalid = 1'b0;
assign cpu3_rready  = 1'b1;
assign cpu3_awid    = 4'b0;
assign cpu3_awaddr  = 32'b0;
assign cpu3_awlen   = 8'b0;
assign cpu3_awsize  = 3'b0;
assign cpu3_awburst = 2'b0;
assign cpu3_awlock  = 2'b0;
assign cpu3_awcache = 4'b0;
assign cpu3_awprot  = 3'b0;
assign cpu3_awvalid = 1'b0;
assign cpu3_wdata   = 32'b0;
assign cpu3_wstrb   = 4'b0;
assign cpu3_wlast   = 1'b0;
assign cpu3_wvalid  = 1'b0;
assign cpu3_bready  = 1'b1;
assign cpu3_snoop_we   = 1'b0;
assign cpu3_snoop_addr = 32'b0;
`endif

`ifndef DUAL_CORE
snoop_hub4 u_snoop_hub4 (
    .clk      (cpu_clk),
    .resetn   (cpu_resetn),
    .c0_we    (cpu0_snoop_we),
    .c0_addr  (cpu0_snoop_addr),
    .c1_we    (cpu1_snoop_we),
    .c1_addr  (cpu1_snoop_addr),
    .c2_we    (cpu2_snoop_we),
    .c2_addr  (cpu2_snoop_addr),
    .c3_we    (cpu3_snoop_we),
    .c3_addr  (cpu3_snoop_addr),
    .c0_inv   (cpu0_snoop_inv),
    .c0_index (cpu0_snoop_index),
    .c0_tag   (cpu0_snoop_tag),
    .c1_inv   (cpu1_snoop_inv),
    .c1_index (cpu1_snoop_index),
    .c1_tag   (cpu1_snoop_tag),
    .c2_inv   (cpu2_snoop_inv),
    .c2_index (cpu2_snoop_index),
    .c2_tag   (cpu2_snoop_tag),
    .c3_inv   (cpu3_snoop_inv),
    .c3_index (cpu3_snoop_index),
    .c3_tag   (cpu3_snoop_tag)
);
`else
snoop_hub u_snoop_hub (
    .clk      (cpu_clk),
    .resetn   (cpu_resetn),
    .c0_we    (cpu0_snoop_we),
    .c0_addr  (cpu0_snoop_addr),
    .c1_we    (cpu1_snoop_we),
    .c1_addr  (cpu1_snoop_addr),
    .c0_inv   (cpu0_snoop_inv),
    .c0_index (cpu0_snoop_index),
    .c0_tag   (cpu0_snoop_tag),
    .c1_inv   (cpu1_snoop_inv),
    .c1_index (cpu1_snoop_index),
    .c1_tag   (cpu1_snoop_tag)
);
assign cpu2_snoop_inv   = 1'b0;
assign cpu2_snoop_index = 8'b0;
assign cpu2_snoop_tag   = 20'b0;
assign cpu3_snoop_inv   = 1'b0;
assign cpu3_snoop_index = 8'b0;
assign cpu3_snoop_tag   = 20'b0;
`endif

//AXI CDC cpu0_cdc
//#region
Axi_CDC cpu0_CDC(
.axiInClk       (cpu_clk),
.axiInRstn       (cpu_resetn),
.axiOutClk      (sys_clk),
.axiOutRstn      (sys_resetn),
.axiIn_awvalid  (cpu_awvalid),
.axiIn_awready  (cpu_awready),
.axiIn_awaddr   (cpu_awaddr ),
.axiIn_awid     (cpu_awid   ),
.axiIn_awlen    (cpu_awlen  ),
.axiIn_awsize   (cpu_awsize ),
.axiIn_awburst  (cpu_awburst),
.axiIn_awlock   (cpu_awlock ),
.axiIn_awcache  (cpu_awcache),
.axiIn_awprot   (cpu_awprot ),
.axiIn_wvalid   (cpu_wvalid ),
.axiIn_wready   (cpu_wready ),
.axiIn_wdata    (cpu_wdata  ),
.axiIn_wstrb    (cpu_wstrb  ),
.axiIn_wlast    (cpu_wlast  ),
.axiIn_bvalid   (cpu_bvalid ),
.axiIn_bready   (cpu_bready ),
.axiIn_bid      (cpu_bid    ),
.axiIn_bresp    (cpu_bresp  ),   
.axiIn_arvalid  (cpu_arvalid),
.axiIn_arready  (cpu_arready),
.axiIn_araddr   (cpu_araddr ),
.axiIn_arid     (cpu_arid   ),
.axiIn_arlen    (cpu_arlen  ),
.axiIn_arsize   (cpu_arsize ),
.axiIn_arburst  (cpu_arburst),
.axiIn_arlock   (cpu_arlock ),
.axiIn_arcache  (cpu_arcache),
.axiIn_arprot   (cpu_arprot ),
.axiIn_rvalid   (cpu_rvalid ),
.axiIn_rready   (cpu_rready ),
.axiIn_rdata    (cpu_rdata  ),
.axiIn_rid      (cpu_rid    ),
.axiIn_rresp    (cpu_rresp  ),
.axiIn_rlast    (cpu_rlast  ),
.axiOut_awvalid (cpu0_cdc_awvalid),
.axiOut_awready (cpu0_cdc_awready),
.axiOut_awaddr   (cpu0_cdc_awaddr ),
.axiOut_awid     (cpu0_cdc_awid   ),
.axiOut_awlen    (cpu0_cdc_awlen  ),
.axiOut_awsize   (cpu0_cdc_awsize ),
.axiOut_awburst  (cpu0_cdc_awburst),
.axiOut_awlock   (cpu0_cdc_awlock ),
.axiOut_awcache  (cpu0_cdc_awcache),
.axiOut_awprot   (cpu0_cdc_awprot ),
.axiOut_wvalid   (cpu0_cdc_wvalid ),
.axiOut_wready   (cpu0_cdc_wready ),
.axiOut_wdata    (cpu0_cdc_wdata  ),
.axiOut_wstrb    (cpu0_cdc_wstrb  ),
.axiOut_wlast    (cpu0_cdc_wlast  ),
.axiOut_bvalid   (cpu0_cdc_bvalid ),
.axiOut_bready   (cpu0_cdc_bready ),
.axiOut_bid      (cpu0_cdc_bid    ),
.axiOut_bresp    (cpu0_cdc_bresp  ),
.axiOut_arvalid  (cpu0_cdc_arvalid),
.axiOut_arready  (cpu0_cdc_arready),
.axiOut_araddr   (cpu0_cdc_araddr ),
.axiOut_arid     (cpu0_cdc_arid   ),
.axiOut_arlen    (cpu0_cdc_arlen  ),
.axiOut_arsize   (cpu0_cdc_arsize ),
.axiOut_arburst  (cpu0_cdc_arburst),
.axiOut_arlock   (cpu0_cdc_arlock ),
.axiOut_arcache  (cpu0_cdc_arcache),
.axiOut_arprot   (cpu0_cdc_arprot ),
.axiOut_rvalid   (cpu0_cdc_rvalid ),
.axiOut_rready   (cpu0_cdc_rready ),
.axiOut_rdata    (cpu0_cdc_rdata  ),
.axiOut_rid      (cpu0_cdc_rid    ),
.axiOut_rresp    (cpu0_cdc_rresp  ),
.axiOut_rlast    (cpu0_cdc_rlast  )
);

//#endregion

//AXI CDC cpu1 — soft-reset BOTH CDC sides; leaving axiOutRstn=sys_resetn
// while CPU held lets sticky *valid on sys side starve RR(CPU1,CPU3).
Axi_CDC cpu1_CDC(
.axiInClk       (cpu_clk),
.axiInRstn       (cpu1_resetn),
.axiOutClk      (sys_clk),
.axiOutRstn      (sys_resetn & confreg_cpu1_resetn),
.axiIn_awvalid  (cpu1_awvalid),
.axiIn_awready  (cpu1_awready),
.axiIn_awaddr   (cpu1_awaddr ),
.axiIn_awid     (cpu1_awid   ),
.axiIn_awlen    (cpu1_awlen  ),
.axiIn_awsize   (cpu1_awsize ),
.axiIn_awburst  (cpu1_awburst),
.axiIn_awlock   (cpu1_awlock ),
.axiIn_awcache  (cpu1_awcache),
.axiIn_awprot   (cpu1_awprot ),
.axiIn_wvalid   (cpu1_wvalid ),
.axiIn_wready   (cpu1_wready ),
.axiIn_wdata    (cpu1_wdata  ),
.axiIn_wstrb    (cpu1_wstrb  ),
.axiIn_wlast    (cpu1_wlast  ),
.axiIn_bvalid   (cpu1_bvalid ),
.axiIn_bready   (cpu1_bready ),
.axiIn_bid      (cpu1_bid    ),
.axiIn_bresp    (cpu1_bresp  ),
.axiIn_arvalid  (cpu1_arvalid),
.axiIn_arready  (cpu1_arready),
.axiIn_araddr   (cpu1_araddr ),
.axiIn_arid     (cpu1_arid   ),
.axiIn_arlen    (cpu1_arlen  ),
.axiIn_arsize   (cpu1_arsize ),
.axiIn_arburst  (cpu1_arburst),
.axiIn_arlock   (cpu1_arlock ),
.axiIn_arcache  (cpu1_arcache),
.axiIn_arprot   (cpu1_arprot ),
.axiIn_rvalid   (cpu1_rvalid ),
.axiIn_rready   (cpu1_rready ),
.axiIn_rdata    (cpu1_rdata  ),
.axiIn_rid      (cpu1_rid    ),
.axiIn_rresp    (cpu1_rresp  ),
.axiIn_rlast    (cpu1_rlast  ),
.axiOut_awvalid (cpu1_cdc_awvalid),
.axiOut_awready (cpu1_cdc_awready),
.axiOut_awaddr   (cpu1_cdc_awaddr ),
.axiOut_awid     (cpu1_cdc_awid   ),
.axiOut_awlen    (cpu1_cdc_awlen  ),
.axiOut_awsize   (cpu1_cdc_awsize ),
.axiOut_awburst  (cpu1_cdc_awburst),
.axiOut_awlock   (cpu1_cdc_awlock ),
.axiOut_awcache  (cpu1_cdc_awcache),
.axiOut_awprot   (cpu1_cdc_awprot ),
.axiOut_wvalid   (cpu1_cdc_wvalid ),
.axiOut_wready   (cpu1_cdc_wready ),
.axiOut_wdata    (cpu1_cdc_wdata  ),
.axiOut_wstrb    (cpu1_cdc_wstrb  ),
.axiOut_wlast    (cpu1_cdc_wlast  ),
.axiOut_bvalid   (cpu1_cdc_bvalid ),
.axiOut_bready   (cpu1_cdc_bready ),
.axiOut_bid      (cpu1_cdc_bid    ),
.axiOut_bresp    (cpu1_cdc_bresp  ),
.axiOut_arvalid  (cpu1_cdc_arvalid),
.axiOut_arready  (cpu1_cdc_arready),
.axiOut_araddr   (cpu1_cdc_araddr ),
.axiOut_arid     (cpu1_cdc_arid   ),
.axiOut_arlen    (cpu1_cdc_arlen  ),
.axiOut_arsize   (cpu1_cdc_arsize ),
.axiOut_arburst  (cpu1_cdc_arburst),
.axiOut_arlock   (cpu1_cdc_arlock ),
.axiOut_arcache  (cpu1_cdc_arcache),
.axiOut_arprot   (cpu1_cdc_arprot ),
.axiOut_rvalid   (cpu1_cdc_rvalid ),
.axiOut_rready   (cpu1_cdc_rready ),
.axiOut_rdata    (cpu1_cdc_rdata  ),
.axiOut_rid      (cpu1_cdc_rid    ),
.axiOut_rresp    (cpu1_cdc_rresp  ),
.axiOut_rlast    (cpu1_cdc_rlast  )
);

//AXI CDC cpu2 / cpu3 (removed under DUAL_CORE — idle RR secondaries)
`ifndef DUAL_CORE
Axi_CDC cpu2_CDC(
.axiInClk       (cpu_clk),
.axiInRstn       (cpu2_resetn),
.axiOutClk      (sys_clk),
.axiOutRstn      (sys_resetn & confreg_cpu2_resetn),
.axiIn_awvalid  (cpu2_awvalid),
.axiIn_awready  (cpu2_awready),
.axiIn_awaddr   (cpu2_awaddr ),
.axiIn_awid     (cpu2_awid   ),
.axiIn_awlen    (cpu2_awlen  ),
.axiIn_awsize   (cpu2_awsize ),
.axiIn_awburst  (cpu2_awburst),
.axiIn_awlock   (cpu2_awlock ),
.axiIn_awcache  (cpu2_awcache),
.axiIn_awprot   (cpu2_awprot ),
.axiIn_wvalid   (cpu2_wvalid ),
.axiIn_wready   (cpu2_wready ),
.axiIn_wdata    (cpu2_wdata  ),
.axiIn_wstrb    (cpu2_wstrb  ),
.axiIn_wlast    (cpu2_wlast  ),
.axiIn_bvalid   (cpu2_bvalid ),
.axiIn_bready   (cpu2_bready ),
.axiIn_bid      (cpu2_bid    ),
.axiIn_bresp    (cpu2_bresp  ),
.axiIn_arvalid  (cpu2_arvalid),
.axiIn_arready  (cpu2_arready),
.axiIn_araddr   (cpu2_araddr ),
.axiIn_arid     (cpu2_arid   ),
.axiIn_arlen    (cpu2_arlen  ),
.axiIn_arsize   (cpu2_arsize ),
.axiIn_arburst  (cpu2_arburst),
.axiIn_arlock   (cpu2_arlock ),
.axiIn_arcache  (cpu2_arcache),
.axiIn_arprot   (cpu2_arprot ),
.axiIn_rvalid   (cpu2_rvalid ),
.axiIn_rready   (cpu2_rready ),
.axiIn_rdata    (cpu2_rdata  ),
.axiIn_rid      (cpu2_rid    ),
.axiIn_rresp    (cpu2_rresp  ),
.axiIn_rlast    (cpu2_rlast  ),
.axiOut_awvalid (cpu2_cdc_awvalid),
.axiOut_awready (cpu2_cdc_awready),
.axiOut_awaddr   (cpu2_cdc_awaddr ),
.axiOut_awid     (cpu2_cdc_awid   ),
.axiOut_awlen    (cpu2_cdc_awlen  ),
.axiOut_awsize   (cpu2_cdc_awsize ),
.axiOut_awburst  (cpu2_cdc_awburst),
.axiOut_awlock   (cpu2_cdc_awlock ),
.axiOut_awcache  (cpu2_cdc_awcache),
.axiOut_awprot   (cpu2_cdc_awprot ),
.axiOut_wvalid   (cpu2_cdc_wvalid ),
.axiOut_wready   (cpu2_cdc_wready ),
.axiOut_wdata    (cpu2_cdc_wdata  ),
.axiOut_wstrb    (cpu2_cdc_wstrb  ),
.axiOut_wlast    (cpu2_cdc_wlast  ),
.axiOut_bvalid   (cpu2_cdc_bvalid ),
.axiOut_bready   (cpu2_cdc_bready ),
.axiOut_bid      (cpu2_cdc_bid    ),
.axiOut_bresp    (cpu2_cdc_bresp  ),
.axiOut_arvalid  (cpu2_cdc_arvalid),
.axiOut_arready  (cpu2_cdc_arready),
.axiOut_araddr   (cpu2_cdc_araddr ),
.axiOut_arid     (cpu2_cdc_arid   ),
.axiOut_arlen    (cpu2_cdc_arlen  ),
.axiOut_arsize   (cpu2_cdc_arsize ),
.axiOut_arburst  (cpu2_cdc_arburst),
.axiOut_arlock   (cpu2_cdc_arlock ),
.axiOut_arcache  (cpu2_cdc_arcache),
.axiOut_arprot   (cpu2_cdc_arprot ),
.axiOut_rvalid   (cpu2_cdc_rvalid ),
.axiOut_rready   (cpu2_cdc_rready ),
.axiOut_rdata    (cpu2_cdc_rdata  ),
.axiOut_rid      (cpu2_cdc_rid    ),
.axiOut_rresp    (cpu2_cdc_rresp  ),
.axiOut_rlast    (cpu2_cdc_rlast  )
);

//AXI CDC cpu3
Axi_CDC cpu3_CDC(
.axiInClk       (cpu_clk),
.axiInRstn       (cpu3_resetn),
.axiOutClk      (sys_clk),
.axiOutRstn      (sys_resetn & confreg_cpu3_resetn),
.axiIn_awvalid  (cpu3_awvalid),
.axiIn_awready  (cpu3_awready),
.axiIn_awaddr   (cpu3_awaddr ),
.axiIn_awid     (cpu3_awid   ),
.axiIn_awlen    (cpu3_awlen  ),
.axiIn_awsize   (cpu3_awsize ),
.axiIn_awburst  (cpu3_awburst),
.axiIn_awlock   (cpu3_awlock ),
.axiIn_awcache  (cpu3_awcache),
.axiIn_awprot   (cpu3_awprot ),
.axiIn_wvalid   (cpu3_wvalid ),
.axiIn_wready   (cpu3_wready ),
.axiIn_wdata    (cpu3_wdata  ),
.axiIn_wstrb    (cpu3_wstrb  ),
.axiIn_wlast    (cpu3_wlast  ),
.axiIn_bvalid   (cpu3_bvalid ),
.axiIn_bready   (cpu3_bready ),
.axiIn_bid      (cpu3_bid    ),
.axiIn_bresp    (cpu3_bresp  ),
.axiIn_arvalid  (cpu3_arvalid),
.axiIn_arready  (cpu3_arready),
.axiIn_araddr   (cpu3_araddr ),
.axiIn_arid     (cpu3_arid   ),
.axiIn_arlen    (cpu3_arlen  ),
.axiIn_arsize   (cpu3_arsize ),
.axiIn_arburst  (cpu3_arburst),
.axiIn_arlock   (cpu3_arlock ),
.axiIn_arcache  (cpu3_arcache),
.axiIn_arprot   (cpu3_arprot ),
.axiIn_rvalid   (cpu3_rvalid ),
.axiIn_rready   (cpu3_rready ),
.axiIn_rdata    (cpu3_rdata  ),
.axiIn_rid      (cpu3_rid    ),
.axiIn_rresp    (cpu3_rresp  ),
.axiIn_rlast    (cpu3_rlast  ),
.axiOut_awvalid (cpu3_cdc_awvalid),
.axiOut_awready (cpu3_cdc_awready),
.axiOut_awaddr   (cpu3_cdc_awaddr ),
.axiOut_awid     (cpu3_cdc_awid   ),
.axiOut_awlen    (cpu3_cdc_awlen  ),
.axiOut_awsize   (cpu3_cdc_awsize ),
.axiOut_awburst  (cpu3_cdc_awburst),
.axiOut_awlock   (cpu3_cdc_awlock ),
.axiOut_awcache  (cpu3_cdc_awcache),
.axiOut_awprot   (cpu3_cdc_awprot ),
.axiOut_wvalid   (cpu3_cdc_wvalid ),
.axiOut_wready   (cpu3_cdc_wready ),
.axiOut_wdata    (cpu3_cdc_wdata  ),
.axiOut_wstrb    (cpu3_cdc_wstrb  ),
.axiOut_wlast    (cpu3_cdc_wlast  ),
.axiOut_bvalid   (cpu3_cdc_bvalid ),
.axiOut_bready   (cpu3_cdc_bready ),
.axiOut_bid      (cpu3_cdc_bid    ),
.axiOut_bresp    (cpu3_cdc_bresp  ),
.axiOut_arvalid  (cpu3_cdc_arvalid),
.axiOut_arready  (cpu3_cdc_arready),
.axiOut_araddr   (cpu3_cdc_araddr ),
.axiOut_arid     (cpu3_cdc_arid   ),
.axiOut_arlen    (cpu3_cdc_arlen  ),
.axiOut_arsize   (cpu3_cdc_arsize ),
.axiOut_arburst  (cpu3_cdc_arburst),
.axiOut_arlock   (cpu3_cdc_arlock ),
.axiOut_arcache  (cpu3_cdc_arcache),
.axiOut_arprot   (cpu3_cdc_arprot ),
.axiOut_rvalid   (cpu3_cdc_rvalid ),
.axiOut_rready   (cpu3_cdc_rready ),
.axiOut_rdata    (cpu3_cdc_rdata  ),
.axiOut_rid      (cpu3_cdc_rid    ),
.axiOut_rresp    (cpu3_cdc_rresp  ),
.axiOut_rlast    (cpu3_cdc_rlast  )
);
`else
assign cpu2_cdc_arid    = 4'b0;
assign cpu2_cdc_araddr  = 32'b0;
assign cpu2_cdc_arlen   = 8'b0;
assign cpu2_cdc_arsize  = 3'b0;
assign cpu2_cdc_arburst = 2'b0;
assign cpu2_cdc_arlock  = 1'b0;
assign cpu2_cdc_arcache = 4'b0;
assign cpu2_cdc_arprot  = 3'b0;
assign cpu2_cdc_arvalid = 1'b0;
assign cpu2_cdc_rready  = 1'b1;
assign cpu2_cdc_awid    = 4'b0;
assign cpu2_cdc_awaddr  = 32'b0;
assign cpu2_cdc_awlen   = 8'b0;
assign cpu2_cdc_awsize  = 3'b0;
assign cpu2_cdc_awburst = 2'b0;
assign cpu2_cdc_awlock  = 1'b0;
assign cpu2_cdc_awcache = 4'b0;
assign cpu2_cdc_awprot  = 3'b0;
assign cpu2_cdc_awvalid = 1'b0;
assign cpu2_cdc_wdata   = 32'b0;
assign cpu2_cdc_wstrb   = 4'b0;
assign cpu2_cdc_wlast   = 1'b0;
assign cpu2_cdc_wvalid  = 1'b0;
assign cpu2_cdc_bready  = 1'b1;
assign cpu2_awready = 1'b0;
assign cpu2_wready  = 1'b0;
assign cpu2_bid     = 4'b0;
assign cpu2_bresp   = 2'b0;
assign cpu2_bvalid  = 1'b0;
assign cpu2_rid     = 4'b0;
assign cpu2_rdata   = 32'b0;
assign cpu2_rresp   = 2'b0;
assign cpu2_rlast   = 1'b0;
assign cpu2_rvalid  = 1'b0;

assign cpu3_cdc_arid    = 4'b0;
assign cpu3_cdc_araddr  = 32'b0;
assign cpu3_cdc_arlen   = 8'b0;
assign cpu3_cdc_arsize  = 3'b0;
assign cpu3_cdc_arburst = 2'b0;
assign cpu3_cdc_arlock  = 1'b0;
assign cpu3_cdc_arcache = 4'b0;
assign cpu3_cdc_arprot  = 3'b0;
assign cpu3_cdc_arvalid = 1'b0;
assign cpu3_cdc_rready  = 1'b1;
assign cpu3_cdc_awid    = 4'b0;
assign cpu3_cdc_awaddr  = 32'b0;
assign cpu3_cdc_awlen   = 8'b0;
assign cpu3_cdc_awsize  = 3'b0;
assign cpu3_cdc_awburst = 2'b0;
assign cpu3_cdc_awlock  = 1'b0;
assign cpu3_cdc_awcache = 4'b0;
assign cpu3_cdc_awprot  = 3'b0;
assign cpu3_cdc_awvalid = 1'b0;
assign cpu3_cdc_wdata   = 32'b0;
assign cpu3_cdc_wstrb   = 4'b0;
assign cpu3_cdc_wlast   = 1'b0;
assign cpu3_cdc_wvalid  = 1'b0;
assign cpu3_cdc_bready  = 1'b1;
assign cpu3_awready = 1'b0;
assign cpu3_wready  = 1'b0;
assign cpu3_bid     = 4'b0;
assign cpu3_bresp   = 2'b0;
assign cpu3_bvalid  = 1'b0;
assign cpu3_rid     = 4'b0;
assign cpu3_rdata   = 32'b0;
assign cpu3_rresp   = 2'b0;
assign cpu3_rlast   = 1'b0;
assign cpu3_rvalid  = 1'b0;
`endif

// Stage A: even pair RR(CPU0, CPU2) -> even_arb
// Mask secondary valids while soft-reset held — CDC may leave *valid high in reset
// and starve the live master inside axi_rr_2to1.
axi_rr_2to1 u_axi_rr_m0 (
.clk(sys_clk),
.resetn(sys_resetn),
.m0_awvalid (cpu0_cdc_awvalid),
.m0_awready (cpu0_cdc_awready),
.m0_awaddr  (cpu0_cdc_awaddr ),
.m0_awid    (cpu0_cdc_awid   ),
.m0_awlen   (cpu0_cdc_awlen  ),
.m0_awsize  (cpu0_cdc_awsize ),
.m0_awburst (cpu0_cdc_awburst),
.m0_awlock  (cpu0_cdc_awlock ),
.m0_awcache (cpu0_cdc_awcache),
.m0_awprot  (cpu0_cdc_awprot ),
.m0_wvalid  (cpu0_cdc_wvalid ),
.m0_wready  (cpu0_cdc_wready ),
.m0_wdata   (cpu0_cdc_wdata  ),
.m0_wstrb   (cpu0_cdc_wstrb  ),
.m0_wlast   (cpu0_cdc_wlast  ),
.m0_bvalid  (cpu0_cdc_bvalid ),
.m0_bready  (cpu0_cdc_bready ),
.m0_bid     (cpu0_cdc_bid    ),
.m0_bresp   (cpu0_cdc_bresp  ),
.m0_arvalid (cpu0_cdc_arvalid),
.m0_arready (cpu0_cdc_arready),
.m0_araddr  (cpu0_cdc_araddr ),
.m0_arid    (cpu0_cdc_arid   ),
.m0_arlen   (cpu0_cdc_arlen  ),
.m0_arsize  (cpu0_cdc_arsize ),
.m0_arburst (cpu0_cdc_arburst),
.m0_arlock  (cpu0_cdc_arlock ),
.m0_arcache (cpu0_cdc_arcache),
.m0_arprot  (cpu0_cdc_arprot ),
.m0_rvalid  (cpu0_cdc_rvalid ),
.m0_rready  (cpu0_cdc_rready ),
.m0_rdata   (cpu0_cdc_rdata  ),
.m0_rid     (cpu0_cdc_rid    ),
.m0_rresp   (cpu0_cdc_rresp  ),
.m0_rlast   (cpu0_cdc_rlast  ),
.m1_awvalid (cpu2_cdc_awvalid & confreg_cpu2_resetn),
.m1_awready (cpu2_cdc_awready),
.m1_awaddr  (cpu2_cdc_awaddr ),
.m1_awid    (cpu2_cdc_awid   ),
.m1_awlen   (cpu2_cdc_awlen  ),
.m1_awsize  (cpu2_cdc_awsize ),
.m1_awburst (cpu2_cdc_awburst),
.m1_awlock  (cpu2_cdc_awlock ),
.m1_awcache (cpu2_cdc_awcache),
.m1_awprot  (cpu2_cdc_awprot ),
.m1_wvalid  (cpu2_cdc_wvalid & confreg_cpu2_resetn),
.m1_wready  (cpu2_cdc_wready ),
.m1_wdata   (cpu2_cdc_wdata  ),
.m1_wstrb   (cpu2_cdc_wstrb  ),
.m1_wlast   (cpu2_cdc_wlast  ),
.m1_bvalid  (cpu2_cdc_bvalid ),
.m1_bready  (cpu2_cdc_bready ),
.m1_bid     (cpu2_cdc_bid    ),
.m1_bresp   (cpu2_cdc_bresp  ),
.m1_arvalid (cpu2_cdc_arvalid & confreg_cpu2_resetn),
.m1_arready (cpu2_cdc_arready),
.m1_araddr  (cpu2_cdc_araddr ),
.m1_arid    (cpu2_cdc_arid   ),
.m1_arlen   (cpu2_cdc_arlen  ),
.m1_arsize  (cpu2_cdc_arsize ),
.m1_arburst (cpu2_cdc_arburst),
.m1_arlock  (cpu2_cdc_arlock ),
.m1_arcache (cpu2_cdc_arcache),
.m1_arprot  (cpu2_cdc_arprot ),
.m1_rvalid  (cpu2_cdc_rvalid ),
.m1_rready  (cpu2_cdc_rready ),
.m1_rdata   (cpu2_cdc_rdata  ),
.m1_rid     (cpu2_cdc_rid    ),
.m1_rresp   (cpu2_cdc_rresp  ),
.m1_rlast   (cpu2_cdc_rlast  ),
.s_awvalid  (even_arb_awvalid),
.s_awready  (even_arb_awready),
.s_awaddr   (even_arb_awaddr ),
.s_awid     (even_arb_awid   ),
.s_awlen    (even_arb_awlen  ),
.s_awsize   (even_arb_awsize ),
.s_awburst  (even_arb_awburst),
.s_awlock   (even_arb_awlock ),
.s_awcache  (even_arb_awcache),
.s_awprot   (even_arb_awprot ),
.s_wvalid   (even_arb_wvalid ),
.s_wready   (even_arb_wready ),
.s_wdata    (even_arb_wdata  ),
.s_wstrb    (even_arb_wstrb  ),
.s_wlast    (even_arb_wlast  ),
.s_bvalid   (even_arb_bvalid ),
.s_bready   (even_arb_bready ),
.s_bid      (even_arb_bid    ),
.s_bresp    (even_arb_bresp  ),
.s_arvalid  (even_arb_arvalid),
.s_arready  (even_arb_arready),
.s_araddr   (even_arb_araddr ),
.s_arid     (even_arb_arid   ),
.s_arlen    (even_arb_arlen  ),
.s_arsize   (even_arb_arsize ),
.s_arburst  (even_arb_arburst),
.s_arlock   (even_arb_arlock ),
.s_arcache  (even_arb_arcache),
.s_arprot   (even_arb_arprot ),
.s_rvalid   (even_arb_rvalid ),
.s_rready   (even_arb_rready ),
.s_rdata    (even_arb_rdata  ),
.s_rid      (even_arb_rid    ),
.s_rresp    (even_arb_rresp  ),
.s_rlast    (even_arb_rlast  )
);

// Stage A': odd pair RR(CPU1, CPU3) -> cpu1_sync_*
axi_rr_2to1 u_axi_rr_m1 (
.clk(sys_clk),
.resetn(sys_resetn),
.m0_awvalid (cpu1_cdc_awvalid & confreg_cpu1_resetn),
.m0_awready (cpu1_cdc_awready),
.m0_awaddr  (cpu1_cdc_awaddr ),
.m0_awid    (cpu1_cdc_awid   ),
.m0_awlen   (cpu1_cdc_awlen  ),
.m0_awsize  (cpu1_cdc_awsize ),
.m0_awburst (cpu1_cdc_awburst),
.m0_awlock  (cpu1_cdc_awlock ),
.m0_awcache (cpu1_cdc_awcache),
.m0_awprot  (cpu1_cdc_awprot ),
.m0_wvalid  (cpu1_cdc_wvalid & confreg_cpu1_resetn),
.m0_wready  (cpu1_cdc_wready ),
.m0_wdata   (cpu1_cdc_wdata  ),
.m0_wstrb   (cpu1_cdc_wstrb  ),
.m0_wlast   (cpu1_cdc_wlast  ),
.m0_bvalid  (cpu1_cdc_bvalid ),
.m0_bready  (cpu1_cdc_bready ),
.m0_bid     (cpu1_cdc_bid    ),
.m0_bresp   (cpu1_cdc_bresp  ),
.m0_arvalid (cpu1_cdc_arvalid & confreg_cpu1_resetn),
.m0_arready (cpu1_cdc_arready),
.m0_araddr  (cpu1_cdc_araddr ),
.m0_arid    (cpu1_cdc_arid   ),
.m0_arlen   (cpu1_cdc_arlen  ),
.m0_arsize  (cpu1_cdc_arsize ),
.m0_arburst (cpu1_cdc_arburst),
.m0_arlock  (cpu1_cdc_arlock ),
.m0_arcache (cpu1_cdc_arcache),
.m0_arprot  (cpu1_cdc_arprot ),
.m0_rvalid  (cpu1_cdc_rvalid ),
.m0_rready  (cpu1_cdc_rready ),
.m0_rdata   (cpu1_cdc_rdata  ),
.m0_rid     (cpu1_cdc_rid    ),
.m0_rresp   (cpu1_cdc_rresp  ),
.m0_rlast   (cpu1_cdc_rlast  ),
.m1_awvalid (cpu3_cdc_awvalid & confreg_cpu3_resetn),
.m1_awready (cpu3_cdc_awready),
.m1_awaddr  (cpu3_cdc_awaddr ),
.m1_awid    (cpu3_cdc_awid   ),
.m1_awlen   (cpu3_cdc_awlen  ),
.m1_awsize  (cpu3_cdc_awsize ),
.m1_awburst (cpu3_cdc_awburst),
.m1_awlock  (cpu3_cdc_awlock ),
.m1_awcache (cpu3_cdc_awcache),
.m1_awprot  (cpu3_cdc_awprot ),
.m1_wvalid  (cpu3_cdc_wvalid & confreg_cpu3_resetn),
.m1_wready  (cpu3_cdc_wready ),
.m1_wdata   (cpu3_cdc_wdata  ),
.m1_wstrb   (cpu3_cdc_wstrb  ),
.m1_wlast   (cpu3_cdc_wlast  ),
.m1_bvalid  (cpu3_cdc_bvalid ),
.m1_bready  (cpu3_cdc_bready ),
.m1_bid     (cpu3_cdc_bid    ),
.m1_bresp   (cpu3_cdc_bresp  ),
.m1_arvalid (cpu3_cdc_arvalid & confreg_cpu3_resetn),
.m1_arready (cpu3_cdc_arready),
.m1_araddr  (cpu3_cdc_araddr ),
.m1_arid    (cpu3_cdc_arid   ),
.m1_arlen   (cpu3_cdc_arlen  ),
.m1_arsize  (cpu3_cdc_arsize ),
.m1_arburst (cpu3_cdc_arburst),
.m1_arlock  (cpu3_cdc_arlock ),
.m1_arcache (cpu3_cdc_arcache),
.m1_arprot  (cpu3_cdc_arprot ),
.m1_rvalid  (cpu3_cdc_rvalid ),
.m1_rready  (cpu3_cdc_rready ),
.m1_rdata   (cpu3_cdc_rdata  ),
.m1_rid     (cpu3_cdc_rid    ),
.m1_rresp   (cpu3_cdc_rresp  ),
.m1_rlast   (cpu3_cdc_rlast  ),
.s_awvalid  (cpu1_sync_awvalid),
.s_awready  (cpu1_sync_awready),
.s_awaddr   (cpu1_sync_awaddr ),
.s_awid     (cpu1_sync_awid   ),
.s_awlen    (cpu1_sync_awlen  ),
.s_awsize   (cpu1_sync_awsize ),
.s_awburst  (cpu1_sync_awburst),
.s_awlock   (cpu1_sync_awlock ),
.s_awcache  (cpu1_sync_awcache),
.s_awprot   (cpu1_sync_awprot ),
.s_wvalid   (cpu1_sync_wvalid ),
.s_wready   (cpu1_sync_wready ),
.s_wdata    (cpu1_sync_wdata  ),
.s_wstrb    (cpu1_sync_wstrb  ),
.s_wlast    (cpu1_sync_wlast  ),
.s_bvalid   (cpu1_sync_bvalid ),
.s_bready   (cpu1_sync_bready ),
.s_bid      (cpu1_sync_bid    ),
.s_bresp    (cpu1_sync_bresp  ),
.s_arvalid  (cpu1_sync_arvalid),
.s_arready  (cpu1_sync_arready),
.s_araddr   (cpu1_sync_araddr ),
.s_arid     (cpu1_sync_arid   ),
.s_arlen    (cpu1_sync_arlen  ),
.s_arsize   (cpu1_sync_arsize ),
.s_arburst  (cpu1_sync_arburst),
.s_arlock   (cpu1_sync_arlock ),
.s_arcache  (cpu1_sync_arcache),
.s_arprot   (cpu1_sync_arprot ),
.s_rvalid   (cpu1_sync_rvalid ),
.s_rready   (cpu1_sync_rready ),
.s_rdata    (cpu1_sync_rdata  ),
.s_rid      (cpu1_sync_rid    ),
.s_rresp    (cpu1_sync_rresp  ),
.s_rlast    (cpu1_sync_rlast  )
);
// Stage B: fold even+odd onto proven axiIn_0 (cloud: axiIn_1 never fetched for CPU1/3)
axi_rr_2to1 u_axi_rr_root (
.clk(sys_clk),
.resetn(sys_resetn),
.m0_awvalid (even_arb_awvalid),
.m0_awready (even_arb_awready),
.m0_awaddr  (even_arb_awaddr ),
.m0_awid    (even_arb_awid   ),
.m0_awlen   (even_arb_awlen  ),
.m0_awsize  (even_arb_awsize ),
.m0_awburst (even_arb_awburst),
.m0_awlock  (even_arb_awlock ),
.m0_awcache (even_arb_awcache),
.m0_awprot  (even_arb_awprot ),
.m0_wvalid  (even_arb_wvalid ),
.m0_wready  (even_arb_wready ),
.m0_wdata   (even_arb_wdata  ),
.m0_wstrb   (even_arb_wstrb  ),
.m0_wlast   (even_arb_wlast  ),
.m0_bvalid  (even_arb_bvalid ),
.m0_bready  (even_arb_bready ),
.m0_bid     (even_arb_bid    ),
.m0_bresp   (even_arb_bresp  ),
.m0_arvalid (even_arb_arvalid),
.m0_arready (even_arb_arready),
.m0_araddr  (even_arb_araddr ),
.m0_arid    (even_arb_arid   ),
.m0_arlen   (even_arb_arlen  ),
.m0_arsize  (even_arb_arsize ),
.m0_arburst (even_arb_arburst),
.m0_arlock  (even_arb_arlock ),
.m0_arcache (even_arb_arcache),
.m0_arprot  (even_arb_arprot ),
.m0_rvalid  (even_arb_rvalid ),
.m0_rready  (even_arb_rready ),
.m0_rdata   (even_arb_rdata  ),
.m0_rid     (even_arb_rid    ),
.m0_rresp   (even_arb_rresp  ),
.m0_rlast   (even_arb_rlast  ),
.m1_awvalid (cpu1_sync_awvalid),
.m1_awready (cpu1_sync_awready),
.m1_awaddr  (cpu1_sync_awaddr ),
.m1_awid    (cpu1_sync_awid   ),
.m1_awlen   (cpu1_sync_awlen  ),
.m1_awsize  (cpu1_sync_awsize ),
.m1_awburst (cpu1_sync_awburst),
.m1_awlock  (cpu1_sync_awlock ),
.m1_awcache (cpu1_sync_awcache),
.m1_awprot  (cpu1_sync_awprot ),
.m1_wvalid  (cpu1_sync_wvalid ),
.m1_wready  (cpu1_sync_wready ),
.m1_wdata   (cpu1_sync_wdata  ),
.m1_wstrb   (cpu1_sync_wstrb  ),
.m1_wlast   (cpu1_sync_wlast  ),
.m1_bvalid  (cpu1_sync_bvalid ),
.m1_bready  (cpu1_sync_bready ),
.m1_bid     (cpu1_sync_bid    ),
.m1_bresp   (cpu1_sync_bresp  ),
.m1_arvalid (cpu1_sync_arvalid),
.m1_arready (cpu1_sync_arready),
.m1_araddr  (cpu1_sync_araddr ),
.m1_arid    (cpu1_sync_arid   ),
.m1_arlen   (cpu1_sync_arlen  ),
.m1_arsize  (cpu1_sync_arsize ),
.m1_arburst (cpu1_sync_arburst),
.m1_arlock  (cpu1_sync_arlock ),
.m1_arcache (cpu1_sync_arcache),
.m1_arprot  (cpu1_sync_arprot ),
.m1_rvalid  (cpu1_sync_rvalid ),
.m1_rready  (cpu1_sync_rready ),
.m1_rdata   (cpu1_sync_rdata  ),
.m1_rid     (cpu1_sync_rid    ),
.m1_rresp   (cpu1_sync_rresp  ),
.m1_rlast   (cpu1_sync_rlast  ),
.s_awvalid  (cpu_sync_awvalid),
.s_awready  (cpu_sync_awready),
.s_awaddr   (cpu_sync_awaddr ),
.s_awid     (cpu_sync_awid   ),
.s_awlen    (cpu_sync_awlen  ),
.s_awsize   (cpu_sync_awsize ),
.s_awburst  (cpu_sync_awburst),
.s_awlock   (cpu_sync_awlock ),
.s_awcache  (cpu_sync_awcache),
.s_awprot   (cpu_sync_awprot ),
.s_wvalid   (cpu_sync_wvalid ),
.s_wready   (cpu_sync_wready ),
.s_wdata    (cpu_sync_wdata  ),
.s_wstrb    (cpu_sync_wstrb  ),
.s_wlast    (cpu_sync_wlast  ),
.s_bvalid   (cpu_sync_bvalid ),
.s_bready   (cpu_sync_bready ),
.s_bid      (cpu_sync_bid    ),
.s_bresp    (cpu_sync_bresp  ),
.s_arvalid  (cpu_sync_arvalid),
.s_arready  (cpu_sync_arready),
.s_araddr   (cpu_sync_araddr ),
.s_arid     (cpu_sync_arid   ),
.s_arlen    (cpu_sync_arlen  ),
.s_arsize   (cpu_sync_arsize ),
.s_arburst  (cpu_sync_arburst),
.s_arlock   (cpu_sync_arlock ),
.s_arcache  (cpu_sync_arcache),
.s_arprot   (cpu_sync_arprot ),
.s_rvalid   (cpu_sync_rvalid ),
.s_rready   (cpu_sync_rready ),
.s_rdata    (cpu_sync_rdata  ),
.s_rid      (cpu_sync_rid    ),
.s_rresp    (cpu_sync_rresp  ),
.s_rlast    (cpu_sync_rlast  )
);



//AXI2SRAM  4store with axiOut_0
//#region
`ifndef SRAM_Init_File
`define SRAM_Init_File "none"
`endif

`ifdef LAB_A7_BRAM
/* LS-FPGA-A7 lab kit: on-chip 1MB BRAM + MIF preload (no ThinPad BaseRAM). */
axi_wrap_ram_sp #(
    .Init_File(`SRAM_Init_File)
) u_axi_ram (
.aclk ( sys_clk ),
.aresetn ( sys_resetn ),
.axi_arid ( ram_arid ),
.axi_araddr ( ram_araddr ),
.axi_arlen ( ram_arlen ),
.axi_arsize ( ram_arsize ),
.axi_arburst ( ram_arburst ),
.axi_arlock ( {1'b0, ram_arlock} ),
.axi_arcache ( ram_arcache ),
.axi_arprot ( ram_arprot ),
.axi_arvalid ( ram_arvalid ),
.axi_arready ( ram_arready ),
.axi_rid ( ram_rid ),
.axi_rdata ( ram_rdata ),
.axi_rresp ( ram_rresp ),
.axi_rlast ( ram_rlast ),
.axi_rvalid ( ram_rvalid ),
.axi_rready ( ram_rready ),
.axi_awid ( ram_awid ),
.axi_awaddr ( ram_awaddr ),
.axi_awlen ( ram_awlen ),
.axi_awsize ( ram_awsize ),
.axi_awburst ( ram_awburst ),
.axi_awlock ( {1'b0, ram_awlock} ),
.axi_awcache ( ram_awcache ),
.axi_awprot ( ram_awprot ),
.axi_awvalid ( ram_awvalid ),
.axi_awready ( ram_awready ),
.axi_wdata( ram_wdata ),
.axi_wstrb ( ram_wstrb ),
.axi_wlast ( ram_wlast ),
.axi_wvalid ( ram_wvalid ),
.axi_wready ( ram_wready ),
.axi_bid ( ram_bid ),
.axi_bresp ( ram_bresp ),
.axi_bvalid ( ram_bvalid ),
.axi_bready ( ram_bready )
);
/* Soft-sensor demo does not use matmul ExtRAM DMA — keep master idle-safe. */
assign dma_m_arready = 1'b0;
assign dma_m_rid_pad = 5'b0;
assign dma_m_rdata   = 32'b0;
assign dma_m_rresp   = 2'b0;
assign dma_m_rlast   = 1'b0;
assign dma_m_rvalid  = 1'b0;
assign base_ram_addr = 20'b0;
assign base_ram_be_n = 4'hf;
assign base_ram_ce_n = 1'b1;
assign base_ram_oe_n = 1'b1;
assign base_ram_we_n = 1'b1;
assign ext_ram_addr  = 20'b0;
assign ext_ram_be_n  = 4'hf;
assign ext_ram_ce_n  = 1'b1;
assign ext_ram_oe_n  = 1'b1;
assign ext_ram_we_n  = 1'b1;
`else
axi_wrap_ram_sp_external u_axi_ram (
.aclk ( sys_clk ),
.aresetn ( sys_resetn ),
//ar
.axi_arid ( ram_arid ),
.axi_araddr ( ram_araddr ),
.axi_arlen ( ram_arlen ),
.axi_arsize ( ram_arsize ),
.axi_arburst ( ram_arburst ),
.axi_arlock ( ram_arlock ),
.axi_arcache ( ram_arcache ),
.axi_arprot ( ram_arprot ),
.axi_arvalid ( ram_arvalid ),
.axi_arready ( ram_arready ),
//r
.axi_rid ( ram_rid ),
.axi_rdata ( ram_rdata ),
.axi_rresp ( ram_rresp ),
.axi_rlast ( ram_rlast ),
.axi_rvalid ( ram_rvalid ),
.axi_rready ( ram_rready ),
//aw
.axi_awid ( ram_awid ),
.axi_awaddr ( ram_awaddr ),
.axi_awlen ( ram_awlen ),
.axi_awsize ( ram_awsize ),
.axi_awburst ( ram_awburst ),
.axi_awlock ( ram_awlock ),
.axi_awcache ( ram_awcache ),
.axi_awprot ( ram_awprot ),
.axi_awvalid ( ram_awvalid ),
.axi_awready ( ram_awready ),
//w
.axi_wdata( ram_wdata ),
.axi_wstrb ( ram_wstrb ),
.axi_wlast ( ram_wlast ),
.axi_wvalid ( ram_wvalid ),
.axi_wready ( ram_wready ),
//b ram
.axi_bid ( ram_bid ),
.axi_bresp ( ram_bresp ),
.axi_bvalid ( ram_bvalid ),
.axi_bready ( ram_bready ),

/* Matmul ExtRAM DMA — private port (bypasses crossbar) */
.m_arid    ( {1'b0, dma_m_arid} ),
.m_araddr  ( dma_m_araddr  ),
.m_arlen   ( dma_m_arlen   ),
.m_arsize  ( dma_m_arsize  ),
.m_arburst ( dma_m_arburst ),
.m_arlock  ( dma_m_arlock  ),
.m_arcache ( dma_m_arcache ),
.m_arprot  ( dma_m_arprot  ),
.m_arvalid ( dma_m_arvalid ),
.m_arready ( dma_m_arready ),
.m_rid     ( dma_m_rid_pad ),
.m_rdata   ( dma_m_rdata   ),
.m_rresp   ( dma_m_rresp   ),
.m_rlast   ( dma_m_rlast   ),
.m_rvalid  ( dma_m_rvalid  ),
.m_rready  ( dma_m_rready  ),

.base_ram_addr ( base_ram_addr ),
.base_ram_be_n ( base_ram_be_n ),
.base_ram_ce_n ( base_ram_ce_n ),
.base_ram_oe_n ( base_ram_oe_n ),
.base_ram_we_n ( base_ram_we_n ),
.ext_ram_addr ( ext_ram_addr ),
.ext_ram_be_n ( ext_ram_be_n ),
.ext_ram_ce_n ( ext_ram_ce_n ),
.ext_ram_oe_n ( ext_ram_oe_n ),
.ext_ram_we_n ( ext_ram_we_n ),

.base_ram_data ( base_ram_data),
.ext_ram_data ( ext_ram_data)
);
`endif

//#endregion

//uart**cleaned**
//region
//UART_CONTROLLER
wire        av_apb_req;
wire        av_apb_ack;
wire        av_apb_rw;
wire        av_apb_psel;
wire        av_apb_enab;
wire [19:0] av_apb_addr;
wire [7:0]  av_apb_wdata;
wire [7:0]  av_apb_rdata;

wire        apb_fpu_req;
wire        apb_fpu_ack;
wire        apb_fpu_rw;
wire        apb_fpu_psel;
wire        apb_fpu_enab;
wire [19:0] apb_fpu_addr;
wire [31:0] apb_fpu_datai;
wire [31:0] apb_fpu_datao;
wire        fpu_irq;

`ifndef AV_DEMO
assign av_apb_ack   = 1'b1;
assign av_apb_rdata = 8'h00;
`endif

axi_uart_controller u_axi_uart_controller
(
.clk (sys_clk ),
.rst_n (sys_resetn ),

.axi_s_awid (uart_awid ),
.axi_s_awaddr (uart_awaddr ),
.axi_s_awlen (uart_awlen ),
.axi_s_awsize (uart_awsize ),
.axi_s_awburst (uart_awburst ),
.axi_s_awlock (uart_awlock ),
.axi_s_awcache (uart_awcache ),
.axi_s_awprot (uart_awprot ),
.axi_s_awvalid (uart_awvalid ),
.axi_s_awready (uart_awready ),
.axi_s_wid (),
.axi_s_wdata (uart_wdata ),
.axi_s_wstrb (uart_wstrb ),
.axi_s_wlast (uart_wlast ),
.axi_s_wvalid (uart_wvalid ),
.axi_s_wready (uart_wready ),
.axi_s_bid (uart_bid ),
.axi_s_bresp (uart_bresp ),
.axi_s_bvalid (uart_bvalid ),
.axi_s_bready (uart_bready ),
.axi_s_arid (uart_arid ),
.axi_s_araddr (uart_araddr ),
.axi_s_arlen (uart_arlen ),
.axi_s_arsize (uart_arsize ),
.axi_s_arburst (uart_arburst ),
.axi_s_arlock (uart_arlock ),
.axi_s_arcache (uart_arcache ),
.axi_s_arprot (uart_arprot ),
.axi_s_arvalid (uart_arvalid ),
.axi_s_arready (uart_arready ),
.axi_s_rid (uart_rid ),
.axi_s_rdata (uart_rdata ),
.axi_s_rresp (uart_rresp ),
.axi_s_rlast (uart_rlast ),
.axi_s_rvalid (uart_rvalid ),
.axi_s_rready (uart_rready ),

.apb_rw_dma (1'b0 ),
.apb_psel_dma (1'b0 ),
.apb_enab_dma (1'b0 ),
.apb_addr_dma (20'b0 ),
.apb_valid_dma (1'b0 ),
.apb_wdata_dma (32'b0 ),
.apb_rdata_dma ( ),
.apb_ready_dma ( ),
.dma_grant ( ),

.dma_req_o ( ),
.dma_ack_i (1'b0 ),

.apb1_req_o   (apb_fpu_req   ),
.apb1_ack_i   (apb_fpu_ack   ),
.apb1_rw_o    (apb_fpu_rw    ),
.apb1_psel_o  (apb_fpu_psel  ),
.apb1_enab_o  (apb_fpu_enab  ),
.apb1_addr_o  (apb_fpu_addr  ),
.apb1_datao_o (apb_fpu_datai ),
.apb1_datai_i (apb_fpu_datao ),

.apb2_req_o   (av_apb_req   ),
.apb2_ack_i   (av_apb_ack   ),
.apb2_rw_o    (av_apb_rw    ),
.apb2_psel_o  (av_apb_psel  ),
.apb2_enab_o  (av_apb_enab  ),
.apb2_addr_o  (av_apb_addr  ),
.apb2_datao_o (av_apb_wdata ),
.apb2_datai_i (av_apb_rdata ),

//UART0
.uart0_txd_i (uart0_txd_i ),
.uart0_txd_o (uart0_txd_o ),
.uart0_txd_oe (uart0_txd_oe ),
.uart0_rxd_i (uart0_rxd_i ),
.uart0_rxd_o (uart0_rxd_o ),
.uart0_rxd_oe (uart0_rxd_oe ),
.uart0_rts_o (uart0_rts_o ),
.uart0_dtr_o (uart0_dtr_o ),
.uart0_cts_i (uart0_cts_i ),
.uart0_dsr_i (uart0_dsr_i ),
.uart0_dcd_i (uart0_dcd_i ),
.uart0_ri_i (uart0_ri_i ),
.uart0_int (uart0_int )
);

/* APB DEV1 @ 0xbf004000 — IEEE-754 FPU (original APB seat; do not move to AXI) */
APB_FPU_Top u_fpu (
    .sys_clk    (sys_clk),
    .sys_resetn (sys_resetn),
    .apb_psel   (apb_fpu_psel),
    .apb_enab   (apb_fpu_enab),
    .apb_rw     (apb_fpu_rw),
    .apb_addr   (apb_fpu_addr[7:0]),
    .apb_datai  (apb_fpu_datai),
    .apb_datao  (apb_fpu_datao),
    .apb_ack    (apb_fpu_ack),
    .fpu_irq    (fpu_irq)
);

`ifdef AV_DEMO
wire av_camera_sel = (av_apb_addr[13:12] == 2'b01);
wire av_i2s_ack;
wire [7:0] av_i2s_rdata;
wire av_camera_ack;
wire [7:0] av_camera_rdata;
wire signed [23:0] av_mic_left_24;
wire signed [23:0] av_mic_right_24;
/* 24-bit I2S → 16-bit PCM: keep MSBs (old 16-bit wire kept LSBs → tiny volume). */
wire signed [15:0] av_mic_left  = av_mic_left_24[23:8];
wire signed [15:0] av_mic_right = av_mic_right_24[23:8];
wire av_mic_finished_left;
wire av_mic_finished_right;

assign av_apb_ack   = av_camera_sel ? av_camera_ack   : av_i2s_ack;
assign av_apb_rdata = av_camera_sel ? av_camera_rdata : av_i2s_rdata;

mic_sample u_av_mic_sample (
    .clk               (sys_clk),
    .rst_n             (sys_resetn),
    .mic_clk           (mic_clk),
    .mic_ws            (mic_ws),
    .mic_so            (mic_so),
    .mic_data_left     (av_mic_left_24),
    .mic_data_right    (av_mic_right_24),
    .finished_left     (av_mic_finished_left),
    .finished_right    (av_mic_finished_right)
);

APB_I2S u_av_audio (
    .sys_clk      (sys_clk),
    .sys_resetn   (sys_resetn),
    .apb_req      (av_apb_req & ~av_camera_sel),
    .apb_ack      (av_i2s_ack),
    .apb_rw       (av_apb_rw),
    .apb_psel     (av_apb_psel & ~av_camera_sel),
    .apb_enab     (av_apb_enab & ~av_camera_sel),
    .apb_addr     (av_apb_addr[7:0]),
    .apb_datai    (av_apb_wdata),
    .apb_datao    (av_i2s_rdata),
    .mic_clk      (mic_clk),
    .mic_ws       (mic_ws),
    .mic_so       (mic_so),
    .speaker_left (16'sd0),
    .speaker_right(16'sd0),
    .mic_irq      ()
);

fpga_top_usb_camera u_av_camera (
    .clk50mhz    (sys_clk),
    .button      (cam_button),
    .led         (cam_led),
    .usb_dp_pull (cam_usb_dp_pull),
    .usb_dp      (cam_usb_dp),
    .usb_dn      (cam_usb_dn),
    .uart_tx     (cam_uart_tx),
    .sys_clk     (sys_clk),
    .sys_resetn  (sys_resetn),
    .apb_req     (av_apb_req & av_camera_sel),
    .apb_ack     (av_camera_ack),
    .apb_rw      (av_apb_rw),
    .apb_psel    (av_apb_psel & av_camera_sel),
    .apb_enab    (av_apb_enab & av_camera_sel),
    .apb_addr    (av_apb_addr[11:0]),
    .apb_datai   (av_apb_wdata),
    .apb_datao   (av_camera_rdata),
    .cam_pclk    (cam_pclk),
    .cam_vsync   (cam_vsync),
    .cam_href    (cam_href),
    .cam_data    (cam_data),
    .cam_rst_n   (cam_rst_n),
    .cam_pwdn    (cam_pwdn),
    .cam_scl     (cam_scl),
    .cam_sda     (cam_sda)
);

/* ---- UAC: mic PCM -> FIR (~500 Hz LPF) -> USB Audio Class ---- */
wire        clk60mhz_uac;
wire        uac_pll_locked;
wire        uac_usb_rstn;
wire        uac_audio_en;
wire [15:0] uac_audio_lo;
wire [15:0] uac_audio_ro;
wire signed [15:0] fir_l_pcm;
wire signed [15:0] fir_r_pcm;
wire               fir_l_vld;
wire               fir_r_vld;
wire signed [36:0] fir_l_fifo_unused;
wire signed [36:0] fir_r_fifo_unused;
reg                mic_finished_r_d;
reg                mic_sample_vld;
reg  signed [15:0] fir_l_hold;
reg  signed [15:0] fir_r_hold;
reg                fir_sample_toggle;
reg  [2:0]         fir_tog_sync;
reg  signed [15:0] uac_mic_l_60;
reg  signed [15:0] uac_mic_r_60;

/* Same Clocking Wizard IP as camera USB (lab create_project.tcl). */
pll_50m_60m u_uac_pll (
    .clk_in1  (sys_clk),
    .clk_out1 (clk60mhz_uac),
    .clk_out2 (),
    .clk_out3 (),
    .locked   (uac_pll_locked)
);

/* mic_sample updates data+finished same cycle; delay 1 beat for FIR. */
always @(posedge sys_clk or negedge sys_resetn) begin
    if (!sys_resetn) begin
        mic_finished_r_d <= 1'b0;
        mic_sample_vld   <= 1'b0;
    end else begin
        mic_finished_r_d <= av_mic_finished_right;
        mic_sample_vld   <= mic_finished_r_d;
    end
end

fir_top u_fir_l (
    .sys_clk       (sys_clk),
    .reset_n       (sys_resetn),
    .es1_dlrc      (sys_clk),
    .data_in_vld   (mic_sample_vld),
    .data_in       (av_mic_left),
    .data_out_fifo (fir_l_fifo_unused),
    .data_out_vld  (),
    .pcm_out       (fir_l_pcm),
    .pcm_out_vld   (fir_l_vld)
);

fir_top u_fir_r (
    .sys_clk       (sys_clk),
    .reset_n       (sys_resetn),
    .es1_dlrc      (sys_clk),
    .data_in_vld   (mic_sample_vld),
    .data_in       (av_mic_right),
    .data_out_fifo (fir_r_fifo_unused),
    .data_out_vld  (),
    .pcm_out       (fir_r_pcm),
    .pcm_out_vld   (fir_r_vld)
);

/* Extra UAC gain after FIR (x2) with saturation — x4 was too loud on board. */
function automatic signed [15:0] pcm_gain2;
    input signed [15:0] x;
    reg signed [16:0] g;
    begin
        g = {x[15], x} <<< 1;
        if (g > 17'sd32767)
            pcm_gain2 = 16'sd32767;
        else if (g < -17'sd32768)
            pcm_gain2 = -16'sd32768;
        else
            pcm_gain2 = g[15:0];
    end
endfunction

always @(posedge sys_clk or negedge sys_resetn) begin
    if (!sys_resetn) begin
        fir_l_hold        <= 16'sd0;
        fir_r_hold        <= 16'sd0;
        fir_sample_toggle <= 1'b0;
    end else if (fir_l_vld) begin
        fir_l_hold        <= pcm_gain2(fir_l_pcm);
        fir_r_hold        <= pcm_gain2(fir_r_pcm);
        fir_sample_toggle <= ~fir_sample_toggle;
    end
end

always @(posedge clk60mhz_uac or negedge sys_resetn) begin
    if (!sys_resetn) begin
        fir_tog_sync <= 3'b0;
        uac_mic_l_60 <= 16'sd0;
        uac_mic_r_60 <= 16'sd0;
    end else begin
        fir_tog_sync <= {fir_tog_sync[1:0], fir_sample_toggle};
        if (fir_tog_sync[2] ^ fir_tog_sync[1]) begin
            uac_mic_l_60 <= fir_l_hold;
            uac_mic_r_60 <= fir_r_hold;
        end
    end
end

usb_audio_top #(
    .DEBUG ("FALSE")
) u_usb_audio (
    .rstn          (sys_resetn & uac_pll_locked),
    .clk           (clk60mhz_uac),
    .usb_dp_pull   (usb_dp_pull),
    .usb_dp        (usb_dp),
    .usb_dn        (usb_dn),
    .usb_rstn      (uac_usb_rstn),
    .audio_en      (uac_audio_en),
    .audio_lo      (uac_audio_lo),
    .audio_ro      (uac_audio_ro),
    .audio_li      (uac_mic_l_60),
    .audio_ri      (uac_mic_r_60),
    .debug_en      (),
    .debug_data    (),
    .debug_uart_tx ()
);
`endif

//config
//region
confreg #(.SIMULATION(SIMULATION)) u_confreg (
.aclk ( sys_clk ),
.aresetn ( sys_resetn ),
.cpu_clk ( cpu_clk ),
.cpu_resetn ( cpu_resetn ),

.s_awid (  confreg_awid ),
.s_awaddr (  confreg_awaddr ),
.s_awlen (  confreg_awlen ),
.s_awsize (  confreg_awsize ),
.s_awburst (  confreg_awburst ),
.s_awlock (  confreg_awlock ),
.s_awcache (  confreg_awcache ),
.s_awprot (  confreg_awprot ),
.s_awvalid (  confreg_awvalid ),
.s_wid (confreg_wid ),
.s_wdata (  confreg_wdata ),
.s_wstrb (  confreg_wstrb ),
.s_wlast (  confreg_wlast ),
.s_wvalid (  confreg_wvalid ),
.s_bready (  confreg_bready ),
.s_arid (  confreg_arid ),
.s_araddr (  confreg_araddr ),
.s_arlen (  confreg_arlen ),
.s_arsize (  confreg_arsize ),
.s_arburst (  confreg_arburst ),
.s_arlock (  confreg_arlock ),
.s_arcache (  confreg_arcache ),
.s_arprot (  confreg_arprot ),
.s_arvalid (  confreg_arvalid ),
.s_rready (  confreg_rready ),

.s_awready (  confreg_awready ),
.s_wready (  confreg_wready ),
.s_bid (  confreg_bid ),
.s_bresp (  confreg_bresp ),
.s_bvalid (  confreg_bvalid ),
.s_arready (  confreg_arready ),
.s_rid (  confreg_rid ),
.s_rdata (  confreg_rdata ),
.s_rresp (  confreg_rresp ),
.s_rlast (  confreg_rlast ),
.s_rvalid (  confreg_rvalid ),

.led(leds),
.dpy0(dpy0),
.dpy1(dpy1),
.switch(dip_sw),
.touch_btn(touch_btn),
.dma_finish(dma_finish),
.fft_finish(fft_finish),
.matmul_finish(matmul_irq),
.confreg_int(confreg_int),
.cpu1_resetn(confreg_cpu1_resetn),
.cpu2_resetn(confreg_cpu2_resetn),
.cpu3_resetn(confreg_cpu3_resetn)
); 
//endregion

//dvi
//region
axi_dvi u_axi_dvi (
.s_awvalid ( dvi_awvalid ),
.s_awaddr ( dvi_awaddr ),
.s_awid ( dvi_awid ),
.s_awlen ( dvi_awlen ),
.s_awsize ( dvi_awsize ),
.s_awburst ( dvi_awburst ),
.s_awlock ( dvi_awlock ),
.s_awcache ( dvi_awcache ),
.s_awprot ( dvi_awprot ),
.s_wvalid ( dvi_wvalid ),
.s_wdata ( dvi_wdata ),
.s_wstrb ( dvi_wstrb ),
.s_wlast ( dvi_wlast ),
.s_bready ( dvi_bready ),
.s_arvalid ( dvi_arvalid ),
.s_araddr ( dvi_araddr ),
.s_arid ( dvi_arid ),
.s_arlen ( dvi_arlen ),
.s_arsize ( dvi_arsize ),
.s_arburst ( dvi_arburst ),
.s_arlock ( dvi_arlock ),
.s_arcache ( dvi_arcache ),
.s_arprot ( dvi_arprot ),
.s_rready ( dvi_rready ),
.aclk ( sys_clk ),
.aresetn ( sys_resetn ),

.s_awready ( dvi_awready ),
.s_wready ( dvi_wready ),
.s_bvalid ( dvi_bvalid ),
.s_bid ( dvi_bid ),
.s_bresp ( dvi_bresp ),
.s_arready ( dvi_arready ),
.s_rvalid ( dvi_rvalid ),
.s_rdata ( dvi_rdata ),
.s_rid ( dvi_rid ),
.s_rresp ( dvi_rresp ),
.s_rlast ( dvi_rlast ),
.video_clk ( video_clk ),
.hsync ( video_hsync ),
.vsync ( video_vsync ),
.data_enable ( video_de ),
.video_red ( video_red ),
.video_green ( video_green ),
.video_blue ( video_blue )
);
//endregion

//Multi
test_matmul_axi_slave u_matmul_axi_slave(
.clk ( sys_clk ),
.resetn ( sys_resetn ),

.group_done ( 1'b0 ),
.irq ( matmul_irq ),
.crc_result ( matmul_crc_result ),

.s_axi_awid (  multi_awid ),
.s_axi_awaddr (  multi_awaddr ),
.s_axi_awlen (  multi_awlen ),
.s_axi_awsize (  multi_awsize ),
.s_axi_awburst (  multi_awburst ),
.s_axi_awlock (  multi_awlock ),
.s_axi_awcache (  multi_awcache ),
.s_axi_awprot (  multi_awprot ),
.s_axi_awvalid (  multi_awvalid ),
.s_axi_wid (multi_wid ),
.s_axi_wdata (  multi_wdata ),
.s_axi_wstrb (  multi_wstrb ),
.s_axi_wlast (  multi_wlast ),
.s_axi_wvalid (  multi_wvalid ),
.s_axi_bready (  multi_bready ),
.s_axi_arid (  multi_arid ),
.s_axi_araddr (  multi_araddr ),
.s_axi_arlen (  multi_arlen ),
.s_axi_arsize (  multi_arsize ),
.s_axi_arburst (  multi_arburst ),
.s_axi_arlock (  multi_arlock ),
.s_axi_arcache (  multi_arcache ),
.s_axi_arprot (  multi_arprot ),
.s_axi_arvalid (  multi_arvalid ),
.s_axi_rready (  multi_rready ),
.s_axi_awready (  multi_awready ),
.s_axi_wready (  multi_wready ),
.s_axi_bid (  multi_bid ),
.s_axi_bresp (  multi_bresp ),
.s_axi_bvalid (  multi_bvalid ),
.s_axi_arready (  multi_arready ),
.s_axi_rid (  multi_rid ),
.s_axi_rdata (  multi_rdata ),
.s_axi_rresp (  multi_rresp ),
.s_axi_rlast (  multi_rlast ),
.s_axi_rvalid (  multi_rvalid ),

// master AXI (read-only) — autonomous A/B fetch from ExtRAM via crossbar master1
.m_axi_arid    ( dma_m_arid    ),
.m_axi_araddr  ( dma_m_araddr  ),
.m_axi_arlen   ( dma_m_arlen   ),
.m_axi_arsize  ( dma_m_arsize  ),
.m_axi_arburst ( dma_m_arburst ),
.m_axi_arlock  ( dma_m_arlock  ),
.m_axi_arcache ( dma_m_arcache ),
.m_axi_arprot  ( dma_m_arprot  ),
.m_axi_arvalid ( dma_m_arvalid ),
.m_axi_arready ( dma_m_arready ),
.m_axi_rid     ( dma_m_rid     ),
.m_axi_rdata   ( dma_m_rdata   ),
.m_axi_rresp   ( dma_m_rresp   ),
.m_axi_rlast   ( dma_m_rlast   ),
.m_axi_rvalid  ( dma_m_rvalid  ),
.m_axi_rready  ( dma_m_rready  )
);

matmul_score_uart u_matmul_score_uart (
    .clk      ( sys_clk ),
    .resetn   ( sys_resetn ),
    .all_done ( matmul_irq ),
    .crc_val  ( matmul_crc_result ),
    .txd      ( score_uart_txd ),
    .active   ( score_uart_active )
);

endmodule

