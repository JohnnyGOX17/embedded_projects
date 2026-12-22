// What the CMOD A7 adds to NEORV32's own peripherals: 512 KB of SRAM, the XADC and the 4 MB flash
#pragma once
#include <stdint.h>

// SRAM: plain memory, free to use unless the program itself is there (CODE and DATA in the Makefile)
#define SRAM ((volatile uint32_t *)0x90000000U)
#define SRAM_SIZE (512U * 1024U)

// XADC: its registers, by the addresses in UG480. Results are the average of 16 samples, left-aligned in 16 bits
#define XADC ((volatile uint32_t *)0xF0000000U)
enum { XADC_TEMP = 0x00, XADC_VCCINT = 0x01, XADC_VCCAUX = 0x02, XADC_PIN15 = 0x14, XADC_PIN16 = 0x1C };

// FPGA temperature, in 0.001 degrees C
static inline int32_t xadc_temp_mc(void) { return (int32_t)((XADC[XADC_TEMP] >> 4) * 503975U / 4096U) - 273150; }
// FPGA supply, in mV: XADC_VCCINT (1.0 V) or XADC_VCCAUX (1.8 V)
static inline uint32_t xadc_supply_mv(int ch) { return (XADC[ch] >> 4) * 3000U / 4096U; }
// XADC_PIN15 or XADC_PIN16, in mV at the DIP pin: 0 to 3300. The divider in front of the XADC is 2.32k over 1k
static inline uint32_t xadc_pin_mv(int ch) { return XADC[ch] * 3320U / 65536U; }

// Flash: readable as memory after flash_setup(). The lower part is the FPGA's, which it loads its design from at
// power-up: flash_erase() and flash_write() refuse to touch it. The bootloader stores a program from FLASH_USER on
#define FLASH ((const volatile uint8_t *)0xE0000000U)
#define FLASH_USER 0x220000U
#define FLASH_SIZE 0x400000U
#define FLASH_SECTOR 4096U

void flash_setup(void);
uint32_t flash_id(void);                                           // JEDEC: manufacturer, type, size
int flash_erase(uint32_t addr);                                    // the sector at addr, to 0xFF. 0 if done
int flash_write(uint32_t addr, const void *data, uint32_t bytes);  // to erased flash. 0 if done
