//! UART0 output and the TRNG of NEORV32 v1.13. embassy-neorv32 0.2.1 has drivers for them, but for v1.12.8, and their
//! registers have changed since. Use the crate's own once it supports v1.13.

use core::fmt;

use embassy_neorv32::pac;
use embassy_neorv32::sysinfo::SysInfo;
use embassy_time::Timer;

/// Blocking: a line of 20 characters takes 10 ms at 19200 baud.
pub struct Uart0(*mut u32);

impl Uart0 {
    const CTRL: usize = 0;
    const BAUD: usize = 1;
    const DATA: usize = 2;
    const RX_TX_EN: u32 = 0b11;
    const TX_FULL: u32 = 1 << 14;
    const TX_BUSY: u32 = 1 << 15;

    pub fn new(baud: u32) -> Self {
        // the prescaler steps through clk/2, 4, 8, 64, 128, 1024, ... until the divider fits its 10 bits
        let mut div = SysInfo::clock_freq() / (2 * baud);
        let mut prescaler = 0;
        while div >= 1 << 10 {
            div >>= if matches!(prescaler, 2 | 4) { 3 } else { 1 };
            prescaler += 1;
        }
        let regs = pac::Uart0::ptr() as *mut u32;
        // SAFETY: UART0's registers, which nothing else here uses
        unsafe {
            // the reset drops unsent output: let what came before a panic out first
            while regs.add(Self::CTRL).read_volatile() & Self::TX_BUSY != 0 {}
            regs.add(Self::CTRL).write_volatile(0);
            regs.add(Self::BAUD).write_volatile(prescaler << 16 | div);
            regs.add(Self::CTRL).write_volatile(Self::RX_TX_EN);
        }
        Self(regs)
    }
}

impl fmt::Write for Uart0 {
    fn write_str(&mut self, s: &str) -> fmt::Result {
        for byte in s.bytes() {
            // SAFETY: as in `new`
            unsafe {
                while self.0.add(Self::CTRL).read_volatile() & Self::TX_FULL != 0 {}
                self.0.add(Self::DATA).write_volatile(byte.into());
            }
        }
        Ok(())
    }
}

pub struct Trng(*mut u32);

impl Trng {
    const CTRL: usize = 0;
    const DATA: usize = 1;
    const EN: u32 = 1 << 0;
    const FIFO_CLR: u32 = 1 << 1;
    const AVAIL: u32 = 1 << 3;

    pub async fn new() -> Self {
        let ctrl = pac::Trng::ptr() as *mut u32;
        // SAFETY: the TRNG's registers, which nothing else here uses
        unsafe { ctrl.add(Self::CTRL).write_volatile(Self::EN) };
        Timer::after_millis(100).await; // let the ring oscillators warm up
        // SAFETY: as above
        unsafe {
            ctrl.add(Self::CTRL)
                .write_volatile(Self::EN | Self::FIFO_CLR)
        };
        Self(ctrl)
    }

    /// Takes about 8 us.
    pub fn next_u32(&mut self) -> u32 {
        u32::from_be_bytes(core::array::from_fn(|_| {
            // SAFETY: as in `new`
            unsafe {
                while self.0.add(Self::CTRL).read_volatile() & Self::AVAIL == 0 {}
                self.0.add(Self::DATA).read_volatile() as u8
            }
        }))
    }
}
