#!/usr/bin/env bash
# build.sh -- emu/stella's probes, against the Go 2600 desktop's core (DESKTOP,
# default ~/Workspace/fujinet-go-atari2600-desktop; BUILD, default its
# build-gnome). Binaries go to ../../build/. The core's own headers and defines
# come out of its build.ninja, so they are always the ones it was built with.
set -euo pipefail
cd "$(dirname "$0")"
D=${DESKTOP:-$HOME/Workspace/fujinet-go-atari2600-desktop}
B=${BUILD:-$D/build-gnome}
mkdir -p ../../build
R=$(grep -A8 -m1 'session.cpp.o: CXX' "$B/build.ninja")
INC=$(echo "$R" | sed -n 's/^ *INCLUDES = //p')
DEF=$(echo "$R" | sed -n 's/^ *DEFINES = //p' | tr ' ' '\n' | grep -v '"' | tr '\n' ' ')
for p in ${*:-srprobe}; do
    g++ -O2 -std=c++23 -w $DEF $INC -I../../build -x c++ $p.c -x none \
        "$B/core/liba2600_session.a" "$B/core/libstella_core.a" \
        $(pkg-config --libs sdl3 2>/dev/null || echo -lSDL3) -lpthread -ldl -lz -o ../../build/$p
    echo "built build/$p"
done
