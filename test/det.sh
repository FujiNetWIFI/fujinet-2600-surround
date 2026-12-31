#!/usr/bin/env bash
# det.sh [DRAWS] -- the offline proof, all ten two-player games, side by side:
# bank 2 fed records by the harness (no stalls, half, nine in ten withheld),
# then the same inputs, draw for draw, into the stock cartridge. Every cell the
# game owns and the whole picture must agree, and every frame be 262 lines.
set -u
cd "$(dirname "$0")/.."
N=${1:-9000}; O=build/scr/det; mkdir -p "$O"; export SDL_VIDEODRIVER=dummy
one() { # game stallp
    local d=$O/g$1-$2; mkdir -p "$d/a" "$d/b"
    MODE=solo GAME=$1 SEED=$(($1 * 10 + $2)) STALLP=$2 RAMOUT=$d/solo.ram INOUT=$d/in PROBES=1000 PBANK=1 build/srprobe "$d/a" build/sr_solo.bin "$N" > "$d/solo.txt" 2>&1 &&
    MODE=stock GAME=$1 ININ=$d/in RAMOUT=$d/stock.ram build/srprobe "$d/b" rom/surround.a26 $((N + 1)) > "$d/stock.txt" 2>&1
    local r odd; r=$(python3 tools/ramcmp.py "$d/stock.ram" "$d/solo.ram" 2>&1)
    odd=$(grep -h '^FRAMES' "$d/solo.txt" | tr ' ' '\n' | grep : | grep -v '^FRAMES' | grep -vc '^262:')
    [ "$odd" = 0 ] || r="FAIL odd frames $(grep -h ^FRAMES "$d/solo.txt"); $r"
    echo "game $1 withheld $2: $r | $(grep -h '^SOLO' "$d/solo.txt" | cut -d: -f2)" > "$d/result"; [ -n "${KEEP:-}" ] || rm -f "$d"/*.ram
}
for g in 1 3 5 6 7 8 9 10 11 12; do for s in 0 700 960; do nice bash -c "$(declare -f one); O=$O N=$N; one $g $s" & done; done; wait
cat "$O"/g*/result | sort -V
! cat "$O"/g*/result | grep -qv PASS
