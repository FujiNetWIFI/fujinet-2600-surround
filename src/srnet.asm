; srnet.asm -- bank 2: the network, in the two bands of a frame where Surround
; has nothing to draw or work out.
;
;   NETOS  the 16 solid lines under the board. The picture there is a constant,
;          so the CPU is free: the TICK BOUNDARY, then the transport.
;   NETVB  the vblank, once the game's logic is done, where stock spun on INTIM.
;
; A tick is four draws, counted in TCNT. At a boundary the next draw needs the
; relay's next record. If it is here, its bits become the sticks, the buttons
; and RESET, and the game runs. If not, the draw is repeated -- a STALL: bank 2
; does the VSYNC itself and goes straight back to the picture, so nothing in the
; game moves, not even its frame counter, and the collision latches see the same
; picture again.
;
; The records are the relay's and both consoles get the same ones, so both run
; the same game.
;
; THE STACK. The game's JSR LF000 has its return address in $FE-$FF, and $FD is
; the netcode's. Bank 2 moves S to the game's scratch cells and may call ONE
; deep; everything else is a macro or a jump.

        CPU     6502
        INCLUDE "vcs.inc"
        INCLUDE "fujinet.inc"
        INCLUDE "cfg.inc"
        INCLUDE "srdefs.inc"
        INCLUDE "tail.inc"

; NETOS's timer: it must run out inside the last solid line but one; a WSYNC
; then starts the last, where stock's RTS was. 16 alone runs out on that line's
; edge (261 and 262 lines, mixed) and 17 gives 262 every time; 16 and the 31
; cycles NETOS spends first put it in the middle.
OSTIM   EQU     16
; TIM64T ticks a transport step needs before it starts: 6 is 384 cycles.
GATE    EQU     6
; Frames with no record before the match is given up: about 4.3 s.
WDMAX   EQU     $FF

        ORG     $1000
        jmp     NETOS           ; N_OS
        jmp     NETVB           ; N_VB

; ===========================================================================
; NETOS -- from the tail's SBS, on the board's last line.
; ===========================================================================
NETOS:  lda     #$FF
        sta     WSYNC
        sta     PF0
        sta     PF1
        sta     PF2
        lda     #0
        sta     GRP0
        sta     GRP1
        sta     ENAM0           ; as stock's $F11B
        sta     ENAM1
        ldx     #6              ; 31 cycles: see OSTIM
NOS0:   dex
        bne     NOS0
        lda     #OSTIM
        sta     TIM64T
        ldx     #SPNET
        txs
        cld
; The local button, every draw, a stall's too: a press that comes and goes
; inside a tick is still a press.
        bit     INPT4
        bmi     NO1
        lda     FLG
        ora     #F_LATCH
        sta     FLG
NO1:
; This draw, unless it was a stall's, is one more of the match; and a RESET has
; been seen by the game and is over.
        lda     FLG
        and     #F_STALL
        bne     NO2
        inc     TCNT
        lda     FLG
        ora     #F_NRST
        sta     FLG
NO2:    lda     FLG
        and     #(~F_STALL)&$FF
        sta     FLG
        lda     TCNT
        and     #3
        beq     BOUND
        jmp     NOSX

; ---------------------------------------------------------------------------
; BOUND -- the tick boundary. Its first half once, however long it stalls.
BOUND:  lda     FLG
        and     #F_PREP
        beq     BD0
        jmp     BD2
BD0:
        IF      SRSOLO=0
; THE HASH. It takes in the last one, so two games that ever parted stay
; parted; the players, the crash, the scores and the step clock; and two bytes
; of the board, a different two each tick, all of it every 64.
        lda     HASH
        asl     a
        adc     $EF             ; the players: X, X, Y, Y
        eor     $F0
        adc     $ED
        eor     $EE
        adc     $FB             ; the crash
        eor     $EC             ; the step clock
        adc     $F6             ; the scores
        eor     $F7
        sta     HASH
        lda     TCNT
        lsr     a
        lsr     a
        tax
        lda     HASH
        eor     $80,x
        adc     $80+36,x
        sta     HASH
; THE CAPTURE. SWCHA's high nibble, the left port, into bits 5-2.
        lda     SWCHA
        lsr     a
        lsr     a
        ora     #$41            ; bit 6, and RESET not pressed
        and     #$7D
        sta     T1
        lda     EPOCH
        and     #EP_BIT
        ora     T1
        sta     T1
        lda     FLG
        and     #F_LATCH
        bne     CP1
        lda     T1
        ora     #$80
        sta     T1
