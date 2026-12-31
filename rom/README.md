# The cartridge goes here

One file, which is not in this repository:

| File | What | md5 |
|---|---|---|
| `surround.a26` | the 2048-byte Surround cartridge dump (Atari, 1977, CX2641) | `4d7517ae69f95cfbc053be01312b7dba` |

Surround is Atari's. This repository is a patch and a relay; it is not a
place to redistribute the cartridge, so bring your own.

The disassembly is generated from the dump and never committed:

```
./build.sh disasm        # DiStella -paf -ctools/surround.cfg
./build.sh verify-org    # the split proved by descent, and a byte-for-byte rebuild
```
