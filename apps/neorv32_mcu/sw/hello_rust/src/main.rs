//! `hello` in Rust, on Embassy: prints which FPGA design it runs on, then one task blinks LED1 while another prints a true
//! random number every half second.
#![no_std]
#![no_main]

mod drivers;
mod sysid;

use core::fmt::Write;
use core::panic::PanicInfo;

use drivers::{Trng, Uart0};
use embassy_executor::Spawner;
use embassy_neorv32::gpio::{Gpio, Output};
use embassy_neorv32::sysinfo::SysInfo;
use embassy_time::Timer;

const BAUD: u32 = 19200;

#[embassy_executor::task]
async fn blink(mut led: Output<'static>) {
    loop {
        led.toggle();
        Timer::after_millis(500).await;
    }
}

#[embassy_executor::main]
async fn main(spawner: Spawner) {
    let p = embassy_neorv32::init();
    let gpio = Gpio::new_blocking(p.GPIO).unwrap();
    spawner.must_spawn(blink(gpio.new_output(p.PORT15))); // LED1. GPIO numbers: see README.md

    let mut uart = Uart0::new(BAUD);
    let hz = SysInfo::clock_freq();
    writeln!(uart, "\nhello from Rust on a NEORV32 at {hz} Hz").unwrap();
    writeln!(uart, "{}", sysid::SysId).unwrap();

    let mut trng = Trng::new().await;
    loop {
        writeln!(uart, "random: 0x{:08x}", trng.next_u32()).unwrap();
        Timer::after_millis(500).await;
    }
}

#[panic_handler]
fn panic(info: &PanicInfo) -> ! {
    let _ = writeln!(Uart0::new(BAUD), "\n{info}");
    loop {}
}
