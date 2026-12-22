// The CMOD A7's flash: SPI chip select 2 for commands, the serial memory controller (SMC) for reads. They share the pins
#include <neorv32.h>
#include "cmod_a7.h"

#define CS 2

static void spi_begin(void) {
  while (neorv32_smc_busy());
  neorv32_smc_pins_disable();
  neorv32_spi_setup(CLK_PRSC_4, 0, 0, 0);  // 15 MHz
}

static void spi_end(void) {
  neorv32_smc_pins_enable();
  asm volatile ("fence");  // drop what a data cache remembers of the flash
}

static uint32_t command(uint8_t cmd, int addr_bytes, uint32_t addr, const uint8_t *out, uint32_t n_out, int n_in) {
  uint32_t in = 0;
  neorv32_spi_cs_en(CS);
  neorv32_spi_transfer(cmd);
  while (addr_bytes--) neorv32_spi_transfer((uint8_t)(addr >> 8*addr_bytes));
  while (n_out--) neorv32_spi_transfer(*out++);
  while (n_in--) in = in << 8 | neorv32_spi_transfer(0);
  neorv32_spi_cs_dis();
  while (neorv32_spi_busy());
  return in;
}

// a command that changes the flash, until it is done
static void change(uint8_t cmd, uint32_t addr, const uint8_t *data, uint32_t n) {
  command(0x06, 0, 0, 0, 0, 0);  // write enable
  command(cmd, 3, addr, data, n, 0);
  while (command(0x05, 0, 0, 0, 0, 1) & 1);  // status: busy
}

void flash_setup(void) {
  neorv32_smc_setup(0, SMC_MSIZE_4MB, 1, 0, 0x03, 0, 0);  // read command 0x03 at 30 MHz, writes disabled
}

uint32_t flash_id(void) {
  spi_begin();
  uint32_t id = command(0x9F, 0, 0, 0, 0, 3);
  spi_end();
  return id;
}

int flash_erase(uint32_t addr) {
  if (addr < FLASH_USER || addr >= FLASH_SIZE) return -1;
  spi_begin();
  change(0x20, addr, 0, 0);
  spi_end();
  return 0;
}

int flash_write(uint32_t addr, const void *data, uint32_t bytes) {
  const uint8_t *p = data;
  if (addr < FLASH_USER || addr >= FLASH_SIZE || bytes > FLASH_SIZE - addr) return -1;
  spi_begin();
  while (bytes) {
    uint32_t n = 256 - addr % 256;  // a write can't cross a 256-byte page
    if (n > bytes) n = bytes;
    change(0x02, addr, p, n);
    addr += n; p += n; bytes -= n;
  }
  spi_end();
  return 0;
}
