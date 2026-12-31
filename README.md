# Surround, networked, for the FujiNet 2600 cartridge

Atari's 1977 Surround for two, with each player at their own 2600 and FujiNet.
The game is the cartridge's own code, unchanged except for where it reads its
inputs: both consoles run the same game from the same stream of inputs.

## Playing

- Pick **Surround** in the FujiNet Lobby, or boot `Surround.bin`. The cartridge connects, says **WAITING FOR AN
  OPPONENT**, and pairs you with the next player who arrives.
- Whoever waited is the **host** and plays on the left. The host picks the
  game: **SELECT** (or the stick) steps through 1, 3 and 5-12, **FIRE** starts
  it. The other player sees the choice as it is made. After a minute without a
  press the game starts by itself.
- Plug your joystick into the **left** port, whichever side you play.
- First to **10** wins. **RESET** then starts a rematch; before that it does
  nothing, so a stray press can't wipe the score.
- Both players play at difficulty **B**: steering back into your own trail is
  ignored. The TV type switch is your own.
- Games 2 and 4 (against the computer) and 13-14 (Video Graffiti) are for
  playing alone. **RESET** on the waiting screen starts the stock cartridge,
  and so does a cartridge with no network.
- NTSC only.

**The delay.** Your stick takes effect about 0.18 s after you move it on a home
network, about 0.25 s over the Internet. A game without speed-up moves a square
every quarter second, so that is one square. At the top speed of the speed-up
games (3, 4, 6, 7, 9, 11, 12), 17 seconds into a round, it is 3 to 4
squares at home and 5 over the Internet: steer early, or pick a game without speed-up.

**A bad connection is its owner's problem only.** If one player's link hiccups,
the other keeps playing; the late player's stick holds its last direction.

**If the two consoles ever disagree**, both play the round again from its
start, with the scores kept.

**Needs** FujiNet firmware with the 36-column text kernel (bddc0aa42 or later),
or the Go 2600 desktop v0.13.0 or later.

## Building

```
./build.sh verify-org    # the disassembly, proved against the dump
./build.sh               # build/surround.bin (16K)
make ladder              # the gates: see PORTING.md
```

You need:
- the cartridge dump in `rom/` (see `rom/README.md`);
- DiStella (`~/Workspace/distella`);
- Macroassembler AS (`~/asl`);
- fujinet-firmware (`~/Workspace/fujinet-firmware`).

`ENDPOINT="TCP://host:9608/" ./build.sh` bakes the relay to use when the Lobby
has not named one in appkey 31; without it that is 127.0.0.1, which no cartridge
can reach.

The relay is `server/sr_relay_server.py` (the reference) or `server/c/sr-relay`
(`make relay`). `server/sr-relay.service` has the install lines.
