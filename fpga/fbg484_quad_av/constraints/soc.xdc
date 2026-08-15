# Clock / IO for Loongson Artix-7 xc7a200tfbg484-2
create_clock -period 20.000 -name clk [get_ports clk]

#---------------------- system ---------------------------
set_property -dict {PACKAGE_PIN R4 IOSTANDARD LVCMOS15} [get_ports clk]
set_property -dict {PACKAGE_PIN U7 IOSTANDARD LVCMOS15} [get_ports reset]

#---------------------- USB UART ---------------------------
set_property -dict {PACKAGE_PIN E14 IOSTANDARD LVCMOS33} [get_ports uart_rxd]
set_property -dict {PACKAGE_PIN D17 IOSTANDARD LVCMOS33} [get_ports uart_txd]

# ========== audio constraints ==========
set_property IOSTANDARD LVCMOS33 [get_ports audio_bclk]
set_property IOSTANDARD LVCMOS33 [get_ports audio_data]
set_property IOSTANDARD LVCMOS33 [get_ports audio_lrclk]
set_property IOSTANDARD LVCMOS15 [get_ports led]
set_property IOSTANDARD LVCMOS33 [get_ports usb_dp]
set_property IOSTANDARD LVCMOS33 [get_ports usb_dn]
set_property IOSTANDARD LVCMOS33 [get_ports usb_dp_pull]
set_property IOSTANDARD LVCMOS33 [get_ports mic_clk]
set_property IOSTANDARD LVCMOS33 [get_ports mic_so]
set_property IOSTANDARD LVCMOS33 [get_ports mic_ws]

set_property PACKAGE_PIN C18 [get_ports audio_bclk]
set_property PACKAGE_PIN D20 [get_ports audio_data]
set_property PACKAGE_PIN C19 [get_ports audio_lrclk]
set_property PACKAGE_PIN V9 [get_ports led]
set_property PACKAGE_PIN D14 [get_ports usb_dn]
set_property PACKAGE_PIN D15 [get_ports usb_dp]
set_property PACKAGE_PIN A21 [get_ports usb_dp_pull]
set_property PACKAGE_PIN U16 [get_ports mic_clk]
set_property PACKAGE_PIN T16 [get_ports mic_so]
set_property PACKAGE_PIN T15 [get_ports mic_ws]

# ========== camera constraints ==========
set_property PACKAGE_PIN T6 [get_ports cam_button]
set_property IOSTANDARD LVCMOS15 [get_ports cam_button]

set_property PACKAGE_PIN W7 [get_ports cam_led]
set_property IOSTANDARD LVCMOS15 [get_ports cam_led]

# camera USB
set_property PACKAGE_PIN C22 [get_ports cam_usb_dp]
set_property IOSTANDARD LVCMOS33 [get_ports cam_usb_dp]
set_property PACKAGE_PIN D16 [get_ports cam_usb_dn]
set_property IOSTANDARD LVCMOS33 [get_ports cam_usb_dn]
set_property PACKAGE_PIN C20 [get_ports cam_usb_dp_pull]
set_property IOSTANDARD LVCMOS33 [get_ports cam_usb_dp_pull]

set_property PACKAGE_PIN B20 [get_ports uart_tx]
set_property IOSTANDARD LVCMOS33 [get_ports uart_tx]

# OV5640
create_clock -period 40.000 -name cmos_pclk [get_ports cam_pclk]
set_property CLOCK_DEDICATED_ROUTE FALSE [get_nets cam_pclk_IBUF]
set_property -dict {PACKAGE_PIN U18 IOSTANDARD LVCMOS33} [get_ports cam_pclk]
set_property -dict {PACKAGE_PIN N17 IOSTANDARD LVCMOS33} [get_ports cam_rst_n]
set_property -dict {PACKAGE_PIN AB18 IOSTANDARD LVCMOS33} [get_ports cam_pwdn]
set_property -dict {PACKAGE_PIN P17 IOSTANDARD LVCMOS33 IOB TRUE} [get_ports {cam_data[0]}]
set_property -dict {PACKAGE_PIN P15 IOSTANDARD LVCMOS33 IOB TRUE} [get_ports {cam_data[1]}]
set_property -dict {PACKAGE_PIN R16 IOSTANDARD LVCMOS33 IOB TRUE} [get_ports {cam_data[2]}]
set_property -dict {PACKAGE_PIN R17 IOSTANDARD LVCMOS33 IOB TRUE} [get_ports {cam_data[3]}]
set_property -dict {PACKAGE_PIN P16 IOSTANDARD LVCMOS33 IOB TRUE} [get_ports {cam_data[4]}]
set_property -dict {PACKAGE_PIN V17 IOSTANDARD LVCMOS33 IOB TRUE} [get_ports {cam_data[5]}]
set_property -dict {PACKAGE_PIN W17 IOSTANDARD LVCMOS33 IOB TRUE} [get_ports {cam_data[6]}]
set_property -dict {PACKAGE_PIN U17 IOSTANDARD LVCMOS33 IOB TRUE} [get_ports {cam_data[7]}]
set_property -dict {PACKAGE_PIN P14 IOSTANDARD LVCMOS33} [get_ports cam_vsync]
set_property -dict {PACKAGE_PIN N14 IOSTANDARD LVCMOS33} [get_ports cam_href]
set_property -dict {PACKAGE_PIN N13 IOSTANDARD LVCMOS33 PULLUP true} [get_ports cam_scl]
set_property -dict {PACKAGE_PIN R14 IOSTANDARD LVCMOS33 PULLUP true} [get_ports cam_sda]
