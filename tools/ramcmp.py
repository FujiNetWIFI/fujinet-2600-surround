#!/usr/bin/env python3
"""ramcmp.py STOCK SOLO -- the stock game's draws against the network build's:
every cell the game owns, and a hash of the whole picture. Stock's run has one
draw first, the one RESET is pressed in; and the draw after that is of the old
round (stock's $F480 draws before it clears), so the match starts at the next."""
import struct
import sys

# not compared: the scratch cells, the netcode's, the stack
CELLS = [a for a in range(0x80, 0xFE) if a not in
         (0xE5, 0xE6, 0xE7, 0xE8, 0xE9, 0xEA, 0xEB, 0xF4, 0xF5, 0xFA, 0xFD)]


def load(name):
    d = open(name, "rb").read()
    return [(d[k + 4:k + 132], struct.unpack_from("<I", d, k + 132)[0]) for k in range(0, len(d) - 135, 136)]


def cell(ram, a):
    v = ram[a - 0x80]
    return v & 0x0F if a == 0xF9 else v & 0xFD if a == 0xF1 else v


def main():
    a, b = load(sys.argv[1])[2:], load(sys.argv[2])[1:]
    n, bad, pics, first = min(len(a), len(b)), 0, 0, None
    for k in range(n):
        d = [c for c in CELLS if cell(a[k][0], c) != cell(b[k][0], c)]
        if d:
            bad += 1
            first = first or "draw %d: %s" % (k, " ".join("$%02X %02X/%02X" % (c, a[k][0][c - 128], b[k][0][c - 128]) for c in d[:6]))
        if k > 2 and a[k][1] != b[k][1]:
            pics += 1
            first = first or "draw %d, the picture" % k
    print("%s: %d draws, RAM differs in %d, the picture in %d%s"
          % ("PASS" if n > 100 and not bad and not pics else "FAIL", n, bad, pics, "; first at " + first if first else ""))
    sys.exit(bool(bad or pics or n <= 100))


if __name__ == "__main__":
    main()
