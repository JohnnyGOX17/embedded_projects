-- NEORV32 microcontroller on the CMOD A7: an RV32IMAC CPU at 120 MHz with 64 KB of program memory, 16 KB of RAM and
-- the usual peripherals. The boot ROM loads programs over the USB UART. The board adds 512 KB of SRAM, a 4 MB flash and
-- the FPGA's XADC.
-- VHDL, unlike our other designs, because neorv32_top has record-typed ports that SystemVerilog can't connect.
library ieee;
use ieee.std_logic_1164.all;
library unisim;
use unisim.vcomponents.all;
library neorv32;

entity top is
  port (
    -- on the board: boards/cmod_a7/cmod_a7.xdc
    sysclk                 : in    std_logic;                      -- 12 MHz
    btn                    : in    std_logic_vector(1 downto 0);   -- BTN0 resets, BTN1 is GPIO 16
    led                    : out   std_logic_vector(1 downto 0);   -- GPIO 0 and 15
    led0_r, led0_g, led0_b : out   std_logic;                      -- PWM 0-2
    uart_rxd_out           : out   std_logic;                      -- UART0, named from the host's view
    uart_txd_in            : in    std_logic;
    sram_a                 : out   std_logic_vector(18 downto 0);
    sram_dq                : inout std_logic_vector(7 downto 0);
    sram_oe_n, sram_we_n, sram_ce_n : out std_logic;
    qspi_cs, qspi_sck      : out   std_logic;
    qspi_dq                : inout std_logic_vector(3 downto 0);
    xa_p, xa_n             : in    std_logic_vector(1 downto 0);   -- DIP pins 15 and 16
    -- on the header: pins.xdc
    gpio                   : inout std_logic_vector(14 downto 1);  -- GPIO n is DIP pin n
    uart1_txd              : out   std_logic;
    uart1_rxd              : in    std_logic;
    twi_sda, twi_scl       : inout std_logic;
    spi_sck, spi_mosi      : out   std_logic;
    spi_miso               : in    std_logic;
    spi_csn                : out   std_logic_vector(1 downto 0);
    pwm                    : out   std_logic_vector(6 downto 3)    -- PWM 3-6
  );
end entity;

architecture rtl of top is

  signal clk_mmcm, clk_fb, clk, locked, rstn : std_logic;
  signal gpio_in, gpio_out, gpio_dir, pwm_out : std_ulogic_vector(31 downto 0);
  signal sda_out, scl_out : std_ulogic;
  signal csn : std_ulogic_vector(7 downto 0);
  signal dmi_op : std_ulogic_vector(1 downto 0);
  signal dmi_addr : std_ulogic_vector(6 downto 0);
  signal dmi_wdata, dmi_rdata : std_ulogic_vector(31 downto 0);
  signal dmi_ack : std_ulogic;
  signal adr, wdat, rdat, sram_rdat, sysid_rdat : std_ulogic_vector(31 downto 0);
  signal sel : std_ulogic_vector(3 downto 0);
  signal stb, we, ack, sram_stb, sram_ack, xadc_stb, xadc_ack, sysid_stb, sysid_ack, rst : std_ulogic;
  signal sram_dq_o : std_ulogic_vector(7 downto 0);
  signal sram_dq_oe : std_ulogic;
  signal xadc_rdat, vauxp, vauxn : std_logic_vector(15 downto 0);
  signal sck, mosi, miso : std_ulogic;
  signal smc_en, smc_sck, smc_mosi : std_ulogic;
  signal smc_csn : std_ulogic_vector(1 downto 0);

  component async_sram is
    generic (ADDR_W : integer := 19);
    port (
      clk, rst, wb_stb, wb_we : in std_ulogic;
      wb_adr   : in  std_ulogic_vector(ADDR_W-1 downto 0);
      wb_sel   : in  std_ulogic_vector(3 downto 0);
      wb_dat_w : in  std_ulogic_vector(31 downto 0);
      wb_dat_r : out std_ulogic_vector(31 downto 0);
      wb_ack   : out std_ulogic;
      sram_a     : out std_ulogic_vector(ADDR_W-1 downto 0);
      sram_dq_o  : out std_ulogic_vector(7 downto 0);
      sram_dq_oe : out std_ulogic;
      sram_dq_i  : in  std_ulogic_vector(7 downto 0);
      sram_oe_n, sram_we_n : out std_ulogic
    );
  end component;

  component xbus_sysid is
    port (
      clk, rst, stb, we : in std_ulogic;
      adr   : in  std_ulogic_vector(31 downto 0);
      dat_r : out std_ulogic_vector(31 downto 0);
      ack   : out std_ulogic
    );
  end component;

