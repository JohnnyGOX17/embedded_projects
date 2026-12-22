"""Where a block's files live. Shared by dsplib.sim (Verilator) and dsplib.synth (Vivado).

A block `<b>` is the directory under hdl/ named <b> that holds a files.f, at any depth (e.g.
hdl/dsp/nco/), so block names must be unique across families. files.f lists its sources, one
path per line relative to the repo root. `#` and `//` start comments. A header (.svh) is listed
too: its directory becomes an include path, and editing it makes synthesis results stale.
"""

from pathlib import Path

REPO = Path(__file__).resolve().parents[3]


def hdl_dir(block: str) -> Path:
    found = sorted(f.parent for f in (REPO / "hdl").glob(f"**/{block}/files.f"))
    if len(found) != 1:
        raise FileNotFoundError(
            f"block {block!r}: expected one hdl/**/{block}/files.f, found {len(found)}"
        )
    return found[0]


def sources(block: str) -> list[Path]:
    """Source files from the block's files.f, in order."""
    paths = []
    for line in (hdl_dir(block) / "files.f").read_text().splitlines():
        line = line.split("#", 1)[0].split("//", 1)[0].strip()
        if line:
            paths.append(REPO / line)
    return paths


def include_dirs(block: str) -> list[Path]:
    """Directories of the .svh headers in the block's files.f."""
    return sorted({p.parent for p in sources(block) if p.suffix == ".svh"})
