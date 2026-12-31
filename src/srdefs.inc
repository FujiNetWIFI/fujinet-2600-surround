; srdefs.inc -- networked Surround's equates: banks, the netcode's RAM, the
; wire. No TIA or RIOT names: bank 1 is DiStella's source, with its own.

; ---------------- banks ----------------
BANKBOOT EQU    0               ; boot, session, k36 screens
BANKGAME EQU    1               ; the stock game plus tools/patches.py
BANKNET EQU     2               ; the two network bands, the tick boundary
BANKSTOK EQU    3               ; the stock game, verbatim: LOCAL PLAY
BANKTEXT EQU    4               ; the screens' words
NBANKS  EQU     7               ; 7 + the fixed half = 16K

; The stock game's addresses, as the banks map it ($F000 = $1000 on a 6507).
G_DRAW  EQU     $1000           ; the vblank's spin, then the picture
G_VBRET EQU     $1005           ; after the spin, A = 0
G_LINE  EQU     $10B2           ; the board's line loop
G_COLD  EQU     $1394           ; START
G_MAIN  EQU     $1437           ; the main loop, after its JSR LF000
G_ROUND EQU     $1475           ; a new round

; Bank 2's fixed entries.
N_OS    EQU     $1000           ; the solid lines under the board
N_VB    EQU     $1003           ; the vblank's spin

; ---------------- the netcode's RAM ----------------
; The board is $80-$E3. The game's own cells follow, and in a two-player match
; it leaves $E9-$EB (the computer player's), $F4, $F5, $FA and $FD alone once
; patches.py's CELLS are in. That, a nibble of $F9 and a bit of $F1 is all of it.
FLG     EQU     $E9             ; bit 7 the left player's fire (1 = up), F_*
NB      EQU     $EA             ; bit 7 the right player's fire, NB_*
STK     EQU     $EB             ; this tick's sticks, as SWCHA has them
HASH    EQU     $F4             ; the match so far, hashed at each boundary
TCNT    EQU     $F5             ; draws: bits 0-1 the frame of the tick, 2-7
                                ;   the tick, which stamps the hash
NSTK    EQU     $FA             ; the next record's second byte; with no next
                                ;   record, the frames waited for one
PEND    EQU     $FD             ; the wire byte last captured (sent or due)
NREC    EQU     $F9             ; bits 4-7 the next record's first byte; the
                                ;   game's number is in the rest
EPOCH   EQU     $F1             ; bit 1 (EP_BIT): which side of a repair
EP_BIT  EQU     $02
; $E5-$E8 are the game's scratch, dead whenever bank 2 is in: two temporaries,
; and two bytes of stack ($E7-$E8). Bank 2 calls ONE deep.
T1      EQU     $E5
T2      EQU     $E6
SPNET   EQU     $E8
SPGAME  EQU     $FD             ; S inside the game's JSR LF000, always

F_NRST  EQU     $01             ; RESET is NOT pressed (stock's sense)
F_PREP  EQU     $02             ; this boundary's capture is done
F_WPEND EQU     $04             ; PEND is waiting to be written
F_LATCH EQU     $08             ; fire was pressed since the last capture
F_STALL EQU     $10             ; the draw under way is a stall's
F_STLD  EQU     $20             ; stalled since the last WRITE
F_SNAPD EQU     $40             ; the relay is owed the scores

NB_ST   EQU     $03             ; the transport's state, NS_*
NB_PAR  EQU     $04             ; the parity of the ACKSEQ it waits for
NB_NV   EQU     $08             ; NREC and NSTK hold the next record
NB_BL   EQU     $70             ; records known waiting, 0-7
NS_IDLE EQU     0
NS_WACK EQU     1
NS_SACK EQU     2
NS_RACK EQU     3

; ---------------- the wire ----------------
; Console -> relay: frames, len (counting what follows), type, payload.
WT_HELLO EQU    $01             ; version, tv, name
WT_START EQU    $05             ; relay -> console: role, the opponent
WT_INPUT EQU    $06             ; stamp, wire, hash, status
WT_SNAP EQU     $07             ; the host's scores, for a repair
WT_PICK EQU     $08             ; the host's game (0-11), and 1 to start it
WPROTO  EQU     1
; INPUT's wire byte: bit 7 fire, bit 6 1, bits 5-2 right left down up, all 1 =
; not pushed; bit 1 the epoch; bit 0 RESET (1 = not pressed).
IW_IDLE EQU     $FD
; Relay -> console after START: two-byte records.
;   a tick:    [fire0 fire1 nreset 1 0000][SWCHA]
;   a control: [code<<5, bit 4 clear][argument]
RB_TICK EQU     $10
RB_NRST EQU     $20
WC_LEFT EQU     1               ; the opponent has gone
WC_SYNC EQU     2               ; a repair: freeze. 1 = you send the scores
WC_SC0  EQU     3               ; the left score
WC_SC1  EQU     4               ; the right one
WC_GO   EQU     5               ; play the round again from the start
WC_PICK EQU     6               ; before the match: the game, bit 7 = begin

; Why a session or a match ended (SERR).
SE_NONE EQU     0
SE_LOST EQU     1               ; no record for ~4 s, or the relay hung up
SE_LEFT EQU     2               ; the opponent left
SE_PROTO EQU    3               ; a record this build does not know
SE_NONET EQU    4               ; nothing to connect with, or it failed

; ---------------- the session's RAM ----------------
; Bank 0 runs before a match and after one: the board's cells are its own. It
; must leave NB alone until it has seen the last transaction in (BENDED).
FNDEV   EQU     $C0             ; a transaction's device, command, parameter
FNCMD   EQU     $C1             ;   count (the tail's FNBEG reads them)
FNNPR   EQU     $C2
FNTMO   EQU     $C3             ; timeout in ~0.57 s quanta
FNCNT   EQU     $C4
FNSEQ   EQU     $C5
CSDLY   EQU     $C6
MFRAME  EQU     $C7             ; frames, 16 bits
MFRAMEH EQU     $C8
MTMP    EQU     $C9
MTMP2   EQU     $CA
K36PAR  EQU     $CB             ; the 36-column kernel's frame parity
SAVSP   EQU     $CC             ; S, while the kernel owns it
SROLE   EQU     $CD             ; 0 left (the host), 1 right
SERR    EQU     $CE             ; why the session ended
SPTR    EQU     $CF             ; a string's address, 2 bytes
SGAME   EQU     $D1             ; the game picked, 0-11
SHELD   EQU     $D2             ; the pick screen: what is held, a debounce
SCOL    EQU     $D3             ; SAY: the column the text starts at
SINK    EQU     $D4             ; SAY: the ink, 0 = white
STIMER  EQU     $D5             ; a screen's frame countdown
SGO     EQU     $D6             ; the pick screen: 1 = begin
SDUE    EQU     $D7             ; the pick screen: a PICK is owed the relay

; Bank 0's fixed entries.
B_COLD  EQU     $1000           ; power-on
B_LEAVE EQU     $1003           ; a match ended: SERR says why

; ---------------- the session's constants ----------------
SRAPPKEY EQU    31              ; $1F: the room's URL, written by the Lobby
AKNAMEK EQU     0               ; the FujiNet's username
PB_NAME EQU     5               ; FP_SEL0: path buffer 0, the username
PB_URL  EQU     6               ; FP_SEL1: path buffer 1, the room's URL
NAMEMIN EQU     2
NAMEMAX EQU     8
STARTLEN EQU    11              ; len, type, role, opponent(8)
QUANT   EQU     34              ; frames per FNTMO quantum (~0.57 s)
