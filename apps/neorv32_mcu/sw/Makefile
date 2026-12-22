# Builds one program for the SoC in cmod_a7/top.vhd: all sources in $(PROGRAM_DIR), on NEORV32's HAL, startup code and linker
# script. `just neorv32_mcu build <program>` runs it in the output directory.

NEORV32_HOME := $(abspath $(dir $(lastword $(MAKEFILE_LIST)))../../../third_party/neorv32)

RISCV_PREFIX ?= riscv64-unknown-elf-
MARCH := rv32imac_zicsr_zifencei

LIB := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))/lib
APP_SRC := $(LIB)/flash.c $(wildcard $(PROGRAM_DIR)/*.c $(PROGRAM_DIR)/*.cpp $(PROGRAM_DIR)/*.s $(PROGRAM_DIR)/*.S)
APP_INC := -I $(PROGRAM_DIR) -I $(LIB)
ASM_INC := -I $(PROGRAM_DIR)

# Where the program goes: imem or sram, and its variables, heap and stack: dmem or sram. Set them in the environment, or in
# the program's own config.mk
CODE ?= imem
DATA ?= dmem
-include $(PROGRAM_DIR)/config.mk

# base, size and heap: IMEM_SIZE and DMEM_SIZE in top.vhd, and half of the SRAM each
code-imem := 0x00000000 64k
code-sram := 0x90000000 256k
data-dmem := 0x80000000 16k 4k
data-sram := 0x90040000 256k 192k
code := $(or $(code-$(CODE)),$(error CODE must be imem or sram))
data := $(or $(data-$(DATA)),$(error DATA must be dmem or sram))
USER_FLAGS := -Wl,--defsym,__neorv32_rom_base=$(word 1,$(code)),--defsym,__neorv32_rom_size=$(word 2,$(code))
USER_FLAGS += -Wl,--defsym,__neorv32_ram_base=$(word 1,$(data)),--defsym,__neorv32_ram_size=$(word 2,$(data))
USER_FLAGS += -Wl,--defsym,__neorv32_heap_size=$(word 3,$(data))

include $(NEORV32_HOME)/sw/common/common.mk

$(APP_ELF): FORCE  # link again each time: CODE or DATA may have changed
.PHONY: FORCE
