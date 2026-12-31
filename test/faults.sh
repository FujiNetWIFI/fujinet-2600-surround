#!/usr/bin/env bash
# faults.sh OUTDIR -- what goes wrong, side by side, in about a minute: a cell
# changed under either player; a hash that no longer agrees; either player gone;
# a console cut off without a word; a rematch from each side; a cartridge
# slower than any real one; the Python relay.
set -u
cd "$(dirname "$0")/.."
O=$(realpath -m "$1"); mkdir -p "$O"
m() { local t=$1 f=$2; shift 2; env "$@" test/match.sh "$O/$t" "$f" > /dev/null 2>&1 & }
m fixhost  2200 GAME=3 ENV1=CORRUPT=700:96:7F
m fixguest 2200 GAME=6 ENV2=CORRUPT=700:EF:05
m fixscore 2200 GAME=1 ENV2=CORRUPT=900:F7:07
m gone1    1000 ENV1=QUITAT=400
m gone2    1000 ENV2=QUITAT=400
m off      1900 CUT=11
m offpy    1900 CUT=11 RELAY=py
m again1   2600 GAME=7 TOTEN=150 ENV1=REMATCH=1
m again2   2600 GAME=7 TOTEN=150 ENV2=REMATCH=1
m slow     1800 GAME=3 CARTLAG=15000
m python   1500 GAME=9 RELAY=py
wait
rc=0
ck() { local t=$1 what=$2; shift 2; if "$@" > /dev/null 2>&1; then echo "PASS $t: $what"; else echo "FAIL $t: $what"; rc=1; fi; }
said() { grep -q "$3" "$O/$1/c$2/probe.log"; }
agree() { python3 tools/cmpruns.py "$O/$1/c1.ram" "$O/$1/c2.ram"; }
mended() { agree "$1" | python3 -c '
import re, sys
n = [int(x) for x in re.findall(r"\d+", sys.stdin.read())]
# draws, differing, first, last: mended within five seconds, and played on
sys.exit(not (n[0] > 1500 and n[1] > 0 and n[3] - n[2] < 300 and n[3] < n[0] - 300))'; }
once() { [ "$(grep -h '^SUMMARY' "$O/$1"/c?/probe.log | grep -c '| 1 repairs')" = 2 ]; }
for t in fixhost fixguest fixscore; do ck $t "one repair" once $t; ck $t "in step after it, to the end" mended $t; done
ck gone1 "player 2 is told" said gone1 2 'bank 0.*SERR 2'
ck gone2 "player 1 is told" said gone2 1 'bank 0.*SERR 2'
for t in off offpy; do ck $t "player 2 is told, though player 1 said nothing" said $t 2 'bank 0.*SERR 2'; done
ck off "player 1's console gives up by itself" said off 1 'bank 0.*SERR 1'
for i in 1 2; do ck again$i "a rematch" said again$i 1 REMATCH; ck again$i "on both" said again$i 2 REMATCH; ck again$i "in step through it" agree again$i; done
ck slow "in step on a slow cartridge" agree slow
ck python "in step over the Python relay" agree python
long=$(cat "$O"/*/c?/probe.log | grep '^ODD.*by' | grep -vc 'by frame [12] ')
ck all "every frame of every match 262 lines" test "$long" = 0
for t in fixhost fixguest fixscore; do echo "  $t: $(agree $t)"; done
exit $rc
