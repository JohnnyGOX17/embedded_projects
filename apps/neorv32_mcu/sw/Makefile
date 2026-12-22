# Builds one program for the SoC in cmod_a7/top.vhd: all sources in $(PROGRAM_DIR), on NEORV32's HAL, startup code and linker
# script. `just neorv32_mcu build <program>` runs it in the output directory.

NEORV32_HOME := $(abspath $(dir $(lastword $(MAKEFILE_LIST)))../../../third_party/neorv32)

RISCV_PREFIX ?= riscv64-unknown-elf-
MARCH := rv32imac_zicsr_zifencei

APP_SRC := $(wildcard $(PROGRAM_DIR)/*.c $(PROGRAM_DIR)/*.cpp $(PROGRAM_DIR)/*.s $(PROGRAM_DIR)/*.S)
APP_INC := -I $(PROGRAM_DIR)
ASM_INC := -I $(PROGRAM_DIR)

# IMEM_SIZE and DMEM_SIZE in top.vhd; heap for malloc, the rest of the RAM is globals and stack
USER_FLAGS := -Wl,--defsym,__neorv32_rom_size=64k,--defsym,__neorv32_ram_size=16k,--defsym,__neorv32_heap_size=4k

include $(NEORV32_HOME)/sw/common/common.mk
