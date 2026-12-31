; srtext.asm -- bank 4: the screens' words. Bank 0 has no room for them; it
; reads them a byte at a time through the tail's FARB. 36 columns; every string
; is placed by its SAYAT, except the pick screen's, which come first because
; BPIECE keeps only an address's low byte.

        CPU     6502
        ORG     $1000
STGAME: DB      "GAME",0
STBASIC: DB     "THE BASIC GAME",0
STSPEED: DB     "SPEED-UP ",0
STDIAG: DB      "DIAGONAL ",0
STWRAP: DB      "WRAPAROUND ",0
STERASE: DB     "ERASE",0
        IF      *>$1100
        FATAL   "the pick screen's words cross a page"
        ENDIF
STTITLE: DB     "SURROUND",0
STNET:  DB      "FUJINET  NETPLAY",0
STCONN: DB      "CONNECTING",0
STWAIT: DB      "WAITING FOR AN OPPONENT",0
STALONE: DB     "RESET: PLAY ALONE",0
STLEFT: DB      "YOU PLAY ON THE LEFT",0
STRIGHT: DB     "YOU PLAY ON THE RIGHT",0
STVS:   DB      "AGAINST",0
STHOST: DB      "SELECT: NEXT GAME   FIRE: START",0
STGUEST: DB     "YOUR OPPONENT PICKS THE GAME",0
STNONET: DB     "NO NETWORK",0
STPLAYAL: DB    "PLAYING ALONE",0
STLEFTM: DB     "YOUR OPPONENT LEFT",0
STLOST: DB      "THE CONNECTION WAS LOST",0
STAGAIN: DB     "FIRE: FIND AN OPPONENT",0
        END
