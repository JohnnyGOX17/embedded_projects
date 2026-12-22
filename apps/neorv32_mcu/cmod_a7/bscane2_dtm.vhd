-- RISC-V debug transport module on the FPGA's own JTAG port, in place of the one in NEORV32, which needs four pins and a
-- second adapter. A RISC-V debugger uses two JTAG registers, DTMCS and DMI. Here they are the FPGA TAP's USER3 and USER4,
-- which openocd.cfg tells OpenOCD.
library ieee;
use ieee.std_logic_1164.all;
library unisim;
use unisim.vcomponents.all;

entity bscane2_dtm is
  port (
    clk       : in  std_ulogic;  -- samples TCK: at least 10 times as fast
    -- to the debug module, which always answers in the next cycle, long before the next scan: no busy or error status
    dmi_op    : out std_ulogic_vector(1 downto 0) := "00";
    dmi_addr  : out std_ulogic_vector(6 downto 0);
    dmi_wdata : out std_ulogic_vector(31 downto 0);
    dmi_rdata : in  std_ulogic_vector(31 downto 0);
    dmi_ack   : in  std_ulogic
  );
end entity;

architecture rtl of bscane2_dtm is

  -- debug spec 0.13/1.0: 7 address bits (abits), version 1
  constant dtmcs : std_ulogic_vector(31 downto 0) := x"0000_0071";

  type tap_t is record
    tck, tdi, capture, shift, update, sel_dtmcs, sel_dmi : std_ulogic;
  end record;
  signal tap, meta, now, before : tap_t;
  attribute async_reg : string;
  attribute async_reg of meta, now : signal is "true";

  signal dr    : std_ulogic_vector(40 downto 0);  -- DMI: address, data, op. DTMCS is in the upper 32 bits
  signal rdata : std_ulogic_vector(31 downto 0);

begin

  user3 : BSCANE2
    generic map (JTAG_CHAIN => 3)
    port map (
      SEL => tap.sel_dtmcs, TDO => dr(9),
      CAPTURE => open, DRCK => open, RESET => open, RUNTEST => open, SHIFT => open, TCK => open, TDI => open,
      TMS => open, UPDATE => open
    );
  user4 : BSCANE2
    generic map (JTAG_CHAIN => 4)
    port map (
      SEL => tap.sel_dmi, TDO => dr(0),
      TCK => tap.tck, TDI => tap.tdi, CAPTURE => tap.capture, SHIFT => tap.shift, UPDATE => tap.update,
      DRCK => open, RESET => open, RUNTEST => open, TMS => open
    );

  process (clk)
  begin
    if rising_edge(clk) then
      meta   <= tap;
      now    <= meta;
      before <= now;
      dmi_op <= "00";
      if now.tck = '1' and before.tck = '0' then
        -- the TAP changes state on this edge: `before` is the state it was in
        if before.capture = '1' then
          dr <= dmi_addr & rdata & "00" when before.sel_dmi = '1' else dtmcs & 9x"0";
        elsif before.shift = '1' then
          dr <= before.tdi & dr(40 downto 1);
        elsif before.update = '1' and before.sel_dmi = '1' then
          (dmi_addr, dmi_wdata, dmi_op) <= dr;
        end if;
      end if;
      if dmi_ack = '1' then
        rdata <= dmi_rdata;
      end if;
    end if;
  end process;

end architecture;
