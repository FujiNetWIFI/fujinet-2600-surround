; srtail.asm -- the fixed half: the bank trampolines, the shared transaction
; helpers, and the cold stub.
;
; $1800-$1F1F is the cartridge's mailbox and the cartridge paints it; the
; client owns $1F20-$1FFB and the vectors. Everything here must be where it
; cannot move: the store that switches bank is the LAST instruction fetched
; from the old bank, so the jump after it has to be in the fixed half.

        CPU     6502
        INCLUDE "vcs.inc"
        INCLUDE "fujinet.inc"
        INCLUDE "cfg.inc"
        INCLUDE "srdefs.inc"

        ORG     FNTAIL

; ---------------------------------------------------------------------------
; SRGOTO -- select bank A and enter it at $1000 with a fresh stack.
; `sta FNRSEL,x`: the base's low byte is $00, so the index never carries and
; the dummy read STA abs,X makes lands on the written address.
SRGOTO: ldx     #$FF            ; a switch is a jump: nothing returns through
        txs                     ;   one, so the stack starts again here
; KGO -- the same switch WITHOUT the reset: the text screens' way into the
; 36-column kernel's banks, with S already the kernel's (srdisp36.inc).
KGO:    clc
        adc     #FH_BANK
        tax
        sta     FNRSEL,x
        jmp     $1000
        IF      KGO<>SRGOTO+3
        FATAL   "KGO must be SRGOTO+3"
        ENDIF

; ---------------------------------------------------------------------------
; The game's ways out of bank 1 and back. One store each: FH_BANK is in the
; one-shot half of the control page, so the data is ignored.
TONETOS: sta    FNRSEL+FH_BANK+BANKNET
        jmp     N_OS
TONETVB: sta    FNRSEL+FH_BANK+BANKNET
        jmp     N_VB
; SBS -- bank 1's line loop, at stock's CPY #$E8: another line of the board, or
; the solid lines under it, which are bank 2's.
SBS:    cpy     #$E8
        bcs     TONETOS
        jmp     G_LINE
; Back to bank 1: the picture, the game after its picture, a new round.
TOVBRET: sta    FNRSEL+FH_BANK+BANKGAME
        jmp     G_VBRET
TORTS:  sta     FNRSEL+FH_BANK+BANKGAME
        rts
TOROUND: sta    FNRSEL+FH_BANK+BANKGAME
        jmp     G_ROUND
; Into a match's first picture; into local play; out to bank 0's screens.
TOSTART: sta    FNRSEL+FH_BANK+BANKGAME
        jmp     G_DRAW
TOSTOCK: sta    FNRSEL+FH_BANK+BANKSTOK
        jmp     G_COLD
TOBOOTL: sta    FNRSEL+FH_BANK+BANKBOOT
        jmp     B_LEAVE

; FARB -- A = byte Y of the string at SPTR, in the words' bank, for bank 0.
; Z set at its end.
FARB:   sta     FNRSEL+FH_BANK+BANKTEXT
        lda     (SPTR),y
        sta     FNRSEL+FH_BANK+BANKBOOT
        cmp     #0
        rts

; ---------------------------------------------------------------------------
; FNRW -- register X = A: arm (data ignored), then commit.
FNRW:   sta     FNRSEL,x
        sta     FNCMT
        rts

; FNARM -- open the decode gate: two stores carrying two values, in order.
FNARM:  lda     #FNAM1
        sta     FNRSEL+FH_ARM1
        lda     #FNAM2
        sta     FNRSEL+FH_ARM2
        rts

; FNCHK -- Z set if a FujiNet cartridge is answering.
FNCHK:  lda     FNMAG0
        cmp     #'F'
        bne     FNCHK1
        lda     FNMAG1
        cmp     #'N'
FNCHK1: rts

; FNBEG -- begin a transaction described by FNDEV / FNCMD / FNNPR (session
; cells). Rewinds the TX stream last, so parameters may follow at once.
FNBEG:  lda     #16             ; ~9 s: longer than the cart's own 5 s, so a
        sta     FNTMO           ;   real timeout is reported as ITS error
        lda     FNDEV
        ldx     #FR_DEV
        jsr     FNRW
        lda     FNCMD
        ldx     #FR_CMD
        jsr     FNRW
        lda     FNNPR
        ldx     #FR_NPAR
        jsr     FNRW
        lda     #0
        ldx     #FR_DRST
        jmp     FNRW

; FNPB -- a one-byte parameter, value A: a size byte, then the value.
FNPB:   pha
        lda     #1
        sta     FNTX
        pla
        sta     FNTX
        rts

; FNPW -- a two-byte parameter, A low, X high.
FNPW:   pha
        lda     #2
        sta     FNTX
        pla
        sta     FNTX
        txa
        sta     FNTX
        rts

; FNACK -- 0 if the server said ACK, FNENAK if NAK.
FNACK:  lda     FNRCMD
        cmp     #$06
        beq     FNACK1
        lda     #FNENAK
        rts
FNACK1: lda     #FNEOK
        rts

; ---------------------------------------------------------------------------
; SRCOLD -- power-on. The 2600's RESET is a switch the game reads, not a CPU
; reset, so this runs once: arm the mailbox and enter bank 0.
SRCOLD: sei
        cld
        ldx     #$FF
        txs
        jsr     FNARM
        lda     #BANKBOOT
        jmp     SRGOTO

        ORG     $1FFC
        DW      SRCOLD
        DW      SRCOLD

        END
