# ADI's projects/pluto/Makefile, built out of tree: `just pluto build base` runs make in
# build/pluto/base/ (sources symlinked there) with ADI_HDL_DIR pointing at the pinned ADI hdl.
PROJECT_NAME := pluto

ifndef ADI_HDL_DIR
$(error ADI_HDL_DIR is not set; run through `just pluto build <design>`)
endif

M_DEPS += $(ADI_HDL_DIR)/projects/common/xilinx/adi_fir_filter_constr.xdc
M_DEPS += $(ADI_HDL_DIR)/projects/common/xilinx/adi_fir_filter_bd.tcl
M_DEPS += $(ADI_HDL_DIR)/library/util_cdc/sync_bits.v
M_DEPS += $(ADI_HDL_DIR)/library/common/util_pulse_gen.v
M_DEPS += $(ADI_HDL_DIR)/library/common/ad_iobuf.v
M_DEPS += $(ADI_HDL_DIR)/library/common/ad_bus_mux.v
M_DEPS += $(ADI_HDL_DIR)/library/axi_tdd/scripts/axi_tdd.tcl
M_DEPS += $(ADI_HDL_DIR)/library/axi_ad9361/axi_ad9361_delay.tcl
M_DEPS += $(ADI_HDL_DIR)/projects/pluto/system_bd.tcl
M_DEPS += $(ADI_HDL_DIR)/projects/pluto/system_top.v
M_DEPS += $(ADI_HDL_DIR)/projects/pluto/system_constr.xdc

LIB_DEPS += axi_ad9361
LIB_DEPS += axi_dmac
LIB_DEPS += axi_tdd
LIB_DEPS += util_pack/util_cpack2
LIB_DEPS += util_pack/util_upack2

include $(ADI_HDL_DIR)/projects/scripts/project-xilinx.mk
