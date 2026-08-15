# longxin

CICC1000266 四核 OpenLA500 多模态音视频 SoC RTL。

## 目录

- `rtl/`：四核 SoC（`soc_top.v`、OpenLA500、AXI CrossBar、APB 外设、LACC CNN）
- `fpga/fbg484_quad_av/`：Artix-7 `xc7a200tfbg484-2` 板级顶层、约束与时钟 IP

LACC 只例化在 CPU2。UART / I2S / 相机挂在同一座 AXI→APB 桥上。

不含 Vivado `project/` 工程目录和比特流。
