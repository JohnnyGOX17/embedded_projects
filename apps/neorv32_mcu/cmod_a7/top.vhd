-- NEORV32 microcontroller on the CMOD A7: an RV32IMAC CPU at 100 MHz with 64 KB of program memory, 16 KB of RAM and
-- the usual peripherals. The boot ROM loads programs over the USB UART.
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

begin

  -- 12 MHz * 62.5 = 750 MHz VCO, / 7.5 = 100 MHz
  mmcm : MMCME2_BASE
    generic map (CLKIN1_PERIOD => 83.333, CLKFBOUT_MULT_F => 62.5, CLKOUT0_DIVIDE_F => 7.5)
    port map (
      CLKIN1 => sysclk, CLKFBIN => clk_fb, CLKFBOUT => clk_fb, CLKOUT0 => clk_mmcm, LOCKED => locked,
      RST => '0', PWRDWN => '0'
    );
  clk_buf : BUFG port map (I => clk_mmcm, O => clk);

  rstn <= locked and not btn(0);  -- synchronized to clk inside neorv32_top

  mcu : entity neorv32.neorv32_top
    generic map (
      CLOCK_FREQUENCY   => 100_000_000,
      BOOT_MODE_SELECT  => 0,          -- UART bootloader in ROM
      -- CPU: RV32IMAC_Zicntr. MARCH in sw/Makefile must match
      RISCV_ISA_C       => true,
      RISCV_ISA_M       => true,
      RISCV_ISA_Zaamo   => true,
      RISCV_ISA_Zalrsc  => true,
      RISCV_ISA_Zicntr  => true,
      CPU_FAST_MUL_EN   => true,
      CPU_FAST_SHIFT_EN => true,
      -- memories, in block RAM: 20 of the 15T's 25 RAMB36. The sizes in sw/Makefile must match
      IMEM_EN           => true,
      IMEM_SIZE         => 64*1024,
      DMEM_EN           => true,
      DMEM_SIZE         => 16*1024,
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
      gpio_dir_o  => gpio_dir,
      gpio_o      => gpio_out,
      gpio_i      => gpio_in,
      uart0_txd_o => uart_rxd_out,
      uart0_rxd_i => uart_txd_in,
      uart1_txd_o => uart1_txd,
      uart1_rxd_i => uart1_rxd,
      spi_clk_o   => spi_sck,
      spi_dat_o   => spi_mosi,
      spi_dat_i   => spi_miso,
      spi_csn_o   => csn,
      twi_sda_i   => twi_sda,
      twi_sda_o   => sda_out,
      twi_scl_i   => twi_scl,
      twi_scl_o   => scl_out,
      pwm_o       => pwm_out
    );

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
