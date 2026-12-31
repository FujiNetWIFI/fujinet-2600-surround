#!/usr/bin/env python3
"""cmpruns.py A.ram B.ram -- two consoles' draws (srprobe's play mode): every
cell the game owns and the whole picture, draw for draw."""
import os
import struct
import sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ramcmp import CELLS, cell  # noqa: E402


def load(name):
    d = open(name, "rb").read()
    return {struct.unpack_from("<i", d, k)[0]: d[k + 4:k + 136] for k in range(0, len(d) - 135, 136)}


a, b = load(sys.argv[1]), load(sys.argv[2])
both = sorted(set(a) & set(b))
bad = [n for n in both if any(cell(a[n], c) != cell(b[n], c) for c in CELLS)]
pic = [n for n in both if n > 3 and a[n][128:] != b[n][128:]]
print("%d draws on both consoles, %d differ%s, %d pictures differ%s"
      % (len(both), len(bad), " (%d..%d)" % (bad[0], bad[-1]) if bad else "", len(pic),
         " (first %d)" % pic[0] if pic else ""))
sys.exit(1 if bad or pic or len(both) < 100 else 0)
