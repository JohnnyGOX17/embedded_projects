# The CPU's registers in LUTs. A block RAM takes 2.5 ns to put out its data, at the start of the slowest path: from the
# registers through the ALU and back
set_property RAM_STYLE DISTRIBUTED [get_cells -hierarchical *regfile_reg*]
