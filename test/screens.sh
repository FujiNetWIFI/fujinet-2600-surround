#!/usr/bin/env bash
# screens.sh OUTDIR -- every way through the session, side by side, each with
# every frame's length counted: left (the opponent goes; FIRE finds another, a
# wait, RESET plays alone), alone (RESET while waiting), noname (a FujiNet with
# no username), late (the opponent comes 12 s after), nonet (no relay there),
# sit (a host that never starts: the relay does). About 40 s.
# The 496-line frame in local play is stock's own, at every power-on (srprobe's
# COLD line).
set -u
cd "$(dirname "$0")/.."
O=$(realpath -m "$1"); mkdir -p "$O"
m() { local t=$1 f=$2; shift 2; env "$@" test/match.sh "$O/$t" "$f" > /dev/null 2>&1 & }
m left   1500 ENV2=QUITAT=200 SNAP=500,501,800,801 KEYS=700:fire,1000:reset
m alone  900 ONLY=1 KEYS=300:reset SNAP=250,251
m noname 900 NAME1=-
m late   1500 LATE=12
m nonet  1100 ONLY=1 NORELAY=1 SNAP=100,101,150,151
m sit    1200 PICKWAIT=9999 RARGS="--pick-timeout 6" SNAP=200,201 GAME=1
wait
rc=0
ck() { local t=$1 what=$2; shift 2; if "$@" > /dev/null 2>&1; then echo "PASS $t: $what"; else echo "FAIL $t: $what"; rc=1; fi; }
said() { grep -q "$2" "$O/$1"; }
agree() { python3 tools/cmpruns.py "$O/$1/c1.ram" "$O/$1/c2.ram"; }
ck left "told that the opponent left" said left/c1/probe.log 'bank 0.*SERR 2'
for t in left alone nonet; do ck $t "ends in the stock game" said $t/c1/probe.log 'LOCAL PLAY.*F8 10'; done
ck noname "the relay names them PLAYER" said noname/relay.log 'is PLAYER$'
for t in noname late sit; do ck $t "a match, in step" agree $t; done
odd=$(grep -H '^ODD.*by' "$O"/*/c?/probe.log | grep -v 'by frame [12] \|496 lines.*bank 3 after bank 3' | sed "s|$O/||")
ck all "every frame 262 lines" test -z "$odd"
[ -z "$odd" ] || echo "$odd"
exit $rc
