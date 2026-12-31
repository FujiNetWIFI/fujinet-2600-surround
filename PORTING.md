# Porting notes: networked Surround

## 1. The design

It is Basketball's ([its notes](https://github.com/FujiNetWIFI/fujinet-2600-basketball/blob/main/PORTING.md)): **the relay is the
metronome**. Every tick (4 frames) it sends both consoles the same 2-byte
record; a console waits only for its own downlink, and a late player's last
input holds. What differs, and why:

- **Seven free bytes, not 11.** The board takes 100 of the 128. In a match for
  two, $E9-$EB, $F4, $F5, $FA and $FD are free once SELECT, attract mode and the
  computer player are out of it, plus the top half of $F9 and bit 1 of $F1. So
  the relay packs both fires, RESET and both sticks in two bytes, a sequence
  number is one parity bit, and the tick counter is ours ($E4 is not a frame
  counter that can be relied on: a new round draws twice).
- **A repair replays the round.** Copying the board would not be enough: where
  the players are is also in the TIA, and crashes are its collision latches. On
  a checksum mismatch the relay sends SYNC, the host answers with its two
  scores, both take them, and GO starts the round again. An *epoch* bit in every
  input tells the relay which side of a GO its checksum is from.
- **The buffer never goes below two records.** With one, every link tried, a
  LAN's too, missed a record within seconds (`tools/sr_sim.py --dmin 1`, and
  live). Basketball's relay may do the same.
- **Silence is leaving.** A console says something twice a second. After six
  seconds of nothing the relay drops it and tells the other, who would otherwise
  play on against a held stick until TCP noticed.

The wire is in `server/sr_relay_server.py`'s docstring; bank 2's side of it is
`src/srnet.asm`.

## 2. The ROM

| Bank | Contents |
|---|---|
| 0 | The session: connecting, waiting, the pick, the hand-over, the ending |
| 1 | The stock 2K with 32 bytes changed (19 patches, none changes a size) |
| 2 | The network, in the 16 solid lines under the board and in the vblank |
| 3 | The stock 2K, for local play |
| 4 | The screens' words |
| 5-6 | Spare |

- **The tick boundary** is in the solid lines: hash, capture, the next record.
  With none, the next draw is a **stall**: bank 2 does VSYNC itself and goes
  back to the picture, so none of the game's logic runs, not even a counter.
- **The timer** (OSTIM) is set to run out in the middle of a line; one tick
  either way mixes 261 and 262.

## 3. Traps paid for

- **A stall drew solid lines above the score.** Stock clears the playfield
  registers in the logic a stall skips. RAM was right on every draw; only the
  gate's hash of the *picture* saw it.
- **VSYNC lengths.** Stock's is five lines, the screens' three. Stella measures
  a frame from the end of one VSYNC to the end of the next, so a change-over
  needs two lines' correction.
- **`STA ($E5),Y` in the game** touches the cartridge's bus only if the pointer
  can: it always aims at the board, so `checkrom_filter.py` lets those two pass.
- **Stock's power-on has one 496-line frame.** Local play has it too.
- **The live rig must make up lost time.** It used to restart its clock after a
  late frame; on a busy host both consoles then ran slow, records piled up, and
  the delay measured up to 23 frames instead of 15.
- **The offline gate must not starve a console for 255 frames**: the ROM then
  gives the match up, as it should.

## 4. Gates (`make ladder`)

| Gate | What it checks |
|---|---|
| `verify-org` | the split is the one descent finds; the dump rebuilt byte for byte |
| `det` | all ten games offline, records withheld never, 70% and 96% of the time: every cell the game owns and the whole picture against the dump on the same inputs, every draw |
| `local` | bank 3 against the dump, all fourteen games |
| `server-diff` | the C relay against the Python one |
| `lan`, `wan`, `hiccup`, `top` | two Stella consoles, a FujiNet each, a private relay, real time |
| `screens`, `faults` | every way through the session; every way it can go wrong |

All of them also require 262 lines on every frame. Stella only, never MAME.

## 5. Numbers (2026-12-30)

- **Offline:** 30 runs, 9,000 draws each, 0 differences.
- **Live:** no draw or picture ever differed between two consoles, repairs
  aside; that includes games played to 10 and a rematch.
- **Input delay**, from the stick's pins to the cell the game steers by:

| Link | Median | At the top speed (3 frames a square) |
|---|---|---|
| LAN | 10-11 frames, 0.18 s | 3-4 squares |
| 20 or 40 ms each way | 14-16 frames, 0.25 s | 5 squares |
| 20 ms, and 200 ms of nothing every 10 s | 18 frames; 22 for the player with the hiccup | - |

- **Stalls:** none on the LAN, at 20 ms or at 40 ms. With the hiccup, its player
  paused once, for 6-7 frames; the other player never did.
- **Repairs:** both consoles agree again within 13 to 173 draws (three tried).

**Not tested:** real cartridges, and any TV. Stella answers a transaction at
once; `CARTLAG=15000` holds each answer back 15 ms and that match ran clean.
