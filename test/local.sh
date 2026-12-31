#!/usr/bin/env bash
# local.sh OUTDIR -- LOCAL PLAY is the stock game: bank 3, cut out of the image
# and run as a cartridge of its own, plays every one of the fourteen games just
# as the dump does, given the same inputs: each cell the game owns, and the
# picture, on every draw after the first three (they still show what the RAM
# held at power-on). Not compared: the cells of tools/ramcmp.py, which stock
# never sets, only counts in or uses for addresses ($1xxx here, $Fxxx there).
# $E9-$EB and $FD, left by power-on, seed the computer's moves in games 2 and 4:
# both runs are given the same, and compared from after the first of its moves,
# which it had chosen before that.
set -euo pipefail
cd "$(dirname "$0")/.."
O=${1:-build/scr/local}; mkdir -p "$O"; export SDL_VIDEODRIVER=dummy
dd if=build/surround.bin of="$O/bank3.a26" bs=2048 skip=3 count=1 status=none
for g in $(seq 14); do (
    d=$O/g$g; mkdir -p "$d/a" "$d/b"
    MODE=stock SAMEFD=$g GAME=$g SEED=$g INOUT=$d/in RAMOUT=$d/a.ram build/srprobe "$d/a" rom/surround.a26 3000 > "$d/a.txt" 2>&1
    MODE=stock SAMEFD=$g GAME=$g ININ=$d/in RAMOUT=$d/b.ram build/srprobe "$d/b" "$O/bank3.a26" 3000 > "$d/b.txt" 2>&1 ) & done; wait
python3 -B - "$O" <<'PY'
import sys
sys.path.insert(0, "tools")
from ramcmp import CELLS, load
rc = 0
for g in range(1, 15):
    a, b = (load("%s/g%d/%s.ram" % (sys.argv[1], g, x)) for x in "ab")
    n = len(a)
    bad = sum(a[k][1] != b[k][1] or any(a[k][0][c - 128] != b[k][0][c - 128] for c in CELLS) for k in range(20 if g in (2, 4) else 3, n))
    ok = n == len(b) and n >= 3000 and not bad
    rc |= not ok
    print("%s local game %d: %d draws, %d differ from stock" % ("PASS" if ok else "FAIL", g, n, bad))
sys.exit(rc)
PY
rm -f "$O"/g*/?.ram
