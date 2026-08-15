`timescale 1ns / 1ps
/*
 * fbg484 USB board wrapper around cloud_dual quad SoC.
 * Pin names / packages match fpga/constraints/soc.xdc (xc7a200tfbg484-2).
 *
 * FPU stays on APB DEV1 @ 0xbf004000 (same as original APB_FPU_Top).
 * AV_DEMO: I2S mic + UAC + UVC/OV5640 + camera tap APB.
 * Program memory: on-chip BRAM (LAB_A7_BRAM) — no ThinPad BaseRAM on this board.
 */
module soc_fbg484_top (
    input           clk,
    input           reset,          // board U7: 1=run, 0=reset (active-low sense)
    output          led,
    /* UAC */
    output          usb_dp_pull,
    inout           usb_dp,
    inout           usb_dn,
    /* speaker I2S (DAC) — present on 484 XDC; driven idle until DAC path ported */
    output          audio_bclk,
    output          audio_lrclk,
    output          audio_data,
    /* UVC + OV5640 */
    output          cam_usb_dp_pull,
    inout           cam_usb_dp,
    inout           cam_usb_dn,
    output          uart_tx,
    input           cam_pclk,
    input           cam_vsync,
    input           cam_href,
    input  [7:0]    cam_data,
    output          cam_rst_n,
    output          cam_pwdn,
    output          cam_scl,
    inout           cam_sda,
    output          cam_led,
    input           cam_button,
    /* mic I2S */
    output          mic_clk,
    output          mic_ws,
    input           mic_so,
    /* USB-UART bridge */
    input           uart_rxd,
    output          uart_txd
);

wire [15:0] leds;
wire [7:0]  dpy0, dpy1;
wire [2:0]  video_red, video_green;
wire [1:0]  video_blue;
wire        video_hsync, video_vsync, video_clk, video_de;

wire [31:0] base_ram_data, ext_ram_data;
wire [19:0] base_ram_addr, ext_ram_addr;
wire [3:0]  base_ram_be_n, ext_ram_be_n;
wire        base_ram_ce_n, base_ram_oe_n, base_ram_we_n;
wire        ext_ram_ce_n, ext_ram_oe_n, ext_ram_we_n;

wire        UART_RX;
wire        UART_TX;
/* Board RX drives SoC RX pad; SoC TX drives board TX (FBG484_UART). */
assign UART_RX = uart_rxd;
assign uart_txd = UART_TX;

/* Board reset pin is active-low sense; cloud_dual soc_top.reset is active-high. */
soc_top #(
    .SIMULATION(1'b0)
) u_soc (
    .clk         (clk),
    .reset       (~reset),
    .video_red   (video_red),
    .video_green (video_green),
    .video_blue  (video_blue),
    .video_hsync (video_hsync),
    .video_vsync (video_vsync),
    .video_clk   (video_clk),
    .video_de    (video_de),
    .touch_btn   (4'b0),
    .dip_sw      (32'h0),
    .leds        (leds),
    .dpy0        (dpy0),
    .dpy1        (dpy1),
    .base_ram_data (base_ram_data),
    .base_ram_addr (base_ram_addr),
    .base_ram_be_n (base_ram_be_n),
    .base_ram_ce_n (base_ram_ce_n),
    .base_ram_oe_n (base_ram_oe_n),
    .base_ram_we_n (base_ram_we_n),
    .ext_ram_data  (ext_ram_data),
    .ext_ram_addr  (ext_ram_addr),
    .ext_ram_be_n  (ext_ram_be_n),
    .ext_ram_ce_n  (ext_ram_ce_n),
    .ext_ram_oe_n  (ext_ram_oe_n),
    .ext_ram_we_n  (ext_ram_we_n),
    .UART_RX     (UART_RX),
    .UART_TX     (UART_TX),
    .mic_clk     (mic_clk),
    .mic_ws      (mic_ws),
    .mic_so      (mic_so),
    .usb_dp_pull (usb_dp_pull),
    .usb_dp      (usb_dp),
    .usb_dn      (usb_dn),
    .cam_usb_dp_pull (cam_usb_dp_pull),
    .cam_usb_dp  (cam_usb_dp),
    .cam_usb_dn  (cam_usb_dn),
    .cam_uart_tx (uart_tx),
    .cam_pclk    (cam_pclk),
    .cam_vsync   (cam_vsync),
    .cam_href    (cam_href),
    .cam_data    (cam_data),
    .cam_rst_n   (cam_rst_n),
    .cam_pwdn    (cam_pwdn),
    .cam_scl     (cam_scl),
    .cam_sda     (cam_sda),
    .cam_led     (cam_led),
    .cam_button  (cam_button)
);

assign led = leds[0];
assign audio_bclk  = 1'b0;
assign audio_lrclk = 1'b0;
assign audio_data  = 1'b0;

endmodule
