# Quad sentinel + UAC/UVC/FPU/LACC on USB board xc7a200tfbg484-2
# Pins: exact copy of fpga/constraints/soc.xdc (484 board).
# FPU: original APB DEV1 @ 0xbf004000 (APB_FPU_Top) — not moved.
set HERE [file normalize [file dirname [info script]]]
set ROOT [file normalize [file join $HERE ../..]]
set CDUAL [file join $ROOT cloud_dual]
set project_name Fbg484_QuadAV
set project_path [file join $HERE project]
set project_part xc7a200tfbg484-2
set MIF [file join $HERE images axi_ram.mif]
set IP_DIR [file join $HERE ip]

if {![file exists $MIF]} {
  error "Missing $MIF — build quad_multimodal_agent and copy axi_ram.mif (see README)."
}

file delete -force $project_path
file mkdir $IP_DIR
create_project -force $project_name $project_path -part $project_part

add_files -scan_for_includes [file join $CDUAL rtl]
# Drop ThinPad/cloud PLL — generate board PLL below (50 MHz in on R4)
set cloud_pll [get_files -quiet */PLL_2023_2/clk_pll.xci]
if {[llength $cloud_pll] > 0} {
  remove_files $cloud_pll
}
set old_cam_pll [get_files -quiet */pll_50m_60m/pll_50m_60m.xci]
if {[llength $old_cam_pll] > 0} {
  remove_files $old_cam_pll
}

add_files -norecurse [file join $HERE rtl soc_fbg484_top.v]
add_files -norecurse $MIF

# AV peripherals
set AV_RTL [file join $ROOT rtl ip]
add_files -norecurse [file join $AV_RTL audio APB_I2S.v]
add_files -norecurse [file join $AV_RTL audio micsample.v]
set CAM_RTL [file join $AV_RTL audio_proj.srcs sources_1 imports RTL]
set FIR_RTL [file join $AV_RTL audio_proj.srcs sources_1 imports imports FIR]
add_files -norecurse [file join $FIR_RTL fir_base.v]
add_files -norecurse [file join $FIR_RTL fir_top.v]
add_files -norecurse [file join $FIR_RTL tx_fifo.v]
add_files -norecurse [file join $CAM_RTL camera_cnn_tap_overlay.v]
add_files -norecurse [file join $CAM_RTL cmos_capture_data.v]
add_files -norecurse [file join $CAM_RTL i2c_dri.v]
add_files -norecurse [file join $CAM_RTL i2c_ov5640_rgb565_cfg.v]
add_files -norecurse [file join $CAM_RTL ov5640_dri.v]
add_files -norecurse [file join $CAM_RTL fpga_examples fpga_top_usb_camera.v]
add_files -norecurse [file join $CAM_RTL usb_class usb_camera_top.v]
add_files -norecurse [file join $CAM_RTL usb_class usb_audio_top.v]
foreach f [glob -nocomplain [file join $CAM_RTL usbfs_core *.v]] {
  add_files -norecurse $f
}

# Board clk 50 MHz (R4) -> cpu 33 / sys 50
file delete -force [file join $IP_DIR clk_pll]
create_ip -name clk_wiz -vendor xilinx.com -library ip -version 6.0 \
  -module_name clk_pll -dir $IP_DIR
set_property -dict [list \
  CONFIG.PRIM_IN_FREQ {50.000} \
  CONFIG.PRIM_SOURCE {Single_ended_clock_capable_pin} \
  CONFIG.CLKOUT1_USED {true} \
  CONFIG.CLKOUT2_USED {true} \
  CONFIG.CLK_OUT1_PORT {cpu_clk} \
  CONFIG.CLK_OUT2_PORT {sys_clk} \
  CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {33.000} \
  CONFIG.CLKOUT2_REQUESTED_OUT_FREQ {50.000} \
  CONFIG.USE_RESET {true} \
  CONFIG.RESET_TYPE {ACTIVE_LOW} \
  CONFIG.RESET_PORT {resetn} \
  CONFIG.USE_LOCKED {true} \
] [get_ips clk_pll]
generate_target all [get_ips clk_pll]
set ::pll_xci [get_files -quiet */clk_pll.xci]

# USB 60 MHz for UAC + UVC camera core
file delete -force [file join $IP_DIR pll_50m_60m]
create_ip -name clk_wiz -vendor xilinx.com -library ip -version 6.0 \
  -module_name pll_50m_60m -dir $IP_DIR
set_property -dict [list \
  CONFIG.PRIM_IN_FREQ {50.000} \
  CONFIG.PRIM_SOURCE {Single_ended_clock_capable_pin} \
  CONFIG.CLKOUT1_USED {true} \
  CONFIG.CLKOUT2_USED {true} \
  CONFIG.CLKOUT3_USED {true} \
  CONFIG.CLK_OUT1_PORT {clk_out1} \
  CONFIG.CLK_OUT2_PORT {clk_out2} \
  CONFIG.CLK_OUT3_PORT {clk_out3} \
  CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {60.000} \
  CONFIG.CLKOUT2_REQUESTED_OUT_FREQ {200.000} \
  CONFIG.CLKOUT3_REQUESTED_OUT_FREQ {50.000} \
  CONFIG.USE_RESET {false} \
  CONFIG.USE_LOCKED {true} \
] [get_ips pll_50m_60m]
generate_target all [get_ips pll_50m_60m]

set bad_files [get_files -quiet *.dcp]
if {[llength $bad_files] > 0} {
  catch {remove_files $bad_files}
}

add_files -fileset constrs_1 [file join $HERE constraints soc.xdc]

# LAB_A7_BRAM = on-chip program BRAM; FBG484_UART = split uart_rxd/txd like root 484 SoC
set_property verilog_define [list LAB_A7_BRAM FBG484_UART AV_DEMO SRAM_Init_File=\"axi_ram.mif\"] [current_fileset]
set_property include_dirs [list \
  [file join $CDUAL rtl/ip/open-la500] \
  [file join $CDUAL rtl/ip/CNN_Accel-master] \
  [file join $CAM_RTL] \
] [current_fileset]
set_property top soc_fbg484_top [current_fileset]

file copy -force $MIF [file join $project_path axi_ram.mif]

puts "INFO: project=$project_name part=$project_part top=soc_fbg484_top"
puts "INFO: pins=IDENTICAL to fpga/constraints/soc.xdc  FPU=APB@0xbf004000  FBG484_UART=1"
