#!/usr/bin/env bash
# match.sh OUTDIR FRAMES -- two consoles, one private relay, a match.
#
# Each console is the Go 2600 desktop's Stella core with its own in-process
# FujiNet, in its OWN network namespace (their BoIP ports are fixed, so two
# cannot share one), joined to the relay's by a veth pair with its own netem: a
# WAN per console, each way. Never fujinet.online.
#
# Env:  DOWN1 UP1 DOWN2 UP2  netem specs, e.g. "delay 20ms 5ms"
#       HICCUP=MS,PERIOD     console 2 goes through tools/hiccup_proxy.py
#       RELAY=py             the Python relay (default the C one)
#       ENV1 ENV2            extra NAME=value words for one console's probe
#       ONLY=1               no second console   LATE=secs   the second's delay
#       NAME1 NAME2          usernames; "-" for a FujiNet with none
#       CUT=secs             console 1's cable pulled that long after the start:
#                            what switching it off looks like to the relay
#       CARTLAG=us           the cartridge answers that long after a commit
#       NOKEY=1              console 1 has no room URL: the ROM's own ENDPOINT
#       GAME, SNAP and the probe's other settings pass straight through
#       RARGS                extra arguments for the relay
set -euo pipefail
HERE=$(cd "$(dirname "$0")/.." && pwd)
OUT=$(realpath -m "$1"); FRAMES=${2:-6000}
RT0=${RT0:-$HOME/Workspace/fujinet-go-atari2600-desktop/tools/fujinet/work/out}
ROM=$(realpath -m "${ROM:-$HERE/build/surround.bin}")
rm -rf "$OUT"; mkdir -p "$OUT/c1" "$OUT/c2"
for i in 1 2; do
    cp -a --reflink=auto "$RT0" "$OUT/rt$i"; mkdir -p "$OUT/rt$i/SD/FujiNet"
    rm -f "$OUT/rt$i/SD/FujiNet/00010100.key"
    v=NAME$i; nm=${!v:-PLAYER$i}
    [ "$nm" = - ] || printf '%s' "$nm" > "$OUT/rt$i/SD/FujiNet/00010100.key"
    port=9608; [ "$i" = 2 ] && [ -n "${HICCUP:-}" ] && port=9618
    [ "$i$i" = "${NOKEY:-}$i" ] || printf 'TCP://10.9.%d.1:%d/' "$i" "$port" > "$OUT/rt$i/SD/FujiNet/0001011f.key"
done
KPC=$(grep -A2 'DFRAME: bit' "$HERE/build/srboot.lst" | tail -1 | grep -o '/[0-9A-F]\{4\}' | tr -d /)
lst() { grep -m1 " $1:" "$HERE/build/srnet.lst" | grep -o "/[0-9A-F]\{4\}" | tr -d /; }
PICKPC=$(grep -m1 ' BP5:' "$HERE/build/srboot.lst" | grep -o '/[0-9A-F]\{4\}' | tr -d /)
LAGPC=$(lst NSCMP),$(lst LADONE)
export PICKPC LAGPC OUT FRAMES HERE ROM KPC DOWN1="${DOWN1:-}" UP1="${UP1:-}" DOWN2="${DOWN2:-}" UP2="${UP2:-}" HICCUP="${HICCUP:-}"
export RELAY="${RELAY:-c}" ENV1="${ENV1:-}" ENV2="${ENV2:-}" ONLY="${ONLY:-}" LATE="${LATE:-1}"
exec unshare -rn bash -c '
    set -e
    ip link set lo up
    if [ -n "${NORELAY:-}" ]; then sleep 600 &
    elif [ "$RELAY" = c ]; then "$HERE/server/c/sr-relay" --port 9608 ${RARGS:-} > "$OUT/relay.log" 2>&1 &
    else python3 -u "$HERE/server/sr_relay_server.py" --port 9608 ${RARGS:-} > "$OUT/relay.log" 2>&1 & fi
    [ -z "$HICCUP" ] || python3 -u "$HERE/tools/hiccup_proxy.py" 9618 127.0.0.1:9608 ${HICCUP%,*} ${HICCUP#*,} > "$OUT/proxy.log" 2>&1 &
    trap "kill \$(jobs -p) 2>/dev/null; true" EXIT
    [ -n "${NORELAY:-}" ] || for k in $(seq 40); do ss -ltn | grep -q ":9608 " && break; sleep 0.25; done
    pids=""
    for i in 1 2; do
        [ "$i" = 2 ] && [ -n "$ONLY" ] && continue
        [ "$i" = 2 ] && sleep "$LATE"
        unshare -n bash -c "echo \$\$ > $OUT/c$i.pid
            while [ ! -e $OUT/c$i.go ]; do sleep 0.05; done
            exec env SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy FUJINET_LIB_DIR=$OUT/rt$i MODE=play ROLE=$((i-1)) SEED=$i RAMOUT=$OUT/c$i.ram \${ENV$i} \
                timeout $((FRAMES / 60 + 60)) $HERE/build/srprobe $OUT/c$i $ROM $FRAMES $OUT/rt$i/libfujinet.so $OUT/rt$i" > "$OUT/c$i.out" 2>&1 &
        pids="$pids $!"
        for k in $(seq 100); do [ -s "$OUT/c$i.pid" ] && break; sleep 0.05; done
        P=$(cat "$OUT/c$i.pid")
        ip link add vh$i type veth peer name vc$i
        ip link set vc$i netns "$P"
        ip addr add 10.9.$i.1/24 dev vh$i; ip link set vh$i up
        nsenter -t "$P" -n -- sh -c "ip link set lo up; ip addr add 10.9.$i.2/24 dev vc$i; ip link set vc$i up; ip route add default via 10.9.$i.1"
        d=DOWN$i; u=UP$i
        [ -z "${!d}" ] || tc qdisc add dev vh$i root netem ${!d}
        [ -z "${!u}" ] || nsenter -t "$P" -n -- tc qdisc add dev vc$i root netem ${!u}
        touch "$OUT/c$i.go"
    done
    [ -z "${CUT:-}" ] || { sleep "$CUT"; ip link set vh1 down; echo "CUT" >> "$OUT/relay.log"; }
    wait $pids || true
'
