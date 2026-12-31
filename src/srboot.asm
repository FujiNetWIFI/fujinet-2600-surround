; srboot.asm -- bank 0: power-on, the session, the text screens (on the
; cartridge's 36-column kernel), and the hand-over into a match or into the
; stock game.
;
; EVERY FAILURE IS SOFT AND LANDS IN THE SAME PLACE: no cartridge, no relay,
; no room -- the stock game, from bank 3, byte for byte the stock cartridge.
; A player who chose a network game is told why it started without them.

        CPU     6502
        INCLUDE "vcs.inc"
        INCLUDE "fujinet.inc"
        INCLUDE "cfg.inc"
        INCLUDE "srdefs.inc"
        INCLUDE "tail.inc"
        INCLUDE "text.inc"

        ORG     $1000
        jmp     BCOLD           ; B_COLD
        jmp     BLEAVE          ; B_LEAVE

; SAYAT row, column, string, ink: five bytes after the call, for SAYI.
SAYAT   MACRO   row,col,str,ink
        jsr     SAYI
        DB      row,col,ink,(str)&$FF,(str)>>8
        ENDM

CTITLE  EQU     $2C             ; the title's ink: orange
CNOTE   EQU     $9C             ; a hint's: light blue

; ---------------------------------------------------------------------------
; BCOLD -- power-on, from the tail's SRCOLD (mailbox armed, S = $FF).
BCOLD:  jsr     BZERO
        IF      SRSOLO
        jmp     BHAND           ; the harness build
        ELSE
        jmp     BSESS
        ENDIF

; BLEAVE -- a match ended; SERR says why (bank 2's LEAVE).
BLEAVE: ldx     #$FF
        txs
        IF      SRSOLO
        jmp     BCOLD
        ELSE
; On the picture's last line. A blank frame, whose end the screen after it is
; laid out in: 262 lines, from the VSYNC to where DFRAME's first WSYNC lands.
        sta     WSYNC           ; the game's VSYNC is five lines and this one
        sta     WSYNC           ;   three: 262 from the end of one to the next
        jsr     BVSYNC
        lda     #252
        jsr     BR1
        lda     #54
        sta     TIM64T
        jmp     BENDED
        ENDIF

; ---------------------------------------------------------------------------
; BZERO -- the TIA, and the RAM below the stack. Two consoles about to play one
; game must start from the same bytes, and this is the whole of what "the same"
; means at the start.
BZERO:  lda     #0
        ldx     #$7F
BZ1:    sta     $00,x           ; $7F down to $00: the TIA and its mirror
        dex
        bpl     BZ1
        ldx     #$7B            ; $FB down to $80
BZ2:    sta     $80,x
        dex
        bpl     BZ2
        rts

; ---------------------------------------------------------------------------
; BHAND -- into the match, as stock is once SELECT has reached the game: its
; number and its variation byte set, nothing running. The first draw is a
; stall's, all black, so bank 2 waits for the first record like any other; the
; relay's first record presses RESET, and that starts the game on both consoles
; on the same tick.
BHAND:  lda     SGAME
        pha
        jsr     BZERO
        pla
        sta     $F9
        tax
        lda     GTAB,x
        sta     $F1
        lda     #F_STALL|F_NRST
        sta     FLG
        lda     #$FF
        sta     STK
        lda     #IW_IDLE
        sta     PEND
        jsr     BREST
        jsr     BVSYNC
        lda     #$28            ; the vblank's timer, as stock arms it
        sta     TIM64T
        ldx     #$FF            ; as from the main loop's JSR LF000
        txs
        lda     #(G_MAIN-1)>>8
        pha
        lda     #(G_MAIN-1)&$FF
        pha
        jmp     TOSTART

; The variation byte of games 1-12, from stock's $F79F.
GTAB:   DB      $A0,$B0,$E0,$F0,$A1,$E1,$E5,$A8,$E8,$A9,$E9,$ED

; BREST -- the rest of the blank frame BBLANK opened and BZERO ran in: BREST1
; and BREST2 bring it to 262 lines (test/screens.sh counts them).
BREST1  EQU     252
BREST2  EQU     14
BREST:  lda     #BREST1
        jsr     BR1
        lda     #BREST2
BR1:    sta     TIM64T
BR2:    bit     TIMINT
        bpl     BR2
        rts

; BVSYNC -- three lines of VSYNC, VBLANK on.
BVSYNC: lda     #2
        sta     WSYNC
        sta     VBLANK
        sta     VSYNC
        sta     WSYNC
        sta     WSYNC
        sta     WSYNC
        lda     #0
        sta     VSYNC
        rts

        IF      SRSOLO=0

; ===========================================================================
; The session.
; ===========================================================================
BSESS:  jsr     FNCHK           ; Z set if 'F','N' is there
        beq     BS1
        jmp     BSTOCK          ; no cartridge at all: no screen, the game
BS1:    jsr     DFRESH          ; no frame is running yet: start its clock
BSAGAIN: jsr    BTITLE
        SAYAT   7,13,STCONN,0
; The username, and the room's URL, out of their appkeys and into path
; buffers: neither ever passes through console RAM.
        lda     #AKNAMEK
        ldx     #PB_NAME
        jsr     AKGET
        lda     #SRAPPKEY
        ldx     #PB_URL
        jsr     AKGET
        jsr     BOPEN
        bcs     BS2
        jmp     BFAILN          ; nothing opened, nothing to close
BS2:    jsr     BHELLO
        bcs     BS3
        jmp     BFAILC
BS3:    jsr     BTITLE
        SAYAT   7,7,STWAIT,0
        SAYAT   11,9,STALONE,CNOTE
; No time limit: two people picking the room from the Lobby arrive seconds
; or minutes apart. Every poll draws frames, so this loop IS the screen.
BW1:    jsr     BNSTAT
        bcs     BW2
        jmp     BFAILC
BW2:    sta     MTMP
        lda     SWCHB
        lsr     a
        bcc     BWRST           ; RESET: play alone after all
        lda     MTMP
        cmp     #STARTLEN
        bcc     BW1
        jsr     BSTART
        bcs     BW3
        jmp     BFAILC
BW3:    jmp     BPICK

BWRST:  jsr     BCLOSE
        jmp     BALONE

; ---- every failure arrives here ----
; CLOSE first, if anything is open: a console that plays alone with its socket
; up is, to the relay, a console still waiting for an opponent.
BFAILC: jsr     BCLOSE
BFAILN: lda     #SE_NONET
        sta     SERR
        jsr     BTITLE
        SAYAT   7,13,STNONET,0
        SAYAT   9,12,STPLAYAL,0
        lda     #90
        sta     STIMER
BF1:    jsr     DFRAME
        dec     STIMER
        bne     BF1
BALONE: jsr     BBLANK
BSTOCK: jsr     BZERO
        jsr     BREST
        sta     WSYNC           ; BHAND, longer to here, needs none
        jsr     BVSYNC
        lda     #$28
        sta     TIM64T
        jmp     TOSTOCK

; ===========================================================================
; BPICK -- paired. The host (who waited) picks the game; both screens show it.
; ===========================================================================
BPICK:  jsr     BTITLE
        lda     SROLE
        bne     BP1
        SAYAT   4,8,STLEFT,0
        jmp     BP2
BP1:    SAYAT   4,7,STRIGHT,0
BP2:    SAYAT   5,14,STVS,0
        jsr     BOPPNAME        ; (out of START, still in the reply window)
        lda     SROLE
        bne     BP3
        SAYAT   12,2,STHOST,CNOTE
        jmp     BP4
BP3:    SAYAT   12,4,STGUEST,CNOTE
BP4:    lda     #0
        sta     SGAME
        sta     SGO
        sta     SDUE
        lda     #1
        sta     SHELD           ; a button already down is not a press
        jsr     BGAME
; The loop: a STATUS, a record if one has come, then the host's buttons.
BP5:    jsr     BNSTAT
        bcs     BP6
BPLOST: lda     #SE_LOST
BPEND:  sta     SERR
        jmp     BENDED
BP6:    cmp     #2
        bcc     BP8
        jsr     BRREC
        bcc     BPLOST
        lda     FNRPLY
        cmp     #WC_LEFT<<5
        bne     BP7
        lda     #SE_LEFT
        bne     BPEND
BP7:    cmp     #WC_PICK<<5
        bne     BPLOST
        lda     FNRPLY+1
        bpl     BP7A
        ldx     #1
        stx     SGO
BP7A:   and     #$0F
        cmp     SGAME
        beq     BP7B
        sta     SGAME
        jsr     BGAME
BP7B:   lda     SGO
        beq     BP5
        jsr     BBLANK
        jmp     BHAND
BP8:    lda     SROLE
        bne     BP5
; SELECT or the stick: the next game. FIRE: begin; the relay answers with a
; PICK for both consoles, and that is what starts either.
        lda     #0
        bit     INPT4
        bmi     BP9
        lda     #2
BP9:    tay
        lda     SWCHB
        and     #2
        beq     BP10
        lda     SWCHA
        and     #$F0
        cmp     #$F0
        beq     BP11
BP10:   iny
BP11:   tya
        beq     BP13
        ldx     SHELD
        bne     BP5             ; still held
        sta     SHELD
        cmp     #2
        bcs     BP12
        ldx     SGAME           ; games 2 and 4 are the computer's
        inx
        cpx     #1
        beq     BP11A
        cpx     #3
        bne     BP11B
BP11A:  inx
BP11B:  cpx     #12
        bne     BP11C
        ldx     #0
BP11C:  stx     SGAME
        jsr     BGAME
        lda     #0
        beq     BP14
BP12:   lda     #1
BP14:   jsr     BSPICK
        bcs     BP5A
        jmp     BPLOST
BP13:   sta     SHELD
BP5A:   jmp     BP5

; BSPICK -- a PICK to the relay: the game, and A = 1 to begin.
BSPICK: pha
        ldx     #NCWRITE
        jsr     BNREQ
        lda     #4
        ldx     #0
        jsr     FNPW
        lda     #3
        sta     FNTX
        lda     #WT_PICK
        sta     FNTX
        lda     SGAME
        sta     FNTX
        pla
        sta     FNTX
        jmp     BGOOK

; BRREC -- READ one two-byte record. Carry set if it came.
BRREC:  ldx     #NCREAD
        jsr     BNREQ
        lda     #2
        ldx     #0
        jsr     FNPW
        jmp     BGOOK

; BNREQ -- begin command X on N1:, one parameter. BREQ -- on device A, Y of them.
BNREQ:  lda     #NETDEV
        ldy     #1
BREQ:   sta     FNDEV
        stx     FNCMD
        sty     FNNPR
        jmp     FNBEG

; BGAME -- rows 8 and 9: the game's number, and what is in it.
BGAME:  lda     #8
        sta     FNRSEL+FH_TROW
        ldx     #14
        jsr     BSPACE
        ldx     #STGAME&$FF
        jsr     BPIECE
        lda     #' '
        sta     FNRSEL+FH_TCHR
        ldx     SGAME
        inx
        txa
        cmp     #10
        bcc     BGA1
        sbc     #10
        pha
        lda     #'1'
        sta     FNRSEL+FH_TCHR
        pla
BGA1:   ora     #'0'
        sta     FNRSEL+FH_TCHR
        jsr     BROW
        lda     #9
        sta     FNRSEL+FH_TROW
        ldy     SGAME
        ldx     GCOL,y
        jsr     BSPACE
        ldx     #STBASIC&$FF
        lda     SGAME
        beq     BGA5
        lda     GTAB,y
        and     #$40
        beq     BGA2
        ldx     #STSPEED&$FF
        jsr     BPIECE
BGA2:   ldy     SGAME
        lda     GTAB,y
        lsr     a
        bcc     BGA3
        ldx     #STDIAG&$FF
        jsr     BPIECE
BGA3:   ldy     SGAME
        lda     GTAB,y
        and     #$08
        beq     BGA4
        ldx     #STWRAP&$FF
        jsr     BPIECE
BGA4:   ldy     SGAME
        lda     GTAB,y
        and     #$04
        beq     BROW
        ldx     #STERASE&$FF
BGA5:   jsr     BPIECE
; BROW -- the row composed, on the screen: a frame, then until it is taken.
BROW:   ldx     FNBTXG
        stx     MTMP
        lda     #CTITLE
        sta     FNRSEL+FH_TEND
        lda     #60
        sta     MTMP2
BRW1:   jsr     DFRAME
        lda     FNBTXG
        eor     MTMP
        bmi     BRW2
        dec     MTMP2
        bne     BRW1
BRW2:   rts

BSPACE: lda     #' '
BSP1:   sta     FNRSEL+FH_TCHR
        dex
        bne     BSP1
        rts
; BPIECE -- the pick screen's word at $10xx, X = xx.
BPIECE: stx     SPTR
        lda     #STGAME>>8
        sta     SPTR+1
        ldy     #0
BPC1:   jsr     FARB
        beq     BRW2
        sta     FNRSEL+FH_TCHR
        iny
        bne     BPC1
; Row 9's first column, each game's words centred.
GCOL:   DB      11,1,14,1,14,9,7,13,8,8,4,2

; ---------------------------------------------------------------------------
; BENDED -- after a match: say why, close, and offer the choice.
; The kernel first: BCLOSE waits frame by frame through DFRAME, which jumps
; into the 36-column kernel's banks, and coming out of a match it is off.
BENDED: jsr     FNARM
        jsr     BTITLE
; A match can end with a transaction still out (bank 2's state not IDLE). Its
; answer must land before the CLOSE is asked: the next sequence number is
; ACKSEQ + 1, and until then that is the one still in flight, so the old
; answer would be taken for the CLOSE's. A second at most.
        lda     #0
        sta     AUDV0
        lda     NB
        and     #NB_ST
        beq     BEN2
        lda     #60
        sta     STIMER
BEN1:   lda     FNACKS
        and     #1
        beq     BEN1A
        lda     #NB_PAR
BEN1A:  eor     NB
        and     #NB_PAR
        beq     BEN2
        jsr     DFRAME
        dec     STIMER
        bne     BEN1
BEN2:   lda     #0
        sta     NB
        jsr     BCLOSE
        lda     SERR
        cmp     #SE_LEFT
        bne     BE1
        SAYAT   7,9,STLEFTM,0
        jmp     BE2
BE1:    SAYAT   7,9,STLOST,0
BE2:    SAYAT   10,6,STAGAIN,CNOTE
        SAYAT   11,9,STALONE,CNOTE
; Wait for the button to be let go first, then for FIRE or RESET.
BE3:    jsr     DFRAME
        bit     INPT4
        bpl     BE3
        lda     SWCHB
        lsr     a
        bcc     BE3
BE4:    jsr     DFRAME
        bit     INPT4
        bpl     BE5
        lda     SWCHB
        lsr     a
        bcs     BE4
        jmp     BALONE
BE5:    lda     #SE_NONE
        sta     SERR
        jmp     BSAGAIN

; ---------------------------------------------------------------------------
; SAYI -- SAY, with what to say in the five bytes after the JSR.
SAYI:   pla
        sta     SPTR
        clc
        adc     #5
        tax
        pla
        sta     SPTR+1
        adc     #0
        pha
        txa
        pha
        ldy     #1
        lda     (SPTR),y
        pha
        iny
        lda     (SPTR),y
        sta     SCOL
        iny
        lda     (SPTR),y
        sta     SINK
        iny
        lda     (SPTR),y
        tax
        iny
        lda     (SPTR),y
        sta     SPTR+1
        stx     SPTR
        pla
        jmp     SAY

; ---------------------------------------------------------------------------
; BTITLE -- a fresh screen with the title on it, in the overscan it is called
; in: that frame's timer runs on.
BTITLE: jsr     DINIT
        jsr     K36NEW
        SAYAT   1,14,STTITLE,CTITLE
        SAYAT   2,10,STNET,0
        rts

; BBLANK -- the kernel off, this frame seen out, and a black one opened:
; clearing RAM for a game takes 30 lines, more than an overscan has.
BBLANK: lda     #0
        jsr     K36SET
        jsr     DINIT
BBL1:   bit     TIMINT
        bpl     BBL1
        jmp     BVSYNC

; BOPPNAME -- the opponent's name, centred on row 6, straight out of the
; reply window (START's bytes 3-10, NUL-padded).
BOPPNAME:
        lda     #6
        sta     FNRSEL+FH_TROW
        ldx     #0
BO1:    lda     FNRPLY+3,x
        beq     BO2
        inx
        cpx     #8
        bne     BO1
BO2:    stx     MTMP            ; the name's length
        txa
        eor     #$FF
        sec
        adc     #K36COL         ; 36 - length
        lsr     a
        tax
        beq     BO4
        lda     #' '
BO3:    sta     FNRSEL+FH_TCHR
        dex
        bne     BO3
BO4:    ldx     #0
BO5:    cpx     MTMP
        beq     BO6
        lda     FNRPLY+3,x
        sta     FNRSEL+FH_TCHR
        inx
        bne     BO5
BO6:    jmp     BROW

; ===========================================================================
; Transactions, paced by the display.
; ===========================================================================

; BBGO -- the tail's FNGO, a frame at a time. A = FNE* (0 = done).
; The next sequence number is the CARTRIDGE'S ACKSEQ + 1, never a counter of
; ours. NOTHING IS COUNTED IN X OR Y: DFRAME spends both.
BBGO:   lda     FNACKS
        clc
        adc     #1
        bne     BG1
        lda     #1              ; 0 is "never used"
BG1:    sta     FNSEQ
        ldx     #FR_SEQ
        jsr     FNRW
        lda     FNTMO
        sta     FNCNT
BG2:    lda     #QUANT
        sta     CSDLY
BG3:    jsr     DFRAME
        lda     FNACKS          ; published LAST, after the reply
        cmp     FNSEQ
        beq     BG5
        dec     CSDLY
        bne     BG3
        dec     FNCNT
        bne     BG2
        lda     #FNEWAIT
        rts
BG5:    lda     FNERR
        rts

; BGOOK -- launch; carry set if the cartridge AND the server said yes.
BGOOK:  jsr     BBGO
        cmp     #FNEOK
        bne     BGF
        jsr     FNACK
        cmp     #FNEOK
        bne     BGF
        sec
        rts
BGF:    clc
        rts

; BOPEN -- N: OPEN the room, read-write. The devicespec is "N:" and then the
; room's URL out of path buffer 1, or the baked endpoint if there is none.
BOPEN:  lda     #NETDEV
        ldx     #NCOPEN
        ldy     #2
        jsr     BREQ
        lda     #NMRDWR
        jsr     FNPB
        lda     #NTRNONE
        jsr     FNPB
        lda     #'N'
        sta     FNTX
        lda     #':'
        sta     FNTX
        lda     #PB_URL
        sta     FNRSEL+FH_PATHO
        jsr     PBLEN
        beq     BOP1
        lda     #FP_TXRAW       ; exactly what is in the buffer
        sta     FNRSEL+FH_PATHO
        jmp     BGOOK
BOP1:   ldx     #0
BOP2:   lda     UENDPT,x
        beq     BOP3
        sta     FNTX
        inx
        bne     BOP2
BOP3:   jmp     BGOOK

; BHELLO -- len, type, version, NTSC, and the name: the username if it is a
; plausible one, else the baked PLAYER. The relay cleans it up either way.
BHELLO: ldx     #NCWRITE
        jsr     BNREQ
        lda     #PB_NAME
        sta     FNRSEL+FH_PATHO
        jsr     PBLEN
        cmp     #NAMEMIN        ; through the carry: unsigned
        bcc     BHB
        cmp     #NAMEMAX+1
        bcs     BHB
        sta     MTMP            ; the username: MTMP2 = 1
        lda     #1
        bne     BH2
BHB:    lda     #DNAMELEN       ; the baked name: MTMP2 = 0. Its length is
        sta     MTMP            ;   loaded, not left in A by a STA (Combat
        lda     #0              ;   b3e8c57: a nameless FujiNet sent no name)
BH2:    sta     MTMP2
        lda     MTMP
        clc
        adc     #4              ; the WRITE's length: len, type, ver, tv, name
        ldx     #0
        jsr     FNPW
        lda     MTMP
        clc
        adc     #3              ; the len byte counts what follows it
        sta     FNTX
        lda     #WT_HELLO
        sta     FNTX
        lda     #WPROTO
        sta     FNTX
        lda     #0              ; NTSC
        sta     FNTX
        lda     MTMP2
        bne     BH4
        ldx     #0
BH3:    lda     DNAME,x
        sta     FNTX
        inx
        cpx     #DNAMELEN
        bne     BH3
        jmp     BGOOK
BH4:    lda     #FP_TXRAW       ; the name straight out of the buffer
        sta     FNRSEL+FH_PATHO
        jmp     BGOOK

; PBLEN -- the selected path buffer's length, 0 if it is 256 or more.
PBLEN:  lda     FNPLNH
        bne     PBL9
        lda     FNPLNL
        rts
PBL9:   lda     #0
        rts

; BNSTAT -- bytes waiting, in A (255 if more). Carry set if trustworthy.
; The parameters are (1, 0), each through FNPB as a size and a value.
BNSTAT: lda     #NETDEV
        ldx     #NCSTAT
        ldy     #2
        jsr     BREQ
        lda     #1
        jsr     FNPB
        lda     #0
        jsr     FNPB
        jsr     BGOOK
        bcc     BNSF
        lda     FNRPLY+NSDEVST  ; SUCCESS is 1: the only place a dead socket
        cmp     #1              ;   shows
        bne     BNSF
        lda     FNRPLY+NSAVHI
        bne     BNSBIG
        lda     FNRPLY+NSAVLO
        sec
        rts
BNSBIG: lda     #$FF
        sec
        rts
BNSF:   clc
        rts

; BSTART -- READ the eleven bytes of START. Carry set if it was one.
BSTART: ldx     #NCREAD
        jsr     BNREQ
        lda     #STARTLEN
        ldx     #0
        jsr     FNPW
        jsr     BGOOK
        bcc     BSF
        lda     FNRPLY+1
        cmp     #WT_START
        bne     BSF
        lda     FNRPLY+2
        and     #1
        sta     SROLE
        sec
        rts
BSF:    clc
        rts

; BCLOSE -- N: CLOSE, best effort.
BCLOSE: lda     #NETDEV
        ldx     #NCCLOSE
        ldy     #0
        jsr     BREQ
        jmp     BGOOK

; ---------------------------------------------------------------------------
; AKGET -- appkey (creator 1, app 1, key A) into path buffer X. A missing or
; empty key leaves the buffer empty, which is not a failure: the callers use
; a baked default.
AKGET:  stx     MTMP2
        pha
        lda     MTMP2           ; select and empty it first: a stale buffer
        sta     FNRSEL+FH_PATHO ;   is indistinguishable from a fresh one
        lda     #FP_RST
        sta     FNRSEL+FH_PATHO
        pla
        sta     CSDLY           ; the key, where FNBEG cannot reach it
        lda     #FNDEVF
        ldx     #FCAKOPN
        ldy     #0
        jsr     BREQ
        lda     #AKCREAT
        sta     FNTX
        lda     #0
        sta     FNTX            ; creator, high
        lda     #AKAPP
        sta     FNTX
        lda     CSDLY
        sta     FNTX            ; the key
        lda     #AKMRD
        sta     FNTX
        lda     #0
        sta     FNTX            ; THE RESERVED SIXTH BYTE: five leaves the
        jsr     BGOOK           ;   firmware waiting, and that is a timeout
        bcc     AK9
        lda     #FNDEVF
        ldx     #FCAKRD
        ldy     #0
        jsr     BREQ
        jsr     BGOOK
        bcc     AK8
        lda     FNRPLY+1        ; the length, little-endian; 256+ is not a key
        bne     AK8
        lda     FNRPLY
        beq     AK8
        sta     CSDLY
        ldx     #0
AK1:    lda     FNRPLY+2,x
        beq     AK8             ; a NUL ends it early
        sta     FNRSEL+FH_PATHC
        inx
        cpx     CSDLY
        bne     AK1
AK8:    lda     #FNDEVF
        ldx     #FCAKCLS
        ldy     #0
        jsr     BREQ
        jsr     BGOOK
AK9:    rts

DNAME:  DB      "PLAYER"
DNAMELEN EQU    6

        INCLUDE "endpoint.inc"
        INCLUDE "srdisp36.inc"

        ENDIF   ; SRSOLO=0

BOOTEND:
        IF      * > K36BACK
        FATAL   "bank 0 runs into $17FD, where the kernel comes back"
        ENDIF
        IF      SRSOLO=0
        ORG     K36BACK
        jmp     DLBACK
        ENDIF
        END
