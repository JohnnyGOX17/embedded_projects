# ADI's RTL doesn't mark its synchronizers (their IP packaging does): keep each chain's flip-flops together, and out of
# shift-register LUTs. The names are those of the synchronizers in library/{common,util_cdc,axi_ad9361,axi_dmac,axi_tdd}.
set_property ASYNC_REG TRUE [get_cells -hier -regexp {.*(cdc_sync_stage[12]|reset_sync(_in)?|reset_async|rst_async_d\d|rst_sync|up_count_running_m\d|d_count_run_m\d|up_d_count|up_xfer_state(_m\d)?|d_xfer_state(_m\d)?|up_xfer_toggle_m\d|d_xfer_toggle_m\d|enable_up(_m\d)?|txnrx_up(_m\d)?|tdd_sync_[dm]\d)_reg.*}]
