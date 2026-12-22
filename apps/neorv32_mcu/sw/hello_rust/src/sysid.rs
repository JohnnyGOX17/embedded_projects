//! The FPGA design's own ID: name, version, and the source and time it was built from (hdl/axi/axil_sysid).

use core::fmt;

const REGS: *const u32 = 0xF001_0000 as *const u32;

pub struct SysId;

impl fmt::Display for SysId {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        // SAFETY: read-only registers
        let [id, version, hash, dirty, git_date, git_time, date, time] =
            core::array::from_fn(|i| unsafe { REGS.add(i).read_volatile() });
        let id = id.to_be_bytes();
        let [_, major, minor, patch] = version.to_be_bytes();
        let dirty = if dirty == 0 {
            ""
        } else {
            " + uncommitted changes"
        };
        writeln!(f, "design: {} v{major}.{minor}.{patch}", id.escape_ascii())?;
        writeln!(f, "git:    {hash:08x}{dirty}, {}", Utc(git_date, git_time))?;
        write!(f, "built:  {}", Utc(date, time))
    }
}

/// Date and time in BCD: 0xYYYYMMDD, 0x00HHMMSS.
struct Utc(u32, u32);

impl fmt::Display for Utc {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        let [y, year, month, day] = self.0.to_be_bytes();
        let [_, h, m, s] = self.1.to_be_bytes();
        write!(
            f,
            "{y:02x}{year:02x}-{month:02x}-{day:02x} {h:02x}:{m:02x}:{s:02x} UTC"
        )
    }
}
