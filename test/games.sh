#!/usr/bin/env bash
# games.sh OUTDIR [FRAMES] [GAMES] -- a match of each game for two, two
# consoles and a relay each, in real time and side by side. match.sh's
# environment applies to all. Pass, for each: every draw's cells and picture the
# same on both consoles, no repair, no stall with MAXSTALL unset, and every
# frame 262 lines (but the emulator's own first). MAXSTALL="a b": the longest pause allowed on console 1, 2.
set -uo pipefail
cd "$(dirname "$0")/.."
OUT=$(realpath -m "$1"); F=${2:-3000}; GS=${3:-1 3 5 6 7 8 9 10 11 12}; mkdir -p "$OUT"
read -r M1 M2 <<< "${MAXSTALL:-0 0}"
for g in $GS; do GAME=$g test/match.sh "$OUT/g$g" "$F" > /dev/null 2>&1 & sleep 0.1; done; wait
rc=0
for g in $GS; do
    o=$OUT/g$g; ok=PASS
    c=$(python3 tools/cmpruns.py "$o/c1.ram" "$o/c2.ram") || ok=FAIL
    for i in 1 2; do
        s=$(grep -h '^SUMMARY' "$o/c$i/probe.log"); m=M$i
        [[ "$s" == *"| 0 repairs" ]] || ok=FAIL
        most=$(sed -E 's/.*most ([0-9]+).*/\1/' <<< "$s"); [ "${most:-999}" -le "${!m}" ] || ok=FAIL
        grep '^ODD.*by' "$o/c$i/probe.log" | grep -qv 'by frame [12] ' && ok=FAIL
    done
    [ $ok = PASS ] || rc=1
    echo "$ok game $g: $c; stalls $(grep -h '^SUMMARY' "$o"/c?/probe.log | sed -E 's/.*stalls ([^,]*),.*/\1/' | paste -sd/); $(grep -h '^DELAY' "$o/c1/probe.log" | sed 's/DELAY | //'); top $(grep -h '^SUMMARY' "$o/c1/probe.log" | sed -E 's/.*, ([0-9]+) draws at top.*/\1/')"
done
exit $rc
