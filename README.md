# quad-core OpenLA500 SoC RTL

CICC1000266 四核 OpenLA500 多模态音视频 SoC。

## 目录

- `rtl/`：四核 SoC（`soc_top.v`、OpenLA500、AXI CrossBar、APB 外设、LACC CNN）
- `fpga/board/`：板级顶层、约束与时钟 IP
- `software/firmware/`：四核裸机固件（`main.c`、`vision_cnn.c`）
- `software/bsp/`：启动与核间映射（`start.S`、`quad_core_map.h`）
- `software/host/`：上位机 `sentinel_viewer.py`

LACC 只例化在 CPU2。UART / I2S / 相机挂在同一座 AXI→APB 桥上。
板端判决，主机只观测。