CP1:
; RESET is a rematch: only once somebody has ten ($F8 = $0F).
        lda     $F8
        cmp     #$0F
        bne     CP2
        lda     SWCHB
        lsr     a
        bcs     CP2
        lda     T1
        and     #$FE
        sta     T1
CP2:
; A capture still waiting to go is never written over: this one is news again
; at the next boundary, and a tap stays latched until then.
        lda     FLG
        and     #F_WPEND
        bne     CP9
; News is a change, a stall to own up to (the relay sizes its buffer by them),
; or every eighth tick, for the hash.
        lda     FLG
        and     #F_STLD
        bne     CP3
        lda     TCNT
        and     #$1C
        beq     CP3
        lda     T1
        cmp     PEND
        beq     CP4
CP3:    lda     T1
        sta     PEND
        lda     FLG
        ora     #F_WPEND
        sta     FLG
CP4:    lda     FLG
        and     #(~F_LATCH)&$FF
        sta     FLG
CP9:
        ENDIF
        lda     FLG
        ora     #F_PREP
        sta     FLG

BD2:    lda     NB
        and     #NB_NV
        beq     BDSTL
        lda     NREC
        and     #RB_TICK
        beq     BDCTL
; The tick's record.
        lda     NB
        and     #(~(NB_NV|$80))&$FF
        sta     NB
        lda     FLG
        and     #(~($80|F_PREP|F_NRST))&$FF
        sta     FLG
        lda     NREC
        asl     a               ; C fire 0, N fire 1, bit 6 not-RESET
        sta     T1
        lda     FLG
        bcc     BD3
        ora     #$80
BD3:    bit     T1
        bvc     BD4
        ora     #F_NRST
BD4:    sta     FLG
        bit     T1
        bpl     BD5
        lda     NB
        ora     #$80
        sta     NB
BD5:    lda     NSTK
        sta     STK
        lda     #0
        sta     NSTK            ; from here it counts the wait
        jmp     NOSX

; No record: a stall.
BDSTL:  lda     FLG
        ora     #F_STALL|F_STLD
        sta     FLG
        lda     NSTK
        cmp     #WDMAX
        beq     BDGONE
        inc     NSTK
        jmp     NOSX
BDGONE: lda     #SE_LOST
LEAVE:  sta     SERR
        jsr     OSWAIT          ; bank 0 starts a frame there
        jmp     TOBOOTL

; A control record. It is used up and the boundary is not: a stall, unless it
; is GO.
BDCTL:  lda     NB
        and     #(~NB_NV)&$FF
        sta     NB
        ldx     NSTK            ; the argument
        lda     #0
        sta     NSTK
        lda     FLG
        ora     #F_STALL
        sta     FLG
        lda     NREC
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        cmp     #WC_SYNC
        beq     BDSYN
        cmp     #WC_SC0
        beq     BDSC0
        cmp     #WC_SC1
        beq     BDSC1
        cmp     #WC_GO
        beq     BDGO
        cmp     #WC_LEFT
        bne     BDBAD
        lda     #SE_LEFT
        bne     LEAVE
BDBAD:  lda     #SE_PROTO
        bne     LEAVE
; A REPAIR. The hashes parted, and the relay stopped both consoles at this
; record. The host sends its scores, both take them, and the round is played
; again from its start: the board is cleared by that, and the players put back
; where the TIA has to have them, which no copy of RAM could do.
BDSYN:  cpx     #1
        bne     NOSX
        lda     FLG
        ora     #F_SNAPD
        sta     FLG
        bne     NOSX
BDSC0:  stx     $F6
        jmp     NOSX
BDSC1:  stx     $F7
        jmp     NOSX
BDGO:   lda     #0
        sta     TCNT
        sta     HASH
        lda     EPOCH
        eor     #EP_BIT
        sta     EPOCH
        lda     FLG             ; not a stall: the round's first draw counts
        and     #(~(F_STALL|F_PREP|F_WPEND|F_SNAPD))&$FF
        ora     #F_NRST
        sta     FLG
        lda     #IW_IDLE        ; whatever is held is news again
        sta     PEND
        ldx     #$FF            ; the game is on, unless somebody has ten
        lda     $F6
        cmp     #$10
        beq     BDG1
        lda     $F7
        cmp     #$10
        bne     BDG2
BDG1:   ldx     #$0F
BDG2:   stx     $F8
        jsr     OSWAIT
        jsr     VSYNCS
        jmp     TOROUND         ; which sets S itself

