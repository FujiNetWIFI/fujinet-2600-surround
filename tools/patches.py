"""patches.py -- every change networked Surround makes to the stock game.

rom/surround.asm is GENERATED from the dump and never edited; tools/mkgame.py
applies these to it on every build, and tools/check_patch.py fails the build on
any byte of bank 1 that differs without being declared here, and on any
declaration that changed nothing. Each is anchored on a line number and that
line's exact text, so a disassembly that moved is a loud error.

EVERY PATCH KEEPS ITS SIZE, so no address moves.

  INPUTS  the sticks, fire, RESET, SELECT and the difficulty switches come from
          cells both consoles fill from the relay's record.
  CELLS   seven bytes that matter only against the computer, on the select
          screen or in attract mode are given to the network. What the stock
          code stores there goes to $E5, a scratch cell nothing reads across it.
  HOOKS   the vblank's spin and the solid lines under the board: into bank 2.
"""

INPUTS = [
    dict(name="the sticks: STK, the record's", line=530, addr=0xF3A7,
         old="LDA    SWCHA", new=".byte $AD,STK,$00"),
    dict(name="the sticks, for the right player", line=539, addr=0xF3BA,
         old="LDA    SWCHA", new=".byte $AD,STK,$00"),
    dict(name="fire: bit 7 of FLG and of NB, which are adjacent", line=619, addr=0xF45A,
         old="LDA    INPT4,X", new="LDA    FLG,X"),
    # Difficulty B for both, as in Basketball: $F7B0 is a $00 past the last
    # table. It means a push straight back into your own trail is ignored.
    dict(name="left difficulty: always B", line=348, addr=0xF24A,
         old="BIT    SWCHB", new=".byte $2C,$B0,$17"),
    dict(name="right difficulty: always B", line=360, addr=0xF262,
         old="BIT    SWCHB", new=".byte $2C,$B0,$17"),
    dict(name="RESET: bit 0 of FLG", line=746, addr=0xF54E,
         old="LDA    SWCHB", new=".byte $AD,FLG,$00"),
    dict(name="SELECT: never pressed", line=773, addr=0xF585,
         old="LDA    SWCHB", new=".byte $A9,$02,$EA"),
]

CELLS = [
    dict(name="$FD, the computer player's clock", line=208, addr=0xF131,
         old="INC    $FD", new="INC    $E5"),
    dict(name="$F5, SELECT's debounce, at RESET", line=754, addr=0xF55E,
         old="STA    $F5", new="STA    $E5"),
    dict(name="$F4, the attract clock, at RESET", line=755, addr=0xF560,
         old="STA    $F4", new="STA    $E5"),
    dict(name="$FA, which nothing reads", line=760, addr=0xF56A,
         old="STA    $FA", new="STA    $E5"),
    dict(name="$F5, every 64 frames", line=765, addr=0xF575,
         old="STA    $F5", new="STA    $E5"),
    # Stock ends a game after 256 x 256 frames through this. $E5 was just
    # cleared by the line above, so the BNE after it is always taken.
    dict(name="$F4, the attract clock", line=769, addr=0xF57D,
         old="INC    $F4", new="INC    $E5"),
    dict(name="$F5, SELECT let go", line=776, addr=0xF58C,
         old="STA    $F5", new="STA    $E5"),
    dict(name="the attract colours", line=822, addr=0xF5DF,
         old="AND    $F4", new=".byte $29,$00"),
]

HOOKS = [
    dict(name="the vblank's spin: into bank 2", line=46, addr=0xF000,
         old="LDA    INTIM", label="LF000", new="JMP    TONETVB"),
    dict(name="(the spin's branch: dead)", line=47, addr=0xF003,
         old="BNE    LF000", new=".byte $EA,$EA"),
    # Stock's CPY #$E8 / BCC goes on in the fixed tail (SBS), which leaves for
    # bank 2 when the board is done. 5 cycles more, on a line that has 13.
    dict(name="the line loop's test: into the tail", line=185, addr=0xF105,
         old="CPY    #$E8", new=".byte $4C,SBS&$FF"),
    dict(name="(the test's branch: the JMP's last byte, and a filler)", line=186, addr=0xF107,
         old="BCC    LF0B2", new=".byte SBS>>8,$EA"),
]

GROUPS = {"INPUTS": INPUTS, "CELLS": CELLS, "HOOKS": HOOKS}