begin

  -- 12 MHz * 60 = 720 MHz VCO, / 6 = 120 MHz. Also change CLOCK_FREQUENCY below, INIT_42 of the XADC, sram.xdc and, in
  -- the Rust programs, Cargo.toml
  mmcm : MMCME2_BASE
    generic map (CLKIN1_PERIOD => 83.333, CLKFBOUT_MULT_F => 60.0, CLKOUT0_DIVIDE_F => 6.0)
    port map (
      CLKIN1 => sysclk, CLKFBIN => clk_fb, CLKFBOUT => clk_fb, CLKOUT0 => clk_mmcm, LOCKED => locked,
      RST => '0', PWRDWN => '0'
    );
  clk_buf : BUFG port map (I => clk_mmcm, O => clk);

  rstn <= locked and not btn(0);  -- synchronized to clk inside neorv32_top

  mcu : entity neorv32.neorv32_top
    generic map (
      CLOCK_FREQUENCY   => 120_000_000,
      BOOT_MODE_SELECT  => 0,          -- UART bootloader in ROM
      -- CPU: RV32IMAC_Zicntr. MARCH in sw/Makefile must match
      RISCV_ISA_C       => true,
      RISCV_ISA_M       => true,
      RISCV_ISA_Zaamo   => true,
      RISCV_ISA_Zalrsc  => true,
      RISCV_ISA_Zicntr  => true,
      CPU_FAST_MUL_EN   => true,
      CPU_FAST_SHIFT_EN => true,
      OCD_EN            => true,       -- debugger, over the FPGA's JTAG: bscane2_dtm
      OCD_EXT_DTM       => true,
      OCD_NUM_HW_TRIGGERS => 4,        -- breakpoints without changing memory, and watchpoints
      -- memories, in block RAM: 20 of the 15T's 25 RAMB36. The sizes in sw/Makefile must match
      IMEM_EN           => true,
      IMEM_SIZE         => 64*1024,
      DMEM_EN           => true,
      DMEM_SIZE         => 16*1024,
      XBUS_EN           => true,       -- SRAM, XADC and system ID, below
      SMC_EN            => true,       -- the flash, to read at 0xE000_0000
      -- 8 KB instruction cache: programs in the SRAM run at full speed. A data cache slows the on-chip RAM down more than
      -- it helps the SRAM
      ICACHE_EN         => true,
      ICACHE_NUM_BLOCKS => 256,
      CACHE_BLOCK_SIZE  => 32,
      CACHE_BURSTS_EN   => false,      -- async_sram has none
      -- peripherals
      IO_GPIO_NUM       => 17,
      IO_GPIO_DIR_EN    => true,
      IO_CLINT_EN       => true,
      IO_UART0_EN       => true,
      IO_UART0_RX_FIFO  => 64,         -- input that arrives while a program is busy
      IO_UART1_EN       => true,
      IO_SPI_EN         => true,
      IO_TWI_EN         => true,
      IO_PWM_NUM        => 7,
      IO_WDT_EN         => true,
      IO_TRNG_EN        => true,
      IO_GPTMR_NUM      => 1
    )
    port map (
      clk_i       => clk,
      rstn_i      => rstn,
      dmi_req_op_i   => dmi_op,
      dmi_req_addr_i => dmi_addr,
      dmi_req_data_i => dmi_wdata,
      dmi_rsp_data_o => dmi_rdata,
      dmi_rsp_ack_o  => dmi_ack,
      gpio_dir_o  => gpio_dir,
      gpio_o      => gpio_out,
      gpio_i      => gpio_in,
      uart0_txd_o => uart_rxd_out,
      uart0_rxd_i => uart_txd_in,
      uart1_txd_o => uart1_txd,
      uart1_rxd_i => uart1_rxd,
      spi_clk_o   => sck,
      spi_dat_o   => mosi,
      spi_dat_i   => miso,
      spi_csn_o   => csn,
      smc_ioen_o  => smc_en,
      smc_sck_o   => smc_sck,
      smc_csn_o   => smc_csn,
      smc_sdo_o   => smc_mosi,
      smc_sdi_i   => qspi_dq(1),
      xbus_adr_o  => adr,
      xbus_dat_o  => wdat,
      xbus_we_o   => we,
      xbus_sel_o  => sel,
      xbus_stb_o  => stb,
      xbus_dat_i  => rdat,
      xbus_ack_i  => ack,
      twi_sda_i   => twi_sda,
      twi_sda_o   => sda_out,
      twi_scl_i   => twi_scl,
      twi_scl_o   => scl_out,
      pwm_o       => pwm_out
    );

  dtm : entity work.bscane2_dtm
    port map (
      clk => clk, dmi_op => dmi_op, dmi_addr => dmi_addr, dmi_wdata => dmi_wdata, dmi_rdata => dmi_rdata, dmi_ack => dmi_ack
    );

  -- external bus. An address with nothing behind it times out as a bus error
  sram_stb  <= stb when adr(31 downto 19) = x"900" & '0' else '0';
  xadc_stb  <= stb when adr(31 downto 9) = x"F0000" & "000" else '0';
  sysid_stb <= stb when adr(31 downto 16) = x"F001" else '0';
  ack       <= sram_ack or xadc_ack or sysid_ack;
  rdat      <= x"0000" & xadc_rdat when xadc_ack = '1' else sysid_rdat when sysid_ack = '1' else sram_rdat;

  rst  <= not locked;
  sram : async_sram
    port map (
      clk => clk, rst => rst, wb_stb => sram_stb, wb_we => we, wb_adr => adr(18 downto 0), wb_sel => sel,
      wb_dat_w => wdat, wb_dat_r => sram_rdat, wb_ack => sram_ack, sram_a => sram_a, sram_dq_o => sram_dq_o,
      sram_dq_oe => sram_dq_oe, sram_dq_i => sram_dq, sram_oe_n => sram_oe_n, sram_we_n => sram_we_n
    );
  sram_dq   <= sram_dq_o when sram_dq_oe = '1' else (others => 'Z');
  sram_ce_n <= '0';

  sysid : xbus_sysid
    port map (clk => clk, rst => rst, stb => sysid_stb, we => we, adr => adr, dat_r => sysid_rdat, ack => sysid_ack);

  -- XADC, its registers (UG480) at 0xF000_0000 + 4 * address. It keeps converting: temperature, VCCINT, VCCAUX, both pins
  vauxp <= (4 => xa_p(0), 12 => xa_p(1), others => '0');
  vauxn <= (4 => xa_n(0), 12 => xa_n(1), others => '0');
  adc : XADC
    generic map (
      INIT_40 => x"1000",  -- average 16 samples
      INIT_41 => x"2FFF",  -- continuous sequence, all calibration on, alarms off
      INIT_42 => x"0500",  -- 24 MHz ADC clock: 120 MHz / 5. At most 26
      INIT_48 => x"0701",  -- calibration, temperature, VCCINT, VCCAUX
      INIT_49 => x"1010",  -- VAUX4, VAUX12
      INIT_4A => x"0700", INIT_4B => x"1010"  -- average all of them
    )
    port map (
      DCLK => clk, DEN => xadc_stb, DWE => we, DADDR => std_logic_vector(adr(8 downto 2)),
      DI => std_logic_vector(wdat(15 downto 0)), DO => xadc_rdat, DRDY => xadc_ack, RESET => rst,
      VAUXP => vauxp, VAUXN => vauxn, VP => '0', VN => '0', CONVST => '0', CONVSTCLK => '0'
    );

  -- flash: the memory controller (SMC) reads it, SPI chip select 2 does the rest. SMC_CSR0_IOEN says whose the pins are
  qspi_cs    <= smc_csn(0) when smc_en = '1' else csn(2);
  qspi_sck   <= smc_sck    when smc_en = '1' else sck;
  qspi_dq(0) <= smc_mosi   when smc_en = '1' else mosi;
  qspi_dq(1) <= 'Z';
  qspi_dq(3 downto 2) <= "11";  -- no hold, no write protection
  spi_sck    <= sck;
  spi_mosi   <= mosi;
  miso       <= qspi_dq(1) when csn(2) = '0' else spi_miso;

  led     <= gpio_out(15) & gpio_out(0);
  gpio_in <= (16 => btn(1), 15 => '0', 14 downto 1 => gpio, others => '0');
  header : for i in gpio'range generate
    gpio(i) <= gpio_out(i) when gpio_dir(i) = '1' else 'Z';
  end generate;

  (led0_r, led0_g, led0_b) <= not std_logic_vector'(pwm_out(0) & pwm_out(1) & pwm_out(2));  -- active low
  pwm     <= pwm_out(6 downto 3);

  spi_csn <= csn(1 downto 0);
  twi_sda <= '0' when sda_out = '0' else 'Z';
  twi_scl <= '0' when scl_out = '0' else 'Z';

end architecture;