; ---------------------------------------------------------------------------
; NOSX -- the rest of the band is the transport's; then out: back to the game
; at the end of the picture, or a stall's VSYNC and the picture again.
NOSX:
        IF      SRSOLO=0
        jsr     NWAIT
        ENDIF
        jsr     OSWAIT
        lda     FLG
        and     #F_STALL
        bne     NOSS
        ldx     #SPGAME
        txs
        jmp     TORTS
NOSS:   jsr     VSYNCS
        lda     #0              ; stock's logic does this ($F60A): without it the
        sta     PF0             ;   solid lines go on above the score
        sta     PF1
        sta     PF2
        jmp     NETVB

OSWAIT: bit     TIMINT
        bpl     OSWAIT
        sta     WSYNC
        rts

; VSYNCS -- stock's $F122, instruction for instruction, less its counters.
VSYNCS: lda     #$2A
        sta     HMCLR
        sta     WSYNC
        sta     VBLANK
        sta     VSYNC
        sta     TIM8T
VSW:    lda     INTIM
        bne     VSW
        sta     WSYNC
        sta     VSYNC
        lda     #$28
        sta     TIM64T
        rts

; ===========================================================================
; NETVB -- the vblank's spin: transport while the timer allows, then stock's
; wait. S is the game's again and A = 0 on the way out.
; ===========================================================================
NETVB:
        IF      SRSOLO=0
        ldx     #SPNET
        txs
        jsr     NWAIT
        ENDIF
        ldx     #SPGAME
        txs
NVW:    lda     INTIM
        bne     NVW
        jmp     TOVBRET

        IF      SRSOLO=0
; ===========================================================================
; The transport: a WRITE of this console's input when it is news, READs of the
; records, STATUS when it does not know what is waiting. One bounded step at a
; time.
; ===========================================================================

; RW reg -- register reg = A: arm (data ignored), then commit.
RW      MACRO   reg
        sta     FNRSEL+reg
        sta     FNCMT
        ENDM

; BEGIN cmd,npar -- device N1:, the command, the parameter count, TX rewound.
BEGIN   MACRO   cmd,npar
        lda     #NETDEV
        RW      FR_DEV
        lda     #cmd
        RW      FR_CMD
        lda     #npar
        RW      FR_NPAR
        lda     #0
        RW      FR_DRST
        ENDM

; NWAIT -- steps while the band lasts. The timer's EXPIRY is tested before its
; value: past the underflow INTIM reads large again, which is what this loop
; takes for room.
NWAIT:  bit     TIMINT
        bmi     NW9
        lda     INTIM
        cmp     #GATE
        bcs     NSTEP
NW9:    rts

; Each step ends with a jump back to NWAIT.
NSTEP:  lda     NB
        and     #NB_ST
        beq     NSIDLE
        jmp     NSACK

