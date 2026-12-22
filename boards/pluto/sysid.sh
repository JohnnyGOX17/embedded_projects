# Runs on the PLUTO (piped in by `just pluto sysid`): decode the system ID registers (hdl/axi/axil_sysid) that our
# designs have at 0x45000000.
r() { devmem $((0x45000000 + $1)) 2>/dev/null; }
date_utc() { echo "$(r $1) $(r $2)" | sed 's/0x\(....\)\(..\)\(..\) 0x00\(..\)\(..\)\(..\)/\1-\2-\3 \4:\5:\6 UTC/'; }

id=$(r 0x00) || { echo "no system ID at 0x45000000: ADI's design, or one without axil_sysid"; exit 1; }
v=$(r 0x04)
[ $(($(r 0x0C))) = 0 ] && dirty= || dirty=" + uncommitted changes"
echo "design:  $(printf "$(echo ${id#0x} | sed 's/../\\x&/g')") v$((v >> 16 & 255)).$((v >> 8 & 255)).$((v & 255))"
echo "git:     $(r 0x08 | sed 's/0x//' | tr A-F a-f)$dirty, $(date_utc 0x10 0x14)"
echo "built:   $(date_utc 0x18 0x1C)"
