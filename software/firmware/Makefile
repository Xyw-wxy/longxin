TARGET = quad_multimodal_agent

SIM_SENSORS ?= 1
USE_LACC_CNN ?= 1
SIMU ?= 1
FORCE_VISION_ALARM ?= 0

C_SRCS := \
	../coremark/sim_uart_write.c \
	main.c \
	../multimodal_agent/vision_cnn.c \
	../multimodal_agent/sentinel_ui.c \

ifeq ($(USE_LACC_CNN),1)
C_SRCS += ../lenet/AccelConvFuncs.c
CLOUD_FAST_CNN ?= 0
else
C_SRCS += ../lenet/ConvFuncs.c
CLOUD_FAST_CNN ?= 1
endif

CFLAGS := -O3 -fno-common
CFLAGS += -DSIMU=$(SIMU) -DSIM_SENSORS=$(SIM_SENSORS)
CFLAGS += -DUSE_LACC_CNN=$(USE_LACC_CNN)
CFLAGS += -DCLOUD_FAST_CNN=$(CLOUD_FAST_CNN)
CFLAGS += -DFORCE_VISION_ALARM=$(FORCE_VISION_ALARM)
CFLAGS += -DDISABLE_BOOT_IRQ=1
# Board UI (DVI+7seg+LED): make BOARD_UI=1 SIMU=0
BOARD_UI ?= 0
CFLAGS += -DBOARD_UI=$(BOARD_UI)
CFLAGS += -I../multimodal_agent -I../lenet
CFLAGS += -g

OBJDIR = obj
COMMON_DIR = ../../bsp
GCC_DIR=../../../toolchains/loongson-gnu-toolchain-8.3-x86_64-loongarch32r-linux-gnusf-v2.0
PICOLIBC_DIR=../../../toolchains/picolibc
include ../../bsp/common.mk

LDFLAGS := $(filter-out -lsemihost,$(LDFLAGS))
