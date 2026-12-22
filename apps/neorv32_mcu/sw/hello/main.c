// Starting point for a program: LED1 blinks, and the UART prints a true random number every half second.
#include <neorv32.h>

#define LED1 15  // GPIO numbers: see README.md

int main(void) {
  neorv32_rte_setup();  // prints a report on any unhandled exception
  neorv32_uart0_setup(19200, UART_RX_IRQ_NONE, UART_TX_IRQ_NONE);
  neorv32_uart0_printf("\nhello from a NEORV32 at %u Hz\n", neorv32_sysinfo_clockspeed());

  neorv32_trng_enable();
  neorv32_aux_delay_ms(neorv32_sysinfo_clockspeed(), 100);  // let the ring oscillators warm up
  neorv32_trng_fifo_clear();

  while (1) {
    uint32_t random = 0;
    for (int i = 0; i < 4; i++) {
      while (!neorv32_trng_data_avail());
      random = random << 8 | neorv32_trng_data_get();
    }
    neorv32_uart0_printf("random: 0x%x\n", random);
    neorv32_gpio_pin_toggle(LED1);
    neorv32_aux_delay_ms(neorv32_sysinfo_clockspeed(), 500);
  }
}
