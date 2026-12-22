// Everything on the board: tests the SRAM, counts its own starts in the flash, then shows the voltages at DIP pins 15 and
// 16 and the FPGA's temperature every second while the RGB LED goes round the color wheel.
#include <neorv32.h>
#include "cmod_a7.h"

#define printf neorv32_uart0_printf
#define COUNTER (FLASH_SIZE - FLASH_SECTOR)  // the flash's last sector

static uint32_t pattern(uint32_t i) { return i * 0x9E3779B1U; }

static int sram_errors(void) {
  int errors = 0;
  for (uint32_t i = 0; i < SRAM_SIZE/4; i++) SRAM[i] = pattern(i);
  asm volatile ("fence");  // to the chip and back, if there is a data cache
  for (uint32_t i = 0; i < SRAM_SIZE/4; i++) errors += SRAM[i] != pattern(i);
  ((volatile uint8_t *)SRAM)[5] = 0x42;  // a byte and a halfword must leave their neighbors alone
  ((volatile uint16_t *)SRAM)[5] = 0xCAFE;
  asm volatile ("fence");
  errors += SRAM[1] != ((pattern(1) & 0xFFFF00FFU) | 0x4200U);
  errors += SRAM[2] != ((pattern(2) & 0x0000FFFFU) | 0xCAFE0000U);
  return errors;
}

// starts so far, from flash; 0 if it can't be written. One bit is cleared per start, so the sector needs erasing only every 32768 of them
static uint32_t count_start(void) {
  uint32_t n = 0;
  uint8_t byte;
  while (n < 8*FLASH_SECTOR && !(FLASH[COUNTER + n/8] >> n%8 & 1)) n++;
  if (n == 8*FLASH_SECTOR) {
    flash_erase(COUNTER);
    n = 0;
  }
  byte = (uint8_t)(0xFE << n%8);
  flash_write(COUNTER + n/8, &byte, 1);
  return FLASH[COUNTER + n/8] == byte ? n + 1 : 0;
}

int main(void) {
  neorv32_rte_setup();
  neorv32_uart0_setup(19200, 0, 0);

  printf("\nSRAM: 512 KB, ");
  int errors = sram_errors();
  printf(errors ? "%i ERRORS\n" : "ok\n", errors);

  flash_setup();
  printf("flash: JEDEC ID 0x%x\n", flash_id());
  printf("starts of this program: %u\n", count_start());
  printf("supplies: VCCINT %u mV, VCCAUX %u mV\n", xadc_supply_mv(XADC_VCCINT), xadc_supply_mv(XADC_VCCAUX));

  neorv32_pwm_set_clock(CLK_PRSC_64);  // 120 MHz / 64 / 1024 = 1.8 kHz
  for (int ch = 0; ch < 3; ch++) neorv32_pwm_ch_setup(ch, 1023, 0, 0);
  neorv32_pwm_ch_enable_mask(7);
  for (int t = 0;; t++) {
    for (int ch = 0; ch < 3; ch++) {  // red, green and blue peak a third of a turn apart
      int d = (t + 256*ch) % 768;
      neorv32_pwm_ch_set_duty(ch, d < 256 ? d : d < 512 ? 511 - d : 0);  // at most 25%: it is bright
    }
    if (t % 100 == 0) {
      int32_t temp = xadc_temp_mc();
      printf("pin 15: %u mV, pin 16: %u mV, %i.%i C\n", xadc_pin_mv(XADC_PIN15), xadc_pin_mv(XADC_PIN16),
             temp / 1000, temp % 1000 / 100);
    }
    neorv32_aux_delay_ms(neorv32_sysinfo_clockspeed(), 10);
  }
}