; ---------------------------------------------------------------------------
; IDLE -- what next. The next record first: it is what the next boundary waits
; on, and a WRITE ahead of it was the one thing that made a slow cart stall
; (Basketball's bk_sim.py).
NSIDLE: lda     NB
        and     #NB_NV
        bne     NI1
        lda     NB
        and     #NB_BL
        beq     NI1
        jmp     NIR
NI1:    lda     FLG
        and     #F_SNAPD
        beq     NI2
        jmp     NISNAP
NI2:    lda     FLG
        and     #F_WPEND
        bne     NIW
        lda     NB              ; nothing known waiting: ask
        and     #NB_BL
        beq     NIS
        rts                     ; nothing to do in this band

; STATUS: parameters (1, 0), each a size byte and a value.
NIS:    BEGIN   NCSTAT,2
        lda     #1
        sta     FNTX
        sta     FNTX
        sta     FNTX
        lda     #0
        sta     FNTX
        lda     #NS_SACK
        jmp     LAUNCH

; WRITE: len, type, stamp, wire, hash, status.
NIW:    BEGIN   NCWRITE,1
        lda     #2
        sta     FNTX
        lda     #6
        sta     FNTX
        lda     #0
        sta     FNTX
        lda     #5
        sta     FNTX
        lda     #WT_INPUT
        sta     FNTX
        lda     TCNT
        lsr     a
        lsr     a
        sta     FNTX
        lda     PEND
        sta     FNTX
        lda     HASH
        sta     FNTX
; status: bits 0-2 records known waiting, bit 5 stalled since the last WRITE.
        lda     NB
        and     #NB_BL
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        sta     T1
        lda     FLG
        and     #F_STLD
        ora     T1
        sta     FNTX
        lda     FLG
        and     #(~(F_STLD|F_WPEND))&$FF
        sta     FLG
        lda     #NS_WACK
        jmp     LAUNCH

; The host's scores.
NISNAP: BEGIN   NCWRITE,1
        lda     #2
        sta     FNTX
        lda     #4
        sta     FNTX
        lda     #0
        sta     FNTX
        lda     #3
        sta     FNTX
        lda     #WT_SNAP
        sta     FNTX
        lda     $F6
        sta     FNTX
        lda     $F7
        sta     FNTX
        lda     FLG
        and     #(~F_SNAPD)&$FF
        sta     FLG
        lda     #NS_WACK
        jmp     LAUNCH

; READ: one record, two bytes.
NIR:    BEGIN   NCREAD,1
        lda     #2
        sta     FNTX
        sta     FNTX
        lda     #0
        sta     FNTX
        lda     #NS_RACK
; LAUNCH -- commit, to state A. The sequence number is the CARTRIDGE'S ACKSEQ + 1,
; never a counter of ours; past $FF it goes to 2, not 1, so that it always
; changes parity, and one bit is enough to know the answer by.
LAUNCH: sta     T1
        lda     NB
        and     #(~(NB_ST|NB_PAR))&$FF
        ora     T1
        sta     NB
        ldx     FNACKS
        inx
        bne     LA1
        ldx     #2
LA1:    txa
        and     #1
        beq     LA2
        lda     NB
        ora     #NB_PAR
        sta     NB
LA2:    txa
        RW      FR_SEQ
LADONE: jmp     NWAIT

; ---------------------------------------------------------------------------
; The answers. ACKSEQ is published last, after the reply, its length and the
; error, so once it has the parity all of it is readable.
NSACK:  lda     FNACKS
NSCMP:  and     #1
        beq     NA1
        lda     #NB_PAR
NA1:    eor     NB
        and     #NB_PAR
        beq     NA2
        jmp     NWAIT
NA2:    lda     NB
        and     #NB_ST
        cmp     #NS_SACK
        beq     NSSACK
        cmp     #NS_RACK
        beq     NSRACK
; A WRITE. One that failed goes again: the stick, or a stall, is news until
; the relay has it; the scores, until GO.
        lda     FNERR
        beq     NIDLE
        lda     FLG
        ora     #F_WPEND
        sta     FLG
; A failed step: forget what was thought to be waiting. A dead connection shows
; as records that never come, and BOUND's count gives up on it.
NFAIL:  lda     NB
        and     #(~(NB_BL|NB_ST))&$FF
        sta     NB
        jmp     NWAIT
NIDLE:  lda     NB
        and     #(~NB_ST)&$FF
        sta     NB
        jmp     NWAIT

NSSACK: lda     FNERR
        bne     NFAIL
        lda     FNRPLY+NSDEVST  ; nDevStatus_t: SUCCESS is 1
        cmp     #1
        bne     NFAIL
        lda     FNRPLY+NSAVHI
        bne     NSA2
        lda     FNRPLY+NSAVLO
        lsr     a               ; bytes to records
        bne     NSA1
; Nothing waiting. If the relay has hung up, nothing will: give up now.
        lda     FNRPLY+NSCONN
        bne     NFAIL           ; (nothing known waiting, and IDLE)
        lda     NB
        and     #NB_NV
        bne     NFAIL           ; NSTK holds a record, not the count
        lda     #WDMAX
        sta     NSTK
        bne     NFAIL
NSA1:   cmp     #7
        bcc     NSA3
NSA2:   lda     #7
NSA3:   asl     a
        asl     a
        asl     a
        asl     a
        sta     T1
        lda     NB
        and     #(~(NB_BL|NB_ST))&$FF
        ora     T1
        sta     NB
        jmp     NWAIT

NSRACK: lda     FNERR
        bne     NFAIL
        lda     FNRXLO
        cmp     #2
        bne     NFAIL
        lda     NREC
        and     #$0F
        sta     NREC
        lda     FNRPLY
        and     #$F0
        ora     NREC
        sta     NREC
        lda     FNRPLY+1
        sta     NSTK
        lda     NB
        and     #(~NB_ST)&$FF
        ora     #NB_NV
        sec
        sbc     #$10            ; one fewer known waiting (it was nonzero)
        sta     NB
        jmp     NWAIT

        ENDIF   ; SRSOLO=0

        IF      * > $17FF
        FATAL   "bank 2 is full"
        ENDIF
        END
