// Join two AXI buses, all signals, from the source (manager side) to the destination. Each side is
// a prefix, separator included, so either can be an interface or a set of flat ports:
//
//     `AXIS_ASSIGN(bus., s_axis_)    // flat subordinate ports -> interface
//     `AXIS_ASSIGN(m_axis_, bus.)    // interface -> flat manager ports
//     `AXIS_ASSIGN(b., a.)           // interface -> interface
//
// Both sides must have the same widths. Inside a design, prefer passing the interface itself.
`ifndef AXI_ASSIGN_SVH
`define AXI_ASSIGN_SVH

`define AXIS_ASSIGN(dst, src) \
    assign dst``tdata = src``tdata; \
    assign dst``tkeep = src``tkeep; \
    assign dst``tlast = src``tlast; \
    assign dst``tid = src``tid; \
    assign dst``tdest = src``tdest; \
    assign dst``tuser = src``tuser; \
    assign dst``tvalid = src``tvalid; \
    assign src``tready = dst``tready;

`define AXIL_ASSIGN(dst, src) \
    assign dst``awaddr = src``awaddr; \
    assign dst``awprot = src``awprot; \
    assign dst``awvalid = src``awvalid; \
    assign dst``wdata = src``wdata; \
    assign dst``wstrb = src``wstrb; \
    assign dst``wvalid = src``wvalid; \
    assign dst``bready = src``bready; \
    assign dst``araddr = src``araddr; \
    assign dst``arprot = src``arprot; \
    assign dst``arvalid = src``arvalid; \
    assign dst``rready = src``rready; \
    assign src``awready = dst``awready; \
    assign src``wready = dst``wready; \
    assign src``bresp = dst``bresp; \
    assign src``bvalid = dst``bvalid; \
    assign src``arready = dst``arready; \
    assign src``rdata = dst``rdata; \
    assign src``rresp = dst``rresp; \
    assign src``rvalid = dst``rvalid;

`define AXI4_ASSIGN(dst, src) \
    assign dst``awid = src``awid; \
    assign dst``awaddr = src``awaddr; \
    assign dst``awlen = src``awlen; \
    assign dst``awsize = src``awsize; \
    assign dst``awburst = src``awburst; \
    assign dst``awlock = src``awlock; \
    assign dst``awcache = src``awcache; \
    assign dst``awprot = src``awprot; \
    assign dst``awqos = src``awqos; \
    assign dst``awregion = src``awregion; \
    assign dst``awuser = src``awuser; \
    assign dst``awvalid = src``awvalid; \
    assign dst``wdata = src``wdata; \
    assign dst``wstrb = src``wstrb; \
    assign dst``wlast = src``wlast; \
    assign dst``wuser = src``wuser; \
    assign dst``wvalid = src``wvalid; \
    assign dst``bready = src``bready; \
    assign dst``arid = src``arid; \
    assign dst``araddr = src``araddr; \
    assign dst``arlen = src``arlen; \
    assign dst``arsize = src``arsize; \
    assign dst``arburst = src``arburst; \
    assign dst``arlock = src``arlock; \
    assign dst``arcache = src``arcache; \
    assign dst``arprot = src``arprot; \
    assign dst``arqos = src``arqos; \
    assign dst``arregion = src``arregion; \
    assign dst``aruser = src``aruser; \
    assign dst``arvalid = src``arvalid; \
    assign dst``rready = src``rready; \
    assign src``awready = dst``awready; \
    assign src``wready = dst``wready; \
    assign src``bid = dst``bid; \
    assign src``bresp = dst``bresp; \
    assign src``buser = dst``buser; \
    assign src``bvalid = dst``bvalid; \
    assign src``arready = dst``arready; \
    assign src``rid = dst``rid; \
    assign src``rdata = dst``rdata; \
    assign src``rresp = dst``rresp; \
    assign src``rlast = dst``rlast; \
    assign src``ruser = dst``ruser; \
    assign src``rvalid = dst``rvalid;

// Port connections from an axil_if to a module with flat AXI4-Lite subordinate ports, such as
// vendor IP: `AXIL_PORTS(s_axi, bus, 9) gives .s_axi_awaddr(bus.awaddr[8:0]), .s_axi_awvalid(...
// AxPROT is left out, since many cores have no such port.
`define AXIL_PORTS(pfx, bus, addr_w) \
    .pfx``_awaddr(bus.awaddr[(addr_w)-1:0]), \
    .pfx``_awvalid(bus.awvalid), \
    .pfx``_awready(bus.awready), \
    .pfx``_wdata(bus.wdata), \
    .pfx``_wstrb(bus.wstrb), \
    .pfx``_wvalid(bus.wvalid), \
    .pfx``_wready(bus.wready), \
    .pfx``_bresp(bus.bresp), \
    .pfx``_bvalid(bus.bvalid), \
    .pfx``_bready(bus.bready), \
    .pfx``_araddr(bus.araddr[(addr_w)-1:0]), \
    .pfx``_arvalid(bus.arvalid), \
    .pfx``_arready(bus.arready), \
    .pfx``_rdata(bus.rdata), \
    .pfx``_rresp(bus.rresp), \
    .pfx``_rvalid(bus.rvalid), \
    .pfx``_rready(bus.rready)

`endif
