# Networked Surround for the FujiNet 2600 cartridge.
#
#   make                 the client, build/surround.bin
#   make ladder          every gate, about five minutes in all
#
# The gates run the Go 2600 desktop's Stella core (emu/stella/srprobe), one
# instruction at a time, so every frame is seen. Never MAME (its TIA mis-draws
# the k36 kernel). The live ones are real time and split into matches that run
# side by side; none of them ever talks to fujinet.online.

SCR  ?= build/scr
W20  := delay 20ms 5ms
W40  := delay 40ms 10ms
wan   = DOWN1="$(1)" UP1="$(1)" DOWN2="$(1)" UP2="$(1)"

.PHONY: all verify-org probe det local lan wan hiccup top screens faults relay server-diff ladder clean

all:
	./build.sh

verify-org:
	./build.sh verify-org

probe:
	emu/stella/build.sh srprobe

# det: bank 2 on recorded records, held at random, against the stock dump on
# the same inputs: RAM and picture, every draw, all ten games. No network.
det: probe
	./build.sh solo
	test/det.sh

local: all probe
	test/local.sh

# lan: the ten games, two consoles each, over the relay. wan: the link profiles.
lan: all probe relay
	test/games.sh $(SCR)/lan

wan: all probe relay
	$(call wan,$(W20)) test/games.sh $(SCR)/wan20 2700 "1 3 6 9 12" & a=$$!; \
	$(call wan,$(W40)) test/games.sh $(SCR)/wan40 2700 "1 3 6 9 12"; b=$$?; wait $$a && exit $$b

# hiccup: console 2 hears nothing for 200 ms every 10 s. Console 1 never waits.
hiccup: all probe relay
	$(call wan,$(W20)) HICCUP=200,10 MAXSTALL="0 14" test/games.sh $(SCR)/hiccup 3000 "1 9 12"

# top: every round at the top speed, on the LAN and at 40 ms; DELAY is printed.
top: all probe relay
	TOPSPEED=1 test/games.sh $(SCR)/top 2700 "3 12" & a=$$!; \
	$(call wan,$(W40)) TOPSPEED=1 test/games.sh $(SCR)/topwan 2700 "3 12"; b=$$?; wait $$a && exit $$b

screens: all probe relay
	test/screens.sh $(SCR)/screens

faults: all probe relay
	test/faults.sh $(SCR)/faults

# The C relay, warnings as errors; server-diff holds it to the Python one.
relay:
	$(MAKE) -C server/c strict

server-diff: relay
	unshare -rn bash -c 'ip link set lo up; python3 tools/server_diff.py'

ladder:
	$(MAKE) verify-org
	$(MAKE) det
	$(MAKE) local server-diff
	$(MAKE) lan
	$(MAKE) wan
	$(MAKE) hiccup top
	$(MAKE) screens
	$(MAKE) faults

clean:
	rm -rf build
