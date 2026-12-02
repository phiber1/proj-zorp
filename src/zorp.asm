; zorp.asm: PLANET ZORP!, a "stuff coming at you" game, on an unmodified
; MC-10 with Tandy's 16K pack (build/zorp.c10: CLOADM, then EXEC).
;
; Three bands a frame, the VDG's mode changed by the timer's output
; compare interrupt (see the engine's bench/split.asm for how and why):
;
;   scanlines   0-119   CG6 (128x120, 4 colors): the sky and the action
;   scanlines 120-179   the ground: SG6, five character rows
;   scanlines 180-191   one row of text: the status line
;
; and a fourth event just after the status line, back to CG6 for the
; border: the 6847's border is black in text and semigraphics but green
; in CG6, and the last mode set holds through the bottom border, the
; vertical blank and the top border, so the picture is framed in green.
; 3840 + 160 + 32 = 4032 bytes, inside the 4K the VDG sees.
;
; The ground: bands in a road narrowing toward the horizon, spaced in
; perspective, streaming toward you at your speed.  SG6 (the MC-10's GM2,
; also the VDG's INT/EXT): blocks of 4 scanlines, one color a band of the
; four (CSS 0: blue, red; CSS 1: magenta, orange), a different one each
; WAVE.  SG6 has no legible text, so the status line is a band of
; its own, in text mode.  The ground is rewritten while the beam is in the
; CG6 band, the sprites while it's out of it, so nothing tears.
;
; The game: PLAYER 1, then WAVE 1.  Your ship from behind, and aliens
; three at a time, flying on their own in three dimensions (see "the
; physics"), looping and diving, firing at you.  Faster than an alien, you
; close in and it grows; slower, it gets away toward the horizon (and must
; still be run down).  Upon you dead ahead, or hit by its shot, you crash;
; elsewhere it zips past and comes back.  A WAVE (the code's "level") is a
; quota of aliens, 6 (later 9), coming in threes; when all are shot down,
; your ship speeds up, pulls away shrinking, and swoops up off the top,
; to the next WAVE.  Every fourth WAVE the mothership hovers over the sky
; instead (see "the mothership's stage").  Sound: the engine's noise (quicker as you speed
; up); a zap as you fire, a burst as an alien goes, a bloop as a bomb
; drops, a crash; doot-doot dooooo (player one, ready) at each start; a
; chime as a WAVE's last alien goes, a whoosh as you blast off.  (tools/bigspr.py makes the sprites, compiled to straight-line
; stores, each with its erasing; tools/roadgen.py the road.)
;
; First a title screen; SPACE starts the timer (so where its events fall
; in the picture is down to that moment).  Then the picture is put in
; place: the band under the CG6 band shows text, and its top row says
; what to do (if the switch to it comes too soon, the CG6 band's rows,
; which hold text for this, show there: HIT S; too late, the band's own
; later rows: HIT A; right, its first: PRESS SPACE).
;   A / S   up / down: a scanline a tap; held, as a key repeats, a
;           scanline a frame (after REP_WAIT frames), four (after REP_FAST)
;   W / Z   up / down one scanline a press
;   SPACE   done: the game
; Only whole scanlines matter: the lines where the switches fall look the
; same either side of them (a red horizon, $FF in CG6 and SG6 alike; the
; ground's last block row black, the same in SG6 and in the status line's
; mode; the border's switch a scanline past the status line), so a
; switch anywhere in its scanline is unseen.
; Then:
;   W / Z   throttle: faster / slower (to backwards, a little); the
;           top speed 96, backwards 32
;   A / S   the ship left / right (kept over the road's top)
;   SPACE   fire
;   1-5     the top speed: 64, 80, 96, 112, 128 (for choosing one)
;   V       the level's end at once (a test build only)
; (The picture is put in place once, at the start.)

#include "layout.inc"

LINE_CYCLES     equ     57
REP_WAIT        equ     20              ; calibration: frames before A / S
REP_FAST        equ     50              ; ... repeat, and go four times as fast
MODE_CG6        equ     VDG_AG|VDG_GM2|VDG_GM1
MODE_TEXT       equ     0
MODE_SG6        equ     VDG_GM2
TOP_LINES       equ     120
GND_LINES       equ     60
GROUND          equ     SCREEN+TOP_LINES*32     ; 5 rows of 32
SCORE           equ     GROUND+5*32             ; the status line
#if MEM_20K
ISR             equ     $8AAA           ; sp_isr runs here: the ROM's hook
                                        ; ... is then JMP $8AAA (7E 8A AA):
                                        ; ... on the blue sky, 5 pixels show
SCR_HOOK        equ     VEC_HOOK        ; (the hook, in the screen)
#else
ISR             equ     $A000           ; (MCX32-SD: the hook is at $0206,
                                        ; ... off the screen)
SCR_HOOK        equ     $0206
#endif
HORIZON         equ     TOP_LINES-1     ; the horizon: the CG6 band's last
                                        ; ... scanline, on the ground
MINSP           equ     -32             ; speed: ground units a frame (a
                                        ; ... band and a gap are 512)
AL_GLIDE        equ     3               ; an alien's most across or up a frame
START_SP        equ     24              ; your speed at a start (rolling)
AL_VMIN         equ     -24             ; an alien's speeds ahead
AL_VMAX         equ     72

                org     CODE

start:
                sei
                lds     #STACK_TOP
                ldx     #BSS            ; the variables all 0 (BASIC leaves
st_b0:          clr     0,x             ; ... its stack and strings there:
                inx                     ; ... an object's old place would
                cpx     #BSS_END        ; ... be a wild jump)
                bne     st_b0
                ldaa    #$A5            ; (the noise's shift register: never
                staa    sp_nrnd         ; ... 0, or it stays 0: silence)
                ldaa    #$7E            ; at ISR: JMP sp_isr
                staa    ISR
                ldx     #sp_isr
                stx     ISR+1
                ldx     VEC_OCF         ; the ROM's hook: JMP ISR
                stx     sp_hook
                ldaa    #$7E
                staa    0,x
                ldd     #ISR
                std     1,x
                clr     sp_phase
                clr     sp_frame
                ldaa    #$7E            ; (JMP, for the sprites)
                staa    sp_jmp
                clr     sp_kprev
                ldd     #96             ; (the top speed)
                std     sp_maxsp
                ldd     #0
                std     sp_speed
                std     sp_pos
                ldaa    #MODE_CG6       ; the bands' modes
                staa    sp_modes
                ldaa    #MODE_TEXT
                staa    sp_modes+1
                staa    sp_modes+2
                ldaa    #MODE_CG6       ; (the border)
                staa    sp_modes+3
                jsr     title           ; the title: the timer starts on a
                                        ; ... key, so where its events fall
                                        ; ... in the picture is chance
                ldd     FRC             ; the first event soon
                addd    #1000
                std     sp_dnext
                std     OCR
                ldaa    TCSR            ; (clear a stale flag)
                ldd     OCR
                std     OCR
                ldaa    #TCSR_EOCI
                staa    TCSR
                cli

; ---------------------------------------------------------- calibration
calib:          ldaa    #MODE_TEXT      ; the ground band in text
                staa    sp_modes+1
                jsr     cal_pic
                ldaa    #$40            ; (dark text on green)
                staa    sp_inv
                ldx     #GROUND         ; its rows (and two past the band):
                ldd     #s_cal          ; ... how to
                jsr     text
                clr     sp_held
cl_loop:        jsr     wait_frame
                jsr     kbd_read
                ldaa    joy
                bita    #J_FIRE
                beq     cl_f0
                jmp     play
cl_f0:          anda    #J_LEFT|J_RIGHT
                bne     cl_f1
                clr     sp_held
                ldaa    #'W'            ; W / Z: one scanline a press
                ldab    #$01
                jsr     press
                bcc     cl_g1
                ldd     #-LINE_CYCLES
                bra     nudge
cl_g1:          ldaa    #'Z'
                ldab    #$02
                jsr     press
                bcc     cl_g2
                ldd     #LINE_CYCLES
                bra     nudge
cl_g2:          bra     cl_loop
                clr     sp_held
                bra     cl_loop
cl_f1:          inc     sp_held         ; (frames held: to 255)
                bne     cl_f2
                dec     sp_held
cl_f2:          ldab    sp_held         ; (as a key repeats: a scanline at
                ldx     #LINE_CYCLES    ; ... once, then after REP_WAIT
                cmpb    #1              ; ... frames a scanline a frame,
                beq     cl_f3           ; ... four after REP_FAST)
                cmpb    #REP_WAIT
                bcs     cl_g3
                cmpb    #REP_FAST
                bcs     cl_f3
                ldx     #4*LINE_CYCLES
cl_f3:          stx     sp_t
                bita    #J_LEFT         ; A: up
                beq     cl_f4
                ldd     #0
                subd    sp_t
                bra     nudge
cl_f4:          ldd     sp_t            ; S: down
                bra     nudge
cl_g3:          jmp     cl_loop
nudge:          std     sp_t            ; (every event after this one moves;
                sei                     ; ... no sound here: the timer is
                ldd     sp_dnext        ; ... set for the display event)
                addd    sp_t
                std     sp_dnext
                std     OCR
                cli
                bra     cl_loop

; ------------------------------------------------------------------ play
play:           jsr     play_pic
                jsr     moon_draw
                jsr     stars_draw
                clr     sp_inv          ; (the status line inverse: light
                jsr     new_game        ; ... on dark)
                ldaa    #$FF            ; (the keys down when play began
                staa    sp_kprev        ; ... don't count)
pl_loop:        jsr     wait_frame      ; (the beam: at the top)
                ldaa    sp_low
                staa    sp_lw
                jsr     ground          ; (done before it reaches the ground)
                jsr     kbd_read        ; the game moves while the beam is
                jsr     move            ; ... still in the sky
                ldd     sp_pos          ; (the ground on)
                addd    sp_speed
                std     sp_pos
                jsr     throttle
                jsr     snd_frame
                jsr     status
                ldaa    sp_frame        ; (the other keys every 4th frame)
                anda    #3
                bne     pl_f9
                jsr     topspeed
                if      DEBUG
                ldaa    #'V'            ; V: the level's end (a test build
                ldab    #$20            ; ... only)
                jsr     press
                bcc     pl_f8
                jsr     playing
                bne     pl_f8
                jsr     vic_start
pl_f8:
                endif
pl_f9:          if      DEBUG
                ldaa    #$EE            ; (the game moved: the debug log
                DBGA                    ; ... gives the scanline)
                endif
pl_b1:          ldaa    sp_low          ; the beam out of the CG6 band: the
                cmpa    sp_lw           ; ... sprites while it's away
                beq     pl_b1
                jsr     sprites
                if      DEBUG
                ldaa    #$D1            ; (the sprites done)
                DBGA
                endif
                jmp     pl_loop

; playing: Z set if the game is on (no crash, level's end or game over)
playing:        ldaa    sp_vic
                oraa    sp_crash
                oraa    sp_over
                oraa    sp_lead
                rts

; throttle: W / Z, up to the top speed
throttle:       bsr     playing
                bne     th_r
                ldaa    joy
                bita    #J_UP           ; W: faster
                beq     th_f1
                ldd     sp_speed
                subd    sp_maxsp
                bge     th_f1
                ldd     sp_speed
                addd    #1
                std     sp_speed
th_f1:          ldaa    joy
                bita    #J_DOWN         ; Z: slower
                beq     th_f2
                ldd     sp_speed
                subd    #MINSP
                ble     th_f2
                ldd     sp_speed
                subd    #2
                std     sp_speed
th_f2:          ldd     sp_speed        ; (over a new, lower top speed: down
                subd    sp_maxsp        ; ... to it)
                ble     th_r
                ldd     sp_speed
                subd    #4
                std     sp_speed
th_r:           rts

; topspeed: keys 1-5 set the top speed (shown a moment)
topspeed:       ldaa    #'1'
                staa    sp_c2
ts_b1:          ldaa    sp_c2
                jsr     keydn
                beq     ts_hit
                inc     sp_c2
                ldaa    sp_c2
                cmpa    #'6'
                bne     ts_b1
                rts
ts_hit:         ldab    sp_c2           ; (64 + 16 x (key - 1))
                subb    #'1'
                ldaa    #16
                mul
                addd    #64
                std     sp_maxsp
                ldx     #s_max
                jsr     message
                ldx     #SCORE+10
                ldd     sp_maxsp
                jmp     num3

; wait_frame: until the next top event
wait_frame:     ldaa    sp_frame
wf_b1:          cmpa    sp_frame
                beq     wf_b1
                rts

; ---------------------------------------------------------------- the ISR
; The timer's one interrupt runs both the picture and the sound.  It keeps
; the time of the next display event (sp_dnext: the next band's mode) and,
; while there's sound, of the next speaker event (sp_snext: a tone's
; toggle or a noise bit, every sp_shalf cycles), and sets the timer for
; whichever is first (sp_kind 0: display, 1: speaker).  A display event
; writes the VDG the same number of cycles in every time (so all four move
; together as the picture is put in place), and is never late for the
; sound.  A tone's toggle that falls within SND_GUARD cycles of a display
; event (sp_kind 2) is done in the same interrupt, SPIN_EARLY cycles
; before the first of them: it waits for each on the timer (spin) and
; writes it on time, each a cycle as exact as an interrupt of its own.
; Two writes need SPIN_SEP cycles between them: a toggle nearer before
; the picture's switch than that moves by up to half of it (early, or
; with the switch's write, late), still far less than a toggle pushed a
; whole SND_GUARD away (heard as a crackle in the notes).  A noise needn't
; be exact: its bits due near a display event are done with it.  The
; speaker is the latch's bit 7, the mode its other bits: every write
; carries both (sp_vcur the mode, sp_spk the speaker).
SND_GUARD       equ     360             ; (more than an event's cycles)
SPIN_EARLY      equ     160             ; (an interrupt's cycles to the spin)
SPIN_MIN        equ     30              ; (closer: the counter instead)
SPIN_SEP        equ     130             ; (a speaker's event and a spin)
SPIN_K          equ     8               ; (the loop's constant: measured)
SPIN_DADJ       equ     15              ; (a spin's write is later than an
SPIN_SADJ       equ     -15             ; ... interrupt's: so many sooner)
SPIN_CADJ       equ     1               ; (the counter's way: cycles more
                                        ; ... than the flag's, measured)
sp_isr:
                ldaa    TCSR            ; (clearing the flag: read TCSR ...)
                ldab    sp_kind
                beq     si_disp
                decb
                bne     si_both
                jsr     snd_evt         ; a speaker event
                jmp     si_next
si_disp:        jsr     disp_evt        ; a display event
si_b1:          tst     sp_son          ; (a noise's bits due within
                beq     si_j            ; ... SND_GUARD: now, they needn't
                ldd     sp_snext        ; ... be exact)
                subd    FRC
                subd    #SND_GUARD
                bpl     si_j
                jsr     snd_evt
                bra     si_b1
si_j:           jmp     si_next
si_both:        jsr     spk_pre         ; both: the speaker's next bit;
                ldd     sp_snext        ; ... each write on time, the
                subd    sp_dnext        ; ... bookkeeping after
                bpl     sb_d
                addd    #SPIN_SEP       ; (the speaker SPIN_SEP or more
                bmi     sb_s            ; ... before the display: first)
                subd    #SPIN_SEP/2     ; (up to half that nearer: first
                bmi     sb_e            ; ... still, a little early)
                ldaa    sp_nspk         ; (nearer: with the display's
                staa    sp_spk          ; ... write, a little late; the
                ldd     sp_dnext        ; ... picture is never late)
                subd    #SPIN_DADJ
                jsr     spin
                jsr     disp_out
                bra     sb_x
sb_d:           ldd     sp_dnext        ; (the display first)
                subd    #SPIN_DADJ
                jsr     spin
                jsr     disp_out
                ldd     sp_snext
                subd    #SPIN_SADJ
                jsr     spin
                jsr     spk_out
                bra     sb_x
sb_e:           ldd     sp_dnext        ; (the speaker first, SPIN_SEP
                subd    #SPIN_SEP       ; ... before the display)
                bra     sb_s1
sb_s:           ldd     sp_snext        ; (the speaker first)
sb_s1:          subd    #SPIN_SADJ
                jsr     spin
                jsr     spk_out
                ldd     sp_dnext
                subd    #SPIN_DADJ
                jsr     spin
                jsr     disp_out
sb_x:           jsr     disp_adv
                ldd     sp_snext
                addd    sp_shalf
                std     sp_snext
si_next:        tst     sp_son          ; the next: the display's alone
                beq     sx_d            ; ... unless there's sound
                ldd     sp_snext        ; (the speaker's kept in the future)
                subd    FRC
                subd    #40
                bpl     sx_f1
                ldd     FRC
                addd    #40
                std     sp_snext
sx_f1:          ldd     sp_snext        ; (well before the display's: it
                subd    sp_dnext        ; ... alone)
                addd    #SND_GUARD
                bmi     sx_s
                tst     sp_smode        ; (a noise: the display's alone, its
                bmi     sx_d            ; ... bits due near it done with it)
                subd    #2*SND_GUARD    ; (well after: the display's alone)
                bpl     sx_d
                ldd     sp_snext        ; (close: both, from before the
                subd    sp_dnext        ; ... first)
                bmi     sx_f2
                ldd     sp_dnext
                bra     sx_f3
sx_f2:          ldd     sp_snext
sx_f3:          subd    #SPIN_EARLY
                std     sp_t2           ; (and still ahead: never past, or
                subd    FRC             ; ... the timer waits a whole turn
                subd    #30             ; ... and the picture slips)
                bpl     sx_f4
                ldd     FRC
                addd    #30
                std     sp_t2
sx_f4:          ldd     sp_t2
                std     OCR
                ldaa    #2
                staa    sp_kind
                rti
sx_s:           ldd     sp_snext
                std     OCR
                ldaa    #1
                staa    sp_kind
                rti
sx_d:           ldd     sp_dnext
                std     OCR
                clr     sp_kind
                rti
; spin: until the timer reaches D, exactly: the flag, then a few cycles
; more for however late the loop saw it; too near for that, as many
; cycles as were left when the counter was read (past: at once)
spin:           std     sp_t2
                subd    FRC
                subd    #SPIN_MIN
                bmi     spn_c
                ldd     sp_t2
                std     OCR
spn_b:          ldaa    TCSR
                bita    #TCSR_OCF
                beq     spn_b
                ldd     FRC             ; (the loop saw it 0-7 cycles late:
                subb    sp_t2+1         ; ... B's low bits, past SPIN_K;
                subb    #SPIN_K         ; ... as many fewer cycles more, so
                lsrb                    ; ... it's exact: 1, 2, 4 more as
                bcs     spn_1           ; ... bits 0, 1, 2 are clear)
                ldaa    TCSR
                bra     spn_1j
spn_1:          ldaa    TCSR
                nop
spn_1j:         lsrb
                bcs     spn_2
                nop
spn_2:          lsrb
                bcs     spn_4
                nop
                nop
spn_4:          rts
spn_c:          addd    #SPIN_MIN-SPIN_CADJ ; (too near for the flag: D is how
                bgt     spc_g           ; ... near it was as the counter was
                clrb                    ; ... read, past (late: no more) or
spc_g:          lsrb                    ; ... read: 1-29 cycles: so many more,
                bcc     spc_0           ; ... by its bits (1, 2, 4, 8, 16),
                ldaa    TCSR            ; ... the same way either way)
                bra     spc_0j          ; ... exact)
spc_0:          ldaa    TCSR
                nop
spc_0j:         lsrb
                bcc     spc_1
                nop
spc_1:          lsrb
                bcc     spc_2
                nop
                nop
spc_2:          lsrb
                bcc     spc_3
                nop
                nop
                nop
                nop
spc_3:          lsrb
                bcc     spc_4
                nop
                nop
                nop
                nop
                nop
                nop
                nop
                nop
spc_4:          rts
; disp_evt: the band's mode to the VDG; the next display event
disp_evt:       bsr     disp_out
                bra     disp_adv
; disp_out: the band's mode to the VDG
disp_out:       ldx     #sp_modes
                ldab    sp_phase
                abx
                ldaa    0,x
                staa    sp_vcur
                oraa    sp_spk
                staa    VDG
                if      DEBUG
                ldaa    sp_vcur
                DBGA
                endif
                rts
; disp_adv: the next display event
disp_adv:       ldab    sp_phase
                ldx     #sp_dts         ; (the next one)
                aslb
                abx
                ldd     sp_dnext
                addd    0,x
                std     sp_dnext
                ldab    sp_phase
                bne     de_f0
                inc     sp_frame        ; (the top: a frame)
                bra     de_f1
de_f0:          cmpb    #1
                bne     de_f1
                inc     sp_low          ; (the beam leaves the CG6 band)
de_f1:          incb
                cmpb    #4
                bne     de_f2
                clrb
de_f2:          stab    sp_phase
                rts
; snd_evt: the speaker's event: a tone toggles, a noise takes a random
; bit; the next sp_shalf on
snd_evt:        bsr     spk_pre
                bsr     spk_out
                ldd     sp_snext
                addd    sp_shalf
                std     sp_snext
                rts
; spk_pre: the speaker's next bit, in sp_nspk (and A)
spk_pre:        ldaa    sp_smode
                bmi     se_n
                ldaa    sp_spk
                eora    #$80
                bra     se_w
se_n:           ldaa    sp_nrnd
                lsla
                bcc     se_f
                eora    #$1D
se_f:           staa    sp_nrnd
                anda    #$80
se_w:           staa    sp_nspk
                rts
; spk_out: the speaker's next bit to the VDG
spk_out:        ldaa    sp_nspk
                staa    sp_spk
                oraa    sp_vcur
                staa    VDG
                rts
sp_isr_end:
sp_dts:         fdb     TOP_LINES*LINE_CYCLES
                fdb     GND_LINES*LINE_CYCLES
                fdb     13*LINE_CYCLES  ; (the border: a line past the status
                fdb     FRAME_CYCLES-(TOP_LINES+GND_LINES+13)*LINE_CYCLES
                                        ; ... line, so its switch may come
                                        ; ... anywhere in a border scanline)

; ------------------------------------------------------------- the ground
; ground: the ground's five rows for sp_pos.  A block row k is lit when
; bit 8 of (its depth + sp_pos) is set, so a band's rows thicken toward
; the viewer and stream down as sp_pos grows; in the road's shape, in the
; wave's color (sp_gcol).
ground:         ldx     #gd6            ; (lit bits, a block row at a time,
                ldab    #15             ; ... into sp_bits)
                stab    sp_n
                ldd     #0
                std     sp_bits
gr_b1:          ldd     0,x             ; (a block row: lit?)
                addd    sp_pos
                inx
                inx
                lsra                    ; (bit 8 to carry)
                rol     sp_bits+1       ; (the first row ends up highest)
                rol     sp_bits
                dec     sp_n
                bne     gr_b1
                ldaa    #$3F            ; (the block bits)
                staa    sp_fm
                ldx     #road6
                stx     sp_dp
                ldx     #sp_gprev       ; (each row's byte last written)
                stx     sp_gp
                ldx     #GROUND
                ldd     sp_bits         ; 15 bits, 3 a row; the first in
                std     sp_t            ; ... bit 14: to bits 15-1
                asl     sp_t+1
                rol     sp_t
                ldaa    #5
                staa    sp_n
gr_b3:          clr     sp_c            ; (three block rows: bits 5-4,
                ldab    #3              ; ... 3-2, 1-0)
gr_b4:          asl     sp_c
                asl     sp_c
                asl     sp_t+1
                rol     sp_t
                bcc     gr_f5
                ldaa    sp_c
                oraa    #$03
                staa    sp_c
gr_f5:          decb
                bne     gr_b4
                ldaa    sp_n            ; (the last row's bottom block row
                cmpa    #1              ; ... unlit: its last scanline is
                bne     gr_f9           ; ... then black in SG6 and in the
                ldaa    sp_c            ; ... status line's mode alike, and
                anda    #$3C            ; ... the switch to it may come
                staa    sp_c            ; ... anywhere in that scanline)
gr_f9:          ldaa    sp_gcol         ; (the row's byte: only if it's
                oraa    sp_c            ; ... changed is the row rewritten:
                stx     sp_scr          ; ... a row or two a frame, mostly)
                ldx     sp_gp
                cmpa    0,x
                beq     gr_skip
                staa    0,x
                inx
                stx     sp_gp
                ldx     sp_scr
                jsr     road_row
                bra     gr_nx
gr_skip:        inx
                stx     sp_gp
                ldx     sp_dp           ; (the road's descriptor: past it)
                ldab    1,x
                aslb
                addb    #2
                abx
                stx     sp_dp
                ldx     sp_scr
                ldab    #32
                abx
gr_nx:          dec     sp_n
                bne     gr_b3
                rts
; gr_redo: the whole ground to be rewritten next frame (a new color, or
; the rows written over)
gr_redo:        ldx     #sp_gprev
                ldaa    #$FF            ; (no row's byte is $FF)
                ldab    #5
gd_b1:          staa    0,x
                inx
                decb
                bne     gd_b1
                rts

; road_row: a row of the ground at X: A its cells' byte where wholly in
; the road (color and lit block rows); the road's descriptor at sp_dp
; (see tools/roadgen.py); X and sp_dp on
road_row:       staa    sp_full
                ldab    sp_fm           ; (the color part: a black cell)
                comb
                andb    sp_full
                stab    sp_cb
                anda    sp_fm           ; (the lit blocks)
                staa    sp_rb
                stx     sp_scr
                ldx     sp_dp
                ldab    0,x
                stab    sp_nb
                ldab    1,x
                stab    sp_ne
                inx
                inx
                stx     sp_dp
                ldx     sp_scr
                ldaa    sp_cb           ; black at the left,
                ldab    sp_nb
                bsr     fillb
                bsr     edges           ; ... the left edge,
                ldab    sp_nb           ; ... the road,
                addb    sp_ne
                aslb
                negb
                addb    #32
                ldaa    sp_full
                bsr     fillb
                bsr     edges           ; ... the right edge,
                ldaa    sp_cb           ; ... black at the right
                ldab    sp_nb
; fillb: X: B bytes of A; X on
fillb:          tstb
                beq     fb_r
fb_b1:          staa    0,x
                inx
                decb
                bne     fb_b1
fb_r:           rts
; edges: sp_ne edge cells at X, their masks from sp_dp; X, sp_dp on
edges:          ldab    sp_ne
                beq     fb_r
ed_b1:          stx     sp_scr
                ldx     sp_dp
                ldaa    0,x
                inx
                stx     sp_dp
                anda    sp_rb
                oraa    sp_cb
                ldx     sp_scr
                staa    0,x
                inx
                decb
                bne     ed_b1
                rts

#include "zorp_road.inc"
#include "zorp_spr.inc"

; depths: D / (y + Y0), y a block row's middle scanline from the ground's
; top.  A band and its gap (512 units) span 512 (y + Y0)^2 / D scanlines:
; at the top at least 2.5 block rows (10 scanlines), or the bands there
; are sampled too coarsely and seem to stream the wrong way (as a wagon
; wheel turns backward on film); 24 at the bottom.
GD6             function y,532565/(y+100)
gd6:            fdb     GD6(2),GD6(6),GD6(10),GD6(14),GD6(18)
                fdb     GD6(22),GD6(26),GD6(30),GD6(34),GD6(38)
                fdb     GD6(42),GD6(46),GD6(50),GD6(54),GD6(58)

; the WAVEs' colors: the ground band's mode (CSS) and its cells' color
; bit (bit 6): red, orange, magenta, blue
wave_col:       fcb     MODE_SG6,$C0
                fcb     MODE_SG6|VDG_CSS,$C0
                fcb     MODE_SG6|VDG_CSS,$80
                fcb     MODE_SG6,$80

; ------------------------------------------------------------ the objects
; Aliens and shots are objects of a few bytes (offsets below); each keeps
; the place it was last drawn (address, and the erasing code for what was
; drawn there; 0: nothing), so each frame all are erased, then all drawn.
NAL             equ     3               ; aliens at a time (a wave)
A_ON            equ     0               ; $FF: in play
A_NZ            equ     1               ; nearness: 8.8 steps, 0 far, 64 upon you
A_X             equ     3               ; across (signed; pixels at nearness 64)
A_H             equ     4               ; height (signed)
A_V             equ     5               ; (unused)
A_PH            equ     6               ; its loop: angle,
A_R             equ     7               ; ... radius,
A_CX            equ     8               ; ... middle across,
A_CH            equ     9               ; ... and height
A_T             equ     10              ; frames to its next choice
A_BK            equ     11              ; frames till it's back (zipped past)
A_FI            equ     12              ; frames to its next shot
A_LV            equ     13              ; $FF: still to be shot down
A_PL            equ     14              ; its place drawn (4 bytes)
A_DP            equ     18              ; its loop's turn a frame (signed)
A_TZ            equ     19              ; the nearness it makes for
A_EX            equ     20              ; frames of its explosion left
AL_SZ           equ     21
LEAD            equ     150             ; frames of PLAYER 1 before a game
OVER_MIN        equ     120             ; frames GAME OVER stays at least
PAUSE           equ     120             ; frames of a new ship's or WAVE's
                                        ; ... pause
GRACE           equ     150             ; frames a wave (or a round) holds
                                        ; ... its fire at first
EX_FRAMES       equ     20              ; an explosion: its frames (the
                                        ; ... first half, its first image)
NPS             equ     2               ; your shots at a time
NAS             equ     3               ; the aliens'
S_ON            equ     0
S_NZ            equ     1               ; nearness (8.8)
S_X             equ     3               ; across
S_DX            equ     4               ; ... a frame
S_H             equ     5               ; height (signed)
S_DH            equ     6               ; ... a frame
S_TX            equ     7               ; (theirs) across: where you were
S_RISE          equ     7               ; (yours) $FF: climbing (a mothership
                                        ; ... stage: at full range it goes
                                        ; ... straight up; S_X, S_H are then
                                        ; ... its place on the screen)
S_PL            equ     8               ; its place drawn (4 bytes)
SH_SZ           equ     12

SHIP_Y          equ     TOP_LINES-2-SHIP_H      ; the ship's top scanline
ROAD_IN         equ     (256-ROAD_TOPW)/4       ; the road's top: pixels in
RSHIP_XMIN      equ     ROAD_IN-4               ; the ship kept over it
RSHIP_XMAX      equ     128-ROAD_IN-SHIP_W+4    ; ... (its sky columns aside)
EYE_Y           equ     56              ; heights are measured up from here
                                        ; ... (the middle of the sky: far
                                        ; ... off, everything converges there)
SHIP_HT         equ     -24             ; the ship's nose (at nearness 64:
                                        ; ... scanline 104): your shots
                                        ; ... start here, theirs aim here
SHIP_MID        equ     -27             ; its middle (for a crash)
VICSP           equ     224             ; the speed the ship leaves at

; ------------------------------------------------------------ the sprites
; Drawn only while the beam is away from the CG6 band (from the ground
; event to the next frame's top: 142 scanlines, about 8,000 cycles), so
; nothing flickers or tears.  The sky is one color: the ship carries a
; column of it each side (it moves up to 4 pixels a frame, erasing
; itself); everything else skips its sky bytes and is erased first.
sprites:        ldx     #sp_al+A_PL     ; erase: the aliens,
                ldab    #NAL
                stab    sp_cnt
sr_b1:          stx     sp_op
                jsr     obj_erase
                ldx     sp_op
                ldab    #AL_SZ
                abx
                dec     sp_cnt
                bne     sr_b1
                ldx     #sp_ps+S_PL     ; ... the shots
                ldab    #NPS+NAS
                stab    sp_cnt
sr_b2:          stx     sp_op
                jsr     obj_erase
                ldx     sp_op
                ldab    #SH_SZ
                abx
                dec     sp_cnt
                bne     sr_b2
                tst     sp_mdirty       ; draw: the moon, if something was
                beq     sr_f9           ; ... erased over it (behind all),
                clr     sp_mdirty
                jsr     moon_draw
sr_f9:          jsr     stars_draw      ; ... the stars,

                jsr     ship_draw       ; ... the ship (the rest show over
                ldx     #sp_al          ; ... it), the aliens,
                ldab    #NAL
                stab    sp_cnt
sr_b3:          stx     sp_op
                ldd     #al_desc        ; (an alien, or its explosion)
                tst     A_ON,x
                bne     sr_f8
                ldab    A_EX,x
                beq     sr_f3
                cmpb    #EX_FRAMES/2
                ldd     #x_adesc
                bcc     sr_f8
                ldd     #x_bdesc
sr_f8:          std     sp_od
                ldaa    A_X,x
                staa    sp_px
                ldaa    A_H,x
                staa    sp_ph
                ldaa    A_NZ,x
                jsr     project
                tst     sp_off
                bne     sr_f3
                ldx     sp_op
                ldab    #A_PL
                abx
                jsr     obj_draw
sr_f3:          ldx     sp_op
                ldab    #AL_SZ
                abx
                dec     sp_cnt
                bne     sr_b3
                ldx     #sp_ps          ; ... the shots (yours, then theirs)
                ldab    #NPS+NAS
                stab    sp_cnt
sr_b4:          stx     sp_op
                tst     S_ON,x
                beq     sr_f4
                ldab    sp_cnt          ; (one of yours, climbing: where
                cmpb    #NAS            ; ... it is on the screen, at its
                bls     sr_n4           ; ... far size)
                tst     S_RISE,x
                beq     sr_n4
                ldaa    S_X,x
                staa    sp_ocx
                ldaa    S_H,x
                staa    sp_ocy
                ldaa    pz_size+PS_BRANGE
                staa    sp_ok
                ldx     #ps_desc
                bra     sr_f5
sr_n4:          ldaa    S_X,x
                staa    sp_px
                ldaa    S_H,x
                staa    sp_ph
                ldaa    S_NZ,x
                jsr     project
                tst     sp_off
                bne     sr_f4
                ldx     #ps_desc
                ldab    sp_cnt
                cmpb    #NAS
                bhi     sr_f5
                ldaa    sp_frame        ; (a bomb blinks: 2 frames in 8
                anda    #6              ; ... unseen)
                cmpa    #6
                beq     sr_f4
                ldx     #as_desc
sr_f5:          stx     sp_od
                ldx     sp_op
                ldab    #S_PL
                abx
                jsr     obj_draw
sr_f4:          ldx     sp_op
                ldab    #SH_SZ
                abx
                dec     sp_cnt
                bne     sr_b4
                rts

; ship_draw: the ship (leaving: shrinking, then gone)
ship_draw:      ldaa    sp_vic          ; leaving? (its first stage: the
                cmpa    #2              ; ... ship as it is)
                bcc     sr_vic
                ldaa    sp_sxd          ; (jumped more than 4 pixels since
                cmpa    #$FF            ; ... it was drawn: wipe the old)
                beq     sr_f6
                suba    sp_sx
                bpl     sr_f7
                nega
sr_f7:          cmpa    #5
                bcs     sr_f6
                jsr     ship_wipe
sr_f6:          ldaa    sp_sx
                staa    sp_sxd
                ldaa    #SHIP_Y
                ldab    #32
                mul
                addd    #SCREEN
                std     sp_t
                ldab    sp_sx
                lsrb
                lsrb
                clra
                addd    sp_t
                std     sp_t
                ldab    sp_sx
                andb    #3
                aslb
                stab    sp_c            ; (the shift's index, kept)
                ldx     #ship_tab
                abx
                ldx     0,x
                stx     sp_jmp+1
                ldx     sp_t
                jsr     sp_jmp
                ldd     sp_speed        ; (the engines flare only going
                bgt     sr_r            ; ... ahead: else unlit)
                ldab    sp_c
                ldx     #ship_utab
                abx
                ldx     0,x
                stx     sp_jmp+1
                ldx     sp_t
                jmp     sp_jmp
sr_vic:         ldx     #sp_sst         ; (leaving: shrinking, then gone)
                jsr     obj_erase
                ldaa    sp_vic
                cmpa    #4
                bcc     sr_r
                ldaa    sp_vk
                staa    sp_ok
                ldaa    sp_vx
                staa    sp_ocx
                ldaa    sp_vy
                staa    sp_ocy
                ldx     #sh_adesc
                stx     sp_od
                ldx     #sp_sst
                jmp     obj_draw
sr_r:           rts

; ship_wipe: sky where the ship was drawn (at sp_sxd); none drawn
ship_wipe:      ldaa    #SHIP_Y
                ldab    #32
                mul
                addd    #SCREEN
                std     sp_t
                ldab    sp_sxd
                lsrb
                lsrb
                clra
                addd    sp_t
                std     sp_t
                ldx     sp_t
                ldab    #SHIP_H
                stab    sp_n
                ldaa    #$AA
sw_b1:          ldab    #11
sw_b2:          staa    0,x
                inx
                decb
                bne     sw_b2
                ldab    #32-11
                abx
                dec     sp_n
                bne     sw_b1
                ldaa    #$FF
                staa    sp_sxd
                rts

; project: an object at nearness A (its whole steps), across sp_px and
; height sp_ph (signed) to the screen: sp_ok its size, sp_ocx / sp_ocy
; its middle (across 64 + 2 x / distance, down EYE_Y - 2 height /
; distance: a unit is 2 pixels at nearness 64); sp_off nonzero if that's
; off the screen (it isn't drawn: what's seen is where things are)
project:        cmpa    #63
                bls     pj_f0
                ldaa    #63
pj_f0:          clr     sp_off
                tab
                ldx     #pz_size
                abx
                ldaa    0,x
                staa    sp_ok
                ldx     #pz_recip
                abx
                ldaa    0,x             ; (256 / distance)
                staa    sp_rc
                ldab    sp_px
                bpl     pj_f1
                negb
pj_f1:          mul                     ; (x 2: a unit is 2 pixels at
                cmpa    #31             ; ... nearness 64; off the screen:
                bls     pj_g1           ; ... sp_off, not drawn)
                inc     sp_off
pj_g1:          asla
                tst     sp_px
                bpl     pj_f2
                nega
pj_f2:          adda    #64
                staa    sp_ocx
                ldaa    sp_rc
                ldab    sp_ph
                bpl     pj_f3
                negb
pj_f3:          mul
                tst     sp_ph           ; (up: to the top; down: to just
                bmi     pj_g3           ; ... above the horizon)
                cmpa    #27
                bls     pj_g2
                inc     sp_off
pj_g2:          asla
                nega
                bra     pj_f4
pj_g3:          cmpa    #30
                bls     pj_g4
                inc     sp_off
pj_g4:          asla
pj_f4:          adda    #EYE_Y
                staa    sp_ocy
                rts

; obj_erase: X = an object's place: sky where it was drawn; none now
obj_erase:      ldd     2,x
                beq     oe_r
                std     sp_jmp+1
                ldd     0,x             ; (as high as the moon: redraw it)
                subd    #MOON_LIM
                bcc     oe_f1
                inc     sp_mdirty
oe_f1:          ldd     2,x
                ldd     #0
                std     2,x
                ldx     0,x
                jmp     draw_at
oe_r:           rts

; draw_at: the sprite code at sp_jmp, at screen address X.  An object as
; high as the ROM's hook (the JMP the timer's interrupt goes through, in
; the CG6 band: scanline 16 on a stock ROM) may store over it: then the
; code runs, interrupts held, only when no display event can come before
; it's done (waiting for one due sooner to pass), and the hook is put back
; straight after: an interrupt always finds it whole, and a band's edge
; is never held up (a speaker event may be, a little).
HOOK_LIM        equ     SCREEN+17*32    ; (objects from here down: clear,
                                        ; ... and from a byte past the hook
                                        ; ... on across)
HOOK_NEED       equ     650             ; (cycles: more than any sprite's code,
                                        ; ... about 500 at most)
draw_at:        cpx     #HOOK_LIM
                bcc     da_f1
                stx     sp_hx           ; (and starting left enough to reach
                ldab    sp_hx+1         ; ... it: no sprite is 9 bytes wide)
                andb    #31
                cmpb    #(SCR_HOOK&31)+2
                bhi     da_f1
hw_b0:          ldd     sp_dnext        ; (until no display event is due
                subd    FRC             ; ... within HOOK_NEED cycles, nor
                subd    #HOOK_NEED+SND_GUARD+SPIN_EARLY+30 ; ... the
                                        ; ... interrupt that may come
                                        ; ... before one, for a tone)
                bpl     hw_go
                ldd     sp_dnext        ; (one is: wait till it's done)
                std     sp_hw
hw_b1:          ldd     sp_dnext
                subd    sp_hw
                beq     hw_b1
                bra     hw_b0
hw_go:          sei                     ; (no interrupt till the hook's
                jsr     sp_jmp          ; ... whole again: a speaker event
                bsr     hook_fix        ; ... may wait a little, never a
                cli                     ; ... display event)
                rts
da_f1:          jmp     sp_jmp
; hook_fix: the hook whole again: JMP ISR
hook_fix:       ldx     sp_hook
                ldaa    #$7E
                staa    0,x
                ldd     #ISR
                std     1,x
                rts

; obj_draw: X = an object's place (set here); sp_od its sprite (a _desc:
; code, widths, bytes, heights, erasing), sp_ok its size, sp_ocx / sp_ocy
; its middle.  Kept within the screen across; not drawn if its top would
; be above the screen.
obj_draw:       stx     sp_os
                ldaa    sp_ok           ; (a size past the tables: none)
                cmpa    #4
                bls     od_f0
                rts
od_f0:
                ldx     sp_od           ; (its left: the middle less half
                ldx     2,x             ; ... its width, 0 at least ...)
                ldab    sp_ok
                abx
                ldaa    sp_ocx
                ldab    0,x
                lsrb
                sba
                bcc     od_f1
                clra
od_f1:          staa    sp_ox
                ldx     sp_od           ; (... and its right in the screen)
                ldx     4,x
                ldab    sp_ok
                abx
                ldab    0,x
                aslb
                aslb
                negb
                addb    #128
                cmpb    sp_ox
                bcc     od_f2
                stab    sp_ox
od_f2:          ldx     sp_od           ; (its top)
                ldx     6,x
                ldab    sp_ok
                abx
                ldab    0,x
                stab    sp_oh
                lsrb
                ldaa    sp_ocy
                sba
                bcs     od_r
                tab                     ; (its bottom above the horizon)
                addb    sp_oh
                cmpb    #HORIZON
                bls     od_f3
                ldaa    #HORIZON
                suba    sp_oh
od_f3:          ldab    #32             ; (its address)
                mul
                addd    #SCREEN
                std     sp_s
                ldab    sp_ox
                lsrb
                lsrb
                clra
                addd    sp_s
                std     sp_s
                ldx     sp_os
                std     0,x
                ldab    sp_ok           ; (its code: (size x 4 + shift) x 2)
                aslb
                aslb
                ldaa    sp_ox
                anda    #3
                aba
                asla
                staa    sp_c
                ldx     sp_od           ; (the erasing, kept)
                ldx     8,x
                ldab    sp_c
                abx
                ldd     0,x
                ldx     sp_os
                std     2,x
                ldx     sp_od           ; (the drawing)
                ldx     0,x
                ldab    sp_c
                abx
                ldx     0,x
                stx     sp_jmp+1
                ldx     sp_s
                jmp     draw_at
od_r:           rts

; ------------------------------------------------------------- the physics
; Each alien flies on its own in three dimensions: across, height and
; nearness (0 far, 64 upon you), looping around a point that moves, now
; and then diving at you (gliding there: AL_GLIDE a frame at most, so a
; new choice never jumps).  It makes for a nearness of its own choosing,
; setting its speed ahead to get there, but its engines can do only
; AL_VMIN to AL_VMAX: faster than that you close on it anyway, slower it
; gets away.  Nearness changes by (your speed - its) x 2 a frame.  Got away, it's a speck on the horizon still to be run down.
; Upon you: dead ahead you crash; anywhere else it zips past and comes
; back from far ahead two seconds later.  Shots fly straight into the
; screen (yours) or at you (theirs, aimed where you are as they fire).
move:           ldaa    sp_over         ; game over: it stays (2 seconds at
                beq     mv_f0           ; ... least), then a new game on a
                cmpa    #1              ; ... fresh press of SPACE (held
                beq     mv_o1           ; ... from firing, it doesn't count)
                dec     sp_over
                rts
mv_o1:          ldaa    joy
                bita    #J_FIRE
                bne     mv_o2
                ldaa    #$FF            ; (SPACE up: the next press counts)
                staa    sp_orel
                rts
mv_o2:          tst     sp_orel
                beq     mv_r0
                jmp     new_game
mv_f0:          tst     sp_crash
                beq     mv_nc
                dec     sp_crash        ; crashing: the sky flashes, then
                ldaa    sp_crash        ; ... a moment's calm
                cmpa    #CRASH_HOLD
                bcs     mv_c1
                anda    #4
                beq     mv_c1
                ldaa    #MODE_CG6|VDG_CSS
                bra     mv_c2
mv_c1:          ldaa    #MODE_CG6
mv_c2:          staa    sp_modes
                tst     sp_crash
                bne     mv_r0
                ldaa    #MODE_CG6
                staa    sp_modes
                tst     sp_ships
                bne     mv_f1
                ldx     #s_over         ; (no ships left: and the score)
                jsr     message
                ldd     sp_score
                ldx     #SCORE+27
                jsr     num5
                ldaa    #OVER_MIN
                staa    sp_over
                clr     sp_orel
                clr     sp_msgt         ; (the message stays: see status)
mv_r0:          rts
mv_f1:          jmp     new_round
mv_nc:          tst     sp_lead         ; a pause: at a game's start (then
                beq     mv_nl           ; ... the first WAVE), or at a new
                dec     sp_lead         ; ... ship or WAVE (then its
                bne     mv_r1           ; ... aliens come in)
                tst     sp_leadk
                bne     mv_f9
                jmp     new_level
mv_f9:          jmp     spawn_live
mv_r1:          rts
mv_nl:          tst     sp_vic
                beq     mv_play
                jmp     victory
mv_play:        ldd     #(RSHIP_XMIN<<8)|RSHIP_XMAX
                std     sp_xr
                ldaa    joy             ; the ship: A / S
                bita    #J_LEFT
                beq     mv_f2
                ldab    sp_sx
                subb    #2
                cmpb    sp_xr
                blt     mv_f2
                stab    sp_sx
mv_f2:          bita    #J_RIGHT
                beq     mv_f3
                ldab    sp_sx
                addb    #2
                cmpb    sp_xr+1
                bhi     mv_f3
                stab    sp_sx
mv_f3:          ldaa    sp_sx           ; (across, as the aliens count it:
                adda    #SHIP_W/2-64    ; ... a unit 2 pixels)
                asra
                staa    sp_shx
                tst     sp_fcd          ; SPACE: fire (every 10 frames)
                beq     mv_f4
                dec     sp_fcd
                bra     mv_f5
mv_f4:          ldaa    joy
                bita    #J_FIRE
                beq     mv_f5
                jsr     ps_fire
mv_f5:          tst     sp_grace        ; (a wave's grace: no alien fires)
                beq     mv_g5
                dec     sp_grace
mv_g5:          jsr     ps_move         ; your shots,
                jsr     al_move         ; ... the aliens,
                tst     sp_crash
                bne     mv_r
                jsr     as_move         ; ... their shots
                tst     sp_crash
                bne     mv_r
                tst     sp_boss         ; (the mothership's stage: its own)
                beq     mv_g9
                jmp     boss_move
mv_g9:          tst     sp_wleft        ; the wave shot down? (and the
                bne     mv_r            ; ... explosions over)
                ldx     #sp_al
                ldab    #NAL
mv_b9:          tst     A_EX,x
                bne     mv_r
                pshb
                ldab    #AL_SZ
                abx
                pulb
                decb
                bne     mv_b9
                tst     sp_lleft
                bne     mv_f6
                jmp     vic_start       ; (the level too)
mv_f6:          jmp     next_wave
mv_r:           rts

; al_move: each alien
al_move:        ldx     #sp_al
                ldab    #NAL
                stab    sp_cnt
am_b1:          stx     sp_op
                tst     A_ON,x
                bne     am_on
                tst     A_EX,x          ; (exploding)
                beq     am_f0
                dec     A_EX,x
am_f0:          tst     A_BK,x          ; (zipped past: back in a while)
                beq     am_j
                dec     A_BK,x
                bne     am_j
                jsr     al_spawn
am_j:           jmp     am_nx
am_on:          dec     A_T,x           ; (its own choices)
                bne     am_f1
                jsr     al_choose
am_f1:          ldab    A_PH,x          ; (its loop: across CX + R sin / 64,
                addb    A_DP,x          ; ... height CH + R cos / 64)
                stab    A_PH,x
                jsr     sinr
                aslb
                rola
                aslb
                rola
                tst     sp_sg
                bpl     am_f2
                nega
am_f2:          adda    A_CX,x          ; (where its loop is: it glides
                ldab    #AL_GLIDE       ; ... there, AL_GLIDE a frame)
                jsr     glide
                staa    A_X,x
                ldab    A_PH,x
                addb    #64
                jsr     sinr
                aslb
                rola
                aslb
                rola
                tst     sp_sg
                bpl     am_f3
                nega
am_f3:          adda    A_CH,x
                ldab    #AL_GLIDE
                jsr     glide_h
                tst     sp_boss         ; (the escort: kept under the
                beq     am_g3           ; ... mothership)
                cmpa    #-4
                ble     am_g3
                ldaa    #-4
am_g3:          staa    A_H,x
                ldab    A_TZ,x          ; (its speed ahead: yours less 2 x
                subb    A_NZ,x          ; ... how far it is from where it
                clra                    ; ... makes for, but only AL_VMIN
                tstb                    ; ... to AL_VMAX)
                bpl     am_f5
                coma
am_f5:          asld
                std     sp_t
                ldd     sp_speed
                subd    sp_t
                std     sp_t
                subd    #AL_VMAX
                ble     am_g1
                ldd     #AL_VMAX
                std     sp_t
am_g1:          ldd     sp_t
                subd    #AL_VMIN
                bge     am_g2
                ldd     #AL_VMIN
                std     sp_t
am_g2:          ldd     sp_speed        ; (nearness: + (yours - its) x 2)
                subd    sp_t
                asld
                addd    A_NZ,x
                bpl     am_f6
                ldd     #0              ; (got away: on the horizon)
am_f6:          std     A_NZ,x
                cmpa    #RAM_NZ         ; (very close, in line with your
                bcs     am_fire         ; ... ship and at its height?  It
                ldaa    A_X,x           ; ... rams you: you both go up,
                suba    sp_shx          ; ... and it counts as shot down)
                bpl     am_g7
                nega
am_g7:          cmpa    #RAM_X
                bcc     am_f7
                ldaa    A_H,x
                suba    #SHIP_MID
                bpl     am_g8
                nega
am_g8:          cmpa    #RAM_H
                bcc     am_f7
                if      DEBUG
                ldaa    #$C1            ; (debug: rammed by an alien)
                DBGA
                endif
                jsr     al_kill
                jmp     crash
am_f7:          ldaa    A_NZ,x          ; (upon you, not touching: it zips
                cmpa    #64             ; ... past)
                bcs     am_fire
am_past:        clr     A_ON,x          ; (it zips past, back from far
                ldaa    #120            ; ... ahead in 2 seconds)
                staa    A_BK,x
                bra     am_nx
am_fire:        tst     sp_grace        ; (none in a wave's first seconds)
                bne     am_nx
                dec     A_FI,x          ; (its shots: every 80-143 frames)
                bne     am_nx
                jsr     rnd
                anda    #63
                adda    #80
                ldx     sp_op
                staa    A_FI,x
                ldaa    A_NZ,x
                cmpa    #6
                bcs     am_nx
                cmpa    #50
                bcc     am_nx
                jsr     as_fire
am_nx:          ldx     sp_op
                ldab    #AL_SZ
                abx
                dec     sp_cnt
                beq     am_r
                jmp     am_b1
am_r:           rts

; glide: A = the alien's across (X) moved toward A (signed) by up to B;
; glide_h: its height.  X kept
glide:          staa    sp_gt           ; (the target)
                ldaa    A_X,x
                bra     gl_f0
glide_h:        staa    sp_gt
                ldaa    A_H,x
gl_f0:          stab    sp_gs           ; (the step)
                staa    sp_gc           ; (where it is)
                ldaa    sp_gt
                suba    sp_gc           ; (the way: target - now)
                bvs     gl_ovf
                bpl     gl_pos
                nega                    ; (back: less than a step?)
                bmi     gl_back
                cmpa    sp_gs
                bls     gl_tgt
gl_back:        ldaa    sp_gc
                suba    sp_gs
                rts
gl_pos:         cmpa    sp_gs           ; (on: less than a step?)
                bls     gl_tgt
gl_on:          ldaa    sp_gc
                adda    sp_gs
                rts
gl_tgt:         ldaa    sp_gt
                rts
gl_ovf:         bmi     gl_on           ; (too far for a byte: the sign is
                bra     gl_back         ; ... the other way round)

; ramming: an alien as near as RAM_NZ, across within RAM_X of your ship
; and its height within RAM_H of the ship's middle (units: 2 pixels at
; nearness 64; an alien and the ship are each 16 across, 8 high)
RAM_NZ          equ     56
RAM_X           equ     14
RAM_H           equ     9

; al_kill: the alien (X) shot down (or rammed into you): it explodes,
; it counts; X kept
al_kill:        clr     A_ON,x
                clr     A_BK,x
                ldab    #EX_FRAMES
                stab    A_EX,x
                tst     sp_boss         ; (the mothership's escort: not
                beq     ak_f1           ; ... counted; back in 3 seconds)
                ldab    #180
                stab    A_BK,x
                bra     ak_f2
ak_f1:          clr     A_LV,x
                dec     sp_wleft
                dec     sp_lleft
ak_f2:
                ldd     sp_score
                addd    #100
                std     sp_score
                pshx
                ldx     #fx_boom
                ldaa    #3
                jsr     snd_play
                pulx
                rts

; sinr: D = the alien's radius x |sin64(B)| (sp_sg: the sign); X kept
sinr:           pshx
                ldx     #sin64
                abx
                ldaa    0,x
                pulx
                staa    sp_sg
                bpl     sn_f1
                nega
sn_f1:          ldab    A_R,x
                mul
                rts

; al_choose: the alien's next move (X): now and then a dive at you,
; firing; else a loop somewhere new, at its own speed ahead
al_choose:      jsr     rnd
                cmpa    #56
                bcc     ac_f1
                ldaa    #72             ; (a dive: at you, low, firing)
                staa    A_TZ,x
                ldaa    sp_shx
                staa    A_CX,x
                ldaa    #SHIP_MID       ; (at your height: dodge it)
                staa    A_CH,x
                ldaa    #50
                staa    A_T,x
                ldaa    #8
                staa    A_FI,x
                rts
ac_f1:          jsr     rnd             ; (a loop: at nearness 12-43,
                anda    #31
                adda    #12
                staa    A_TZ,x
                jsr     rnd             ; (its middle: across -32-31,
                anda    #63
                suba    #32
                staa    A_CX,x
                jsr     rnd             ; ... height -24-39)
                anda    #63
                suba    #24
                staa    A_CH,x
                jsr     rnd             ; (its radius 16-47)
                anda    #31
                adda    #16
                staa    A_R,x
                jsr     rnd             ; (its turn: 2-3 a frame, either
                tab                     ; ... way)
                anda    #1
                adda    #2
                bitb    #$80
                beq     ac_f2
                nega
ac_f2:          staa    A_DP,x
                jsr     rnd
                anda    #63
                adda    #60
                staa    A_T,x
                rts

; al_spawn: the alien (X) far ahead
al_spawn:       ldaa    #$FF
                staa    A_ON,x
                clr     A_BK,x
                jsr     rnd
                anda    #3
                clrb
                std     A_NZ,x
                jsr     rnd
                staa    A_PH,x
                clr     A_EX,x
                jsr     rnd             ; (its first shot: 20-83 frames after
                anda    #63             ; ... the grace, sp_grace)
                adda    #20
                staa    A_FI,x
                jmp     ac_f1

; as_fire: a shot from the alien (sp_op) at where you are, if one's free
as_fire:        ldx     #sp_as
                ldab    #NAS
af_b1:          tst     S_ON,x
                beq     af_f1
                pshb
                ldab    #SH_SZ
                abx
                pulb
                decb
                bne     af_b1
                rts
af_f1:          stx     sp_sp
                ldx     sp_op
                ldd     A_NZ,x
                std     sp_t
                ldaa    A_X,x
                staa    sp_px
                ldaa    A_H,x
                staa    sp_ph
                bra     af_f2
; as_fire_at: a bomb from nearness sp_t (8.8), across sp_px, height sp_ph
as_fire_at:     ldx     #sp_as
                ldab    #NAS
af_b2:          tst     S_ON,x
                beq     af_f3
                pshb
                ldab    #SH_SZ
                abx
                pulb
                decb
                bne     af_b2
                rts
af_f3:          stx     sp_sp
af_f2:          ldx     sp_sp
                ldaa    #$FF
                staa    S_ON,x
                ldd     sp_t
                std     S_NZ,x
                ldaa    sp_px
                staa    S_X,x
                ldaa    sp_ph
                staa    S_H,x
                ldab    #64             ; (its frames to you, at AS_SPEED:
                subb    sp_t            ; ... 4/3 of the steps, near
                stab    sp_dv           ; ... enough: 1 + 1/4)
                lsrb
                lsrb
                addb    sp_dv
                stab    sp_dv
                ldaa    sp_shx          ; (across a frame: to you)
                suba    sp_px
                jsr     sdiv
                ldx     sp_sp
                staa    S_DX,x
                ldaa    #SHIP_HT        ; (height a frame)
                suba    sp_ph
                jsr     sdiv
                ldx     sp_sp
                staa    S_DH,x
                ldaa    sp_shx          ; (aimed where you are now)
                staa    S_TX,x
                ldx     #fx_drop
                ldaa    #1
                jmp     snd_play

; sdiv: A (signed) / sp_dv (1-64), toward 0; X kept
sdiv:           staa    sp_sg
                bpl     sd_f1
                nega
sd_f1:          clrb
sd_b1:          cmpa    sp_dv
                bcs     sd_f2
                suba    sp_dv
                incb
                bra     sd_b1
sd_f2:          tba
                tst     sp_sg
                bpl     sd_r
                nega
sd_r:           rts

; absb1: B = |B| + 1
absb1:          tstb
                bpl     ab_f1
                negb
ab_f1:          incb
                rts

; as_move: the aliens' bombs on (AS_SPEED), steering to where you were
; when they were dropped, at your ship's height; one reaching you where
; you are now (across within 7, height within 6): a crash
AS_SPEED        equ     192             ; 3/4 of a nearness step a frame
as_move:        ldx     #sp_as
                ldab    #NAS
                stab    sp_cnt
sm_b1:          tst     S_ON,x
                beq     sm_nx
                ldd     S_NZ,x
                addd    #AS_SPEED
                std     S_NZ,x
                staa    sp_c2           ; (its whole steps)
                ldaa    S_TX,x          ; (across: toward its aim, by its
                staa    sp_gt           ; ... step a frame and 1 more, so
                ldab    S_DX,x          ; ... it's there when it reaches
                bsr     absb1           ; ... you)
                ldaa    S_X,x
                jsr     gl_f0
                staa    S_X,x
                ldaa    #SHIP_HT        ; (height: toward your ship's)
                staa    sp_gt
                ldab    S_DH,x
                bsr     absb1
                ldaa    S_H,x
                jsr     gl_f0
                staa    S_H,x
                ldaa    sp_c2
                cmpa    #64
                bcs     sm_nx
                clr     S_ON,x          ; (here: on you, at your height?)
                ldaa    S_H,x
                suba    #SHIP_HT
                bpl     sm_f2
                nega
sm_f2:          cmpa    #6
                bcc     sm_nx
                ldaa    S_X,x
                suba    sp_shx
                bpl     sm_f1
                nega
sm_f1:          cmpa    #7
                bcc     sm_nx
                if      DEBUG
                ldaa    #$C2            ; (debug: hit by an alien's shot)
                DBGA
                endif
                jmp     crash
sm_nx:          ldab    #SH_SZ
                abx
                dec     sp_cnt
                bne     sm_b1
                rts

; ps_fire: a shot from your ship, if one's free
ps_fire:        ldx     #sp_ps
                ldab    #NPS
pf_b1:          tst     S_ON,x
                beq     pf_f1
                pshb
                ldab    #SH_SZ
                abx
                pulb
                decb
                bne     pf_b1
                rts
pf_f1:          ldaa    #$FF
                staa    S_ON,x
                ldd     #63*256
                std     S_NZ,x
                ldaa    sp_shx
                staa    S_X,x
                ldaa    #SHIP_HT
                staa    S_H,x
                clr     S_RISE,x
                ldaa    #10
                staa    sp_fcd
                ldx     #fx_zap
                ldaa    #2
                jmp     snd_play

; ps_move: your shots on, into the screen (3 steps a frame) as far as
; nearness PS_RANGE (an alien farther off must be chased down), climbing
; or falling toward the height of the alien most nearly in their lane;
; one that meets an alien (nearness within 4, across within 8, height
; within 6) shoots it down
PS_RANGE        equ     16
ps_move:        ldx     #sp_ps
                ldab    #NPS
                stab    sp_cnt
pm_b1:          stx     sp_sp
                tst     S_ON,x
                beq     pm_j
                tst     S_RISE,x
                beq     pm_g0
                jmp     ps_rise
pm_g0:          ldd     S_NZ,x
                subd    #3*256
                psha                    ; (its range: in a mothership stage
                ldaa    #PS_RANGE       ; ... nearer, PS_BRANGE, so it
                tst     sp_boss         ; ... climbs from where your aim
                beq     pm_g2           ; ... still spans the lights)
                ldaa    #PS_BRANGE
pm_g2:          staa    sp_c
                pula
                cmpa    sp_c
                bcc     pm_f1
                tst     sp_boss         ; (at full range: in a mothership
                beq     pm_g1           ; ... stage it climbs from here)
                ldaa    S_X,x
                staa    sp_px
                ldaa    S_H,x
                staa    sp_ph
                ldaa    S_NZ,x
                jsr     project
                ldx     sp_sp
                ldaa    sp_ocx
                staa    S_X,x
                ldaa    sp_ocy
                staa    S_H,x
                ldaa    #$FF
                staa    S_RISE,x
                bra     pm_j
pm_g1:          clr     S_ON,x          ; (out of range)
pm_j:           jmp     pm_nx
pm_f1:          std     S_NZ,x
                ldaa    #12             ; (its aim: the height of the alien
                staa    sp_best         ; ... most nearly in its lane, if
                clr     sp_tgh          ; ... any within 24; else level)
                ldx     #sp_al
                ldab    #NAL
                stab    sp_cnt2
ph_b1:          tst     A_ON,x
                beq     ph_n
                ldaa    A_X,x
                pshx
                ldx     sp_sp
                suba    S_X,x
                pulx
                bpl     ph_f1
                nega
ph_f1:          cmpa    sp_best
                bcc     ph_n
                staa    sp_best
                ldaa    A_H,x
                staa    sp_tgh
ph_n:           ldab    #AL_SZ
                abx
                dec     sp_cnt2
                bne     ph_b1
                ldx     sp_sp           ; (toward it, up to 4 a frame)
                ldaa    sp_tgh
                suba    S_H,x
                cmpa    #2
                ble     ph_f2
                ldaa    #2
                bra     ph_f3
ph_f2:          cmpa    #-2
                bge     ph_f3
                ldaa    #-2
ph_f3:          adda    S_H,x
                staa    S_H,x
                ldx     #sp_al          ; (an alien there?)
                ldab    #NAL
                stab    sp_cnt2
pm_b2:          tst     A_ON,x
                beq     pm_n2
                ldaa    A_NZ,x
                pshx
                ldx     sp_sp
                suba    S_NZ,x
                pulx
                bpl     pm_f2
                nega
pm_f2:          cmpa    #4
                bhi     pm_n2
                ldaa    A_X,x
                pshx
                ldx     sp_sp
                suba    S_X,x
                pulx
                bpl     pm_f3
                nega
pm_f3:          cmpa    #8
                bcc     pm_n2
                ldaa    A_H,x
                pshx
                ldx     sp_sp
                suba    S_H,x
                pulx
                bpl     pm_f9
                nega
pm_f9:          cmpa    #6
                bcc     pm_n2
                jsr     al_kill         ; (hit: shot down)
                ldx     sp_sp
                clr     S_ON,x
                bra     pm_nx
pm_n2:          ldab    #AL_SZ
                abx
                dec     sp_cnt2
                bne     pm_b2
pm_nx:          ldx     sp_sp
                ldab    #SH_SZ
                abx
                dec     sp_cnt
                beq     pm_r
                jmp     pm_b1
pm_r:           rts

; crash: a ship lost; the sky flashes a second, a second's calm, then a
; new round (or the game's over)
CRASH_T         equ     120             ; frames of a crash
CRASH_HOLD      equ     60              ; ... the last of them calm
crash:          dec     sp_ships
                ldx     #fx_crash
                ldaa    #5
                jsr     snd_play
                ldaa    #CRASH_T
                staa    sp_crash
                ldd     #0
                std     sp_speed
                rts

; --------------------------------------------------------- rounds, waves
; new_game: three ships, level 1
new_game:       ldd     #0
                std     sp_score
                ldd     #BONUS_EVERY
                std     sp_nextb
                ldaa    #3
                staa    sp_ships
                ldaa    #1
                staa    sp_level
                clr     sp_over
                ldaa    #-1
                staa    sp_wave
                tst     sp_boss         ; (no mothership)
                beq     ng_f0
                jsr     ms_erase
                clr     sp_boss
                clr     sp_bend
ng_f0:          ldx     #sp_al+A_PL     ; (no aliens yet: the last game's
                ldab    #NAL            ; ... erased, then cleared)
                stab    sp_cnt
ng_b0:          stx     sp_op
                jsr     obj_erase
                ldx     sp_op
                ldab    #AL_SZ
                abx
                dec     sp_cnt
                bne     ng_b0
                ldx     #sp_al
                ldab    #NAL*AL_SZ
ng_b1:          clr     0,x
                inx
                decb
                bne     ng_b1
                ldaa    #(128-SHIP_W)/2 ; (the ship in the middle, rolling
                staa    sp_sx           ; ... ahead slowly, no shots)
                ldd     #START_SP
                std     sp_speed
                ldx     #sp_ps
                ldab    #NPS+NAS
ng_b2:          clr     S_ON,x
                pshb
                ldab    #SH_SZ
                abx
                pulb
                decb
                bne     ng_b2
                ldaa    wave_col        ; (the ground in the first wave's
                staa    sp_modes+1      ; ... color already)
                ldaa    wave_col+1
                staa    sp_gcol
                jsr     gr_redo
                ldaa    #LEAD           ; a lead in: PLAYER 1, then the
                staa    sp_lead         ; ... first wave
                clr     sp_leadk
                ldaa    #6              ; (the first WAVE's quota, shown
                staa    sp_lleft        ; ... after the lead in)
                ldx     #s_player
                jsr     message
                ldaa    #LEAD+2         ; (outlasting the lead in, so the
                staa    sp_msgt         ; ... next message takes over)
                ldd     #0              ; (doot-doot dooooo)
                std     sp_eptr
                clr     sp_epri
                ldx     #fx_ready
                ldaa    #4
                jsr     snd_play
                ldaa    #$FF            ; (not again as the first wave
                staa    sp_rdy          ; ... comes in)
                rts
; new_level: its quota (2 waves of 3, from level 2 on 3), the first wave
new_level:      ldaa    #6
                ldab    sp_level
                cmpb    #1
                beq     nl_f1
                ldaa    #9
nl_f1:          staa    sp_lleft
                clr     sp_vic
                jsr     new_round
                ldab    sp_level        ; (the ground in the WAVE's color)
                decb
                andb    #3
                aslb
                ldx     #wave_col
                abx
                ldaa    0,x
                staa    sp_modes+1
                ldaa    1,x
                staa    sp_gcol
                jsr     gr_redo
                ldx     #s_wave         ; ("WAVE n": the level, as the
                ldaa    sp_level        ; ... player counts it; every
                anda    #3              ; ... fourth, the mothership)
                bne     nl_f3
                ldx     #s_mship
nl_f3:          jsr     message
                ldx     #SCORE+11       ; (the number: where the line has
                ldaa    sp_level        ; ... it, room for two digits)
                anda    #3
                bne     nl_f4
                ldx     #SCORE+6
nl_f4:
                clra
                ldab    sp_level
                std     sp_v
                cmpb    #10
                bcs     nl_f2
                ldd     #10
                jsr     digit
nl_f2:          ldd     #1
                jsr     digit
                ldaa    sp_level
                anda    #3
                bne     next_wave
                jmp     boss_start
; next_wave: three more aliens (the level's quota comes in threes)
next_wave:      ldaa    #GRACE
                staa    sp_grace
                inc     sp_wave
                ldaa    #NAL
                staa    sp_wleft
                ldx     #sp_al
                ldab    #NAL
                stab    sp_cnt
nw_b1:          ldaa    #$FF
                staa    A_LV,x
                stx     sp_op
                tst     sp_lead         ; (in a pause they come in after it)
                bne     nw_f1
                jsr     al_spawn
nw_f1:          ldx     sp_op
                ldab    #AL_SZ
                abx
                dec     sp_cnt
                bne     nw_b1
                rts
; new_round: the ship in the middle, rolling ahead; no shots; the wave's aliens
; still to be shot down far ahead
new_round:      tst     sp_boss         ; (the mothership: no light flashing)
                beq     nr_g0
                jsr     boss_calm
nr_g0:          tst     sp_rdy          ; (ready: doot-doot dooooo and a
                bne     nr_f0           ; ... pause, unless the game's lead
                ldx     #fx_ready       ; ... in has just had them)
                ldaa    #4
                jsr     snd_play
                ldaa    #PAUSE
                staa    sp_lead
                ldaa    #1              ; (then the aliens come in)
                staa    sp_leadk
                ldx     #s_player       ; (PLAYER 1  GET READY)
                jsr     message
nr_f0:          clr     sp_rdy
                ldaa    #GRACE
                staa    sp_grace
                ldaa    #(128-SHIP_W)/2
                staa    sp_sx
                ldd     #START_SP
                std     sp_speed
                clr     sp_crash
                clr     sp_fcd
                ldx     #sp_ps
                ldab    #NPS+NAS
nr_b1:          clr     S_ON,x
                pshb
                ldab    #SH_SZ
                abx
                pulb
                decb
                bne     nr_b1
                ldx     #sp_al          ; (the aliens out of sight meanwhile)
                ldab    #NAL
nr_b3:          clr     A_ON,x
                clr     A_BK,x
                clr     A_EX,x
                pshb
                ldab    #AL_SZ
                abx
                pulb
                decb
                bne     nr_b3
                tst     sp_lead         ; (no pause: in now)
                bne     nr_r
; spawn_live: the aliens still to be shot down, far ahead
spawn_live:     ldx     #sp_al
                ldab    #NAL
                stab    sp_cnt
nr_b2:          stx     sp_op
                tst     A_LV,x
                beq     nr_f1
                jsr     al_spawn
nr_f1:          ldx     sp_op
                ldab    #AL_SZ
                abx
                dec     sp_cnt
                bne     nr_b2
nr_r:           rts

; ------------------------------------------------------------- the status
; status: "SCORE 00000   SHIPS 3   LEFT 6", or a message for a while
status:         bsr     bonus           ; (an extra ship?)
                tst     sp_over         ; (game over: its message stays)
                bne     st_r
                tst     sp_msgt
                beq     st_f1
                dec     sp_msgt
                bne     st_r
                ldx     #SCORE          ; (the message done: the line again,
                ldd     #s_stat         ; ... every field to be written)
                jsr     text
                ldd     #$FFFF
                std     sp_shsc
                stab    sp_shsh
                stab    sp_shll
st_f1:          ldd     sp_score        ; (each field only when it changes)
                subd    sp_shsc
                beq     st_f2
                ldd     sp_score
                std     sp_shsc
                ldx     #SCORE+6
                jsr     num5
st_f2:          ldaa    sp_ships
                cmpa    sp_shsh
                beq     st_f3
                staa    sp_shsh
                ldx     #SCORE+20
                adda    #'0'
                jsr     chr
st_f3:          ldaa    sp_lleft
                cmpa    sp_shll
                beq     st_r
                staa    sp_shll
                ldx     #SCORE+29
                adda    #'0'
                jmp     chr
st_r:           rts
; bonus: an extra ship every BONUS_EVERY points (up to 9; while a
; message shows, it waits)
BONUS_EVERY     equ     5000
bonus:          tst     sp_msgt
                bne     bn_r
                ldd     sp_score
                subd    sp_nextb
                bcs     bn_r
                ldd     sp_nextb
                addd    #BONUS_EVERY
                bcc     bn_f1
                ldd     #$FFFF          ; (past the score's top: no more)
bn_f1:          std     sp_nextb
                ldaa    sp_ships
                cmpa    #9
                bcc     bn_f2
                inc     sp_ships
bn_f2:          ldx     #fx_bonus
                ldaa    #6
                jsr     snd_play
                ldx     #s_bonus
                jmp     message
bn_r:           rts
; message: the line at X shown for 2 seconds
message:        stx     sp_t
                ldd     sp_t
                ldx     #SCORE
                jsr     text
                ldaa    #120
                staa    sp_msgt
                rts
; num5: D (0-65535) as 5 digits at X; num3: as 3
num5:           std     sp_v
                ldd     #10000
                bsr     digit
                ldd     #1000
                bsr     digit
                bra     n3_f1
num3:           std     sp_v
n3_f1:          ldd     #100
                bsr     digit
                ldd     #10
                bsr     digit
                ldd     #1
digit:          std     sp_dd
                ldaa    #'0'-1
                staa    sp_c
                ldd     sp_v
dg_b1:          inc     sp_c
                subd    sp_dd
                bcc     dg_b1
                addd    sp_dd
                std     sp_v
                ldaa    sp_c
                jmp     chr
s_stat:         fcc     "SCORE 00000   SHIPS 3   LEFT 6  "
                fcb     0
s_wave:         fcc     "      WAVE 1    GET READY!      "
                fcb     0
s_mdone:        fcc     "MOTHERSHIP DESTROYED!   +2000   "
                fcb     0
s_mship:        fcc     " WAVE 4   MOTHERSHIP GET READY! "
                fcb     0
s_player:       fcc     "     PLAYER 1   GET READY!      "
                fcb     0
s_bonus:        fcc     "          EXTRA SHIP!           "
                fcb     0
s_over:         fcc     "GAME OVER            SCORE 00000"
                fcb     0
s_max:          fcc     "TOP SPEED 000                   "
                fcb     0

; ---------------------------------------------------------- the level end
; vic_start: the level's end: no aliens or shots left on screen
vic_start:      tst     sp_boss         ; (the mothership, if any, gone)
                beq     vs_f0
                jsr     ms_erase
                clr     sp_boss
                clr     sp_bend
vs_f0:          ldx     #fx_chime
                ldaa    #6
                jsr     snd_play
                ldaa    #1
                staa    sp_vic
                clr     sp_vt
                ldx     #sp_al
                ldab    #NAL
vs_b1:          clr     A_ON,x
                clr     A_BK,x
                clr     A_EX,x
                pshb
                ldab    #AL_SZ
                abx
                pulb
                decb
                bne     vs_b1
                ldx     #sp_ps
                ldab    #NPS+NAS
vs_b2:          clr     S_ON,x
                pshb
                ldab    #SH_SZ
                abx
                pulb
                decb
                bne     vs_b2
                rts

; victory: 1: the ship speeds up on its own; 2: it pulls away, shrinking a
; size every 8 frames, drifting to the middle; 3: at its smallest it
; swoops up, faster and faster, off the top; 4: a pause, then the next
; level
victory:        ldaa    sp_vic
                cmpa    #1
                bne     vi_2
                ldd     sp_speed        ; 1: up to VICSP
                addd    #4
                std     sp_t
                subd    #VICSP
                bge     vi_1a
                ldd     sp_t
                std     sp_speed
vi_1a:          inc     sp_vt
                ldaa    sp_vt
                cmpa    #40
                bcs     vi_r
                ldaa    #SHIP_Y         ; (to 2: the ship's place now an
                ldab    #32             ; ... object's, wiped by hand)
                mul
                addd    #SCREEN
                std     sp_t
                ldaa    sp_sxd
                cmpa    #$FF
                beq     vi_1b
                jsr     ship_wipe
vi_1b:          ldx     #fx_blast       ; (blast off)
                ldaa    #7
                jsr     snd_play
                ldaa    #4
                staa    sp_vk
                ldaa    sp_sx
                adda    #SHIP_W/2
                staa    sp_vx
                ldaa    #SHIP_Y+SHIP_H/2
                staa    sp_vy
                clr     sp_vt
                clr     sp_sst+2        ; (nothing drawn there yet)
                clr     sp_sst+3
                inc     sp_vic
vi_r:           rts
vi_2:           cmpa    #2
                bne     vi_3
                inc     sp_vt           ; 2: pulling away
                ldaa    sp_vt
                anda    #7
                bne     vi_2a
                tst     sp_vk
                beq     vi_2b
                dec     sp_vk
vi_2a:          ldaa    sp_vx           ; (to the middle)
                cmpa    #64
                beq     vi_2c
                bhi     vi_2d
                inca
                bra     vi_2e
vi_2d:          deca
vi_2e:          staa    sp_vx
vi_2c:          ldaa    sp_vt           ; (and up a little)
                anda    #3
                bne     vi_r
                dec     sp_vy
                rts
vi_2b:          inc     sp_vic          ; (to 3)
                clr     sp_vt
                rts
vi_3:           cmpa    #3
                bne     vi_4
                inc     sp_vt           ; 3: the swoop: up 1 + t / 4 a
                ldab    sp_vt           ; ... frame
                lsrb
                lsrb
                incb
                ldaa    sp_vy
                sba
                bcs     vi_3a
                cmpa    #4
                bcs     vi_3a
                staa    sp_vy
                rts
vi_3a:          inc     sp_vic          ; (gone: to 4)
                clr     sp_vt
                rts
vi_4:           inc     sp_vt           ; 4: a pause
                ldaa    sp_vt
                cmpa    #90
                bcs     vi_r
                inc     sp_level
                jmp     new_level

; --------------------------------------------------------------- the sound
; Effects: segments of fcb FRAMES, MODE (0 rest, 1 tone, $80 noise); fdb
; HALF (cycles between speaker events: a tone is 447443 / HALF Hz),
; SWEEP (added to HALF each frame); ended by fcb 0.  One plays at a time;
; a new one starts only if its priority is as high.  With none, while
; you're flying, the engine: noise, quicker as you speed up.  (A speaker
; event costs about 130 cycles: high notes cost the CPU most.)
SND_MIN         equ     150             ; the least HALF
SEG             macro   frames,mode,half,sweep
                fcb     frames,mode
                fdb     half,sweep
                endm
G4              equ     1141            ; (half periods)
C5              equ     855
E5              equ     679
G5              equ     571
C6              equ     428
fx_ready:       SEG     7,1,C5,0        ; doot-doot dooooo: player one,
                SEG     4,0,C5,0        ; ... ready
                SEG     7,1,C5,0
                SEG     4,0,C5,0
                SEG     32,1,G5,0
                fcb     0
fx_zap:         SEG     5,1,1000,90     ; your shot: a falling zap
                fcb     0
fx_boom:        SEG     20,$80,900,50   ; an alien shot down
                fcb     0
fx_drop:        SEG     8,1,1400,-80    ; a bomb dropped: a rising bloop
                fcb     0
fx_crash:       SEG     50,$80,1000,25  ; your ship
                fcb     0
fx_chime:       SEG     5,1,C5,0        ; the wave shot down
                SEG     5,1,E5,0
                SEG     5,1,G5,0
                SEG     18,1,C6,0
                fcb     0
fx_bonus:       SEG     4,1,G5,0        ; an extra ship: a fanfare
                SEG     4,1,C6,0
                SEG     4,1,G5,0
                SEG     4,1,C6,0
                SEG     16,1,G5,0
                fcb     0
fx_blast:       SEG     100,$80,1800,-12 ; blast off: a rising whoosh
                fcb     0

; snd_play: start the effect X at priority A (unless one higher plays)
snd_play:       cmpa    sp_epri
                bcs     sp_r
                staa    sp_epri
                stx     sp_eptr
                clr     sp_eleft
sp_r:           rts

; snd_frame: once a frame: the effect on a frame, or the engine
snd_frame:      ldx     sp_eptr
                beq     sf_eng
                tst     sp_eleft
                bne     sf_run
                ldaa    0,x             ; (its next segment)
                beq     sf_end
                staa    sp_eleft
                ldd     2,x
                std     sp_shalf
                ldd     4,x
                std     sp_esw
                ldaa    1,x
                ldab    #6
                abx
                stx     sp_eptr
                bsr     snd_set
sf_run:         dec     sp_eleft        ; (a frame of it: the sweep)
                ldd     sp_shalf
                addd    sp_esw
                std     sp_t
                subd    #SND_MIN
                bpl     sf_f1
                ldd     #SND_MIN
                std     sp_t
sf_f1:          ldd     sp_t
                std     sp_shalf
                rts
sf_end:         ldd     #0              ; (done)
                std     sp_eptr
                clr     sp_epri
sf_eng:         jsr     playing         ; the engine, while you fly: noise,
                bne     sf_off          ; ... HALF 5000 - 24 x your speed
                ldd     sp_speed
                bpl     sf_f2
                ldd     #0
sf_f2:          asld                    ; (x 24: x 8 + x 16)
                asld
                asld
                std     sp_t
                asld
                addd    sp_t
                std     sp_t
                ldd     #5000
                subd    sp_t
                std     sp_shalf
                ldaa    #$80
                bra     snd_set
sf_off:         clra
; snd_set: the speaker's mode A (0 silent, 1 tone, $80 noise)
snd_set:        tsta
                beq     ss_off
                staa    sp_smode
                tst     sp_son
                bne     ss_r
                ldd     FRC             ; (starting: the first event soon)
                addd    #200
                std     sp_snext
                ldaa    #1
                staa    sp_son
ss_r:           rts
ss_off:         clr     sp_son
                clr     sp_spk
                rts

; ---------------------------------------------------------- the mothership
; ms_draw: the mothership at MS_X, MS_Y from ms_data (run-length coded:
; pairs N, BYTE a row, 16 bytes a row; sky bytes skipped)
MS_UPPER        equ     18              ; the hull's rows above its rim
ms_draw:        clr     sp_msw          ; (every other appearance, from
                ldaa    sp_level        ; ... the second, WAVE 8: its upper
                anda    #4              ; ... hull's yellow and red
                bne     md_f0           ; ... swapped)
                com     sp_msw
md_f0:          ldx     #ms_data
                stx     sp_msd
                ldx     #SCREEN+MS_Y*32+MS_X
                stx     sp_mss
                ldaa    #MS_ROWS
                staa    sp_msr
md_row:         ldaa    sp_msr          ; (below the upper hull: as it is)
                cmpa    #MS_ROWS-MS_UPPER
                bne     md_f1
                clr     sp_msw
md_f1:          ldaa    #16
                staa    sp_msn
md_b1:          ldx     sp_msd          ; (a run)
                ldab    0,x
                ldaa    1,x
                inx
                inx
                stx     sp_msd
                pshb
                ldx     sp_mss
                cmpa    #$AA
                beq     md_skip
                tst     sp_msw          ; (swapped: a pixel's high bit
                beq     md_st           ; ... flips where its low bit is
                staa    sp_mt           ; ... set: yellow 01 <-> red 11)
                anda    #$55
                asla
                eora    sp_mt
md_st:          staa    0,x
                inx
                decb
                bne     md_st
                bra     md_nx
md_skip:        abx
md_nx:          stx     sp_mss
                pulb
                ldaa    sp_msn
                sba
                staa    sp_msn
                bne     md_b1
                ldab    #32-16          ; (the row done)
                abx
                stx     sp_mss
                dec     sp_msr
                bne     md_row
                rts
; ms_erase: sky where the mothership is (the hook's last byte, there, is
; sky, $AA, already: storing it changes nothing)
ms_erase:       ldx     #SCREEN+MS_Y*32+MS_X
                ldab    #MS_ROWS
                ldaa    #$AA
me_b1:          pshb
                ldab    #16
me_b2:          staa    0,x
                inx
                decb
                bne     me_b2
                ldab    #32-16
                abx
                pulb
                decb
                bne     me_b1
                rts

; -------------------------------------------------- the mothership's stage
; Every fourth WAVE the mothership hovers over the sky, with one escort.
; Its five lights take turns: one picked at random flashes red for
; FLASH_T frames, then drops a bomb at you; shot LT_HITS times a light
; goes dark.  Your shots, at full range, climb straight up: one meeting
; its underside under a lit light hits it.  All five dark, it bursts
; apart and you blast off.  Nothing is drawn over it (bombs start under
; it, climbing shots stop at it, the escort keeps below it), so it's
; drawn once; only its lights change.
LT_HITS         equ     5
LT_RED          equ     2               ; hits left at which a pod shows red
FLASH_T         equ     30
RISE_SPD        equ     5               ; a climbing shot: scanlines a frame
PS_BRANGE       equ     52              ; your shots' range in the stage: at
                                        ; ... 52, the perspective draws a
                                        ; ... shot in by 2/3 of your ship's
                                        ; ... offset: its range spans all
                                        ; ... five lights
boss_start:     ldaa    #$FF
                staa    sp_boss
                ldaa    #5
                staa    sp_lleft
                ldx     #sp_lth
                ldab    #5
                ldaa    #LT_HITS
bs_b1:          staa    0,x
                inx
                decb
                bne     bs_b1
                jsr     ms_draw
                ldx     #ms_under       ; (its underside, in RAM: it opens
                stx     sp_src          ; ... up where a pod goes)
                ldx     #sp_under
                stx     sp_dst
                ldd     #32
                std     sp_n2
                jsr     cpy
                clr     sp_bpause
                ldaa    #$FF
                staa    sp_lact
                clr     sp_lht
                clr     sp_bend
                ldaa    #120
                staa    sp_ltm
                ldx     #sp_al          ; (one escort)
                ldaa    #$FF
                staa    A_LV,x
                clr     A_LV+AL_SZ,x
                clr     A_LV+2*AL_SZ,x
                tst     sp_lead
                bne     bs_r
                jsr     al_spawn
bs_r:           rts

; boss_calm: no light flashing (a new round)
boss_calm:      tst     sp_lht
                beq     bc_f1
                clr     sp_lht
                ldaa    sp_lhi
                jsr     light_show
bc_f1:          ldaa    sp_lact
                bmi     bc_f2
                jsr     light_show
                ldaa    #$FF
                staa    sp_lact
bc_f2:          ldaa    #120
                staa    sp_ltm
                rts

; boss_move: a frame of the stage
boss_move:      tst     sp_bpause       ; the moment after: then blast off
                beq     bm_g8
                dec     sp_bpause
                bne     bm_r0
                jmp     vic_start
bm_r0:          rts
bm_g8:          tst     sp_bend         ; bursting apart?
                bne     bm_g7
                jmp     bm_live
bm_g7:
                dec     sp_bend
                beq     bm_done
                ldaa    #MODE_CG6       ; (the sky flashes)
                ldab    sp_bend
                andb    #4
                beq     bm_g0
                oraa    #VDG_CSS
bm_g0:          staa    sp_modes
                ldab    sp_bend         ; (the din, kept going)
                andb    #15
                bne     bm_g1
                ldx     #fx_crash
                ldaa    #5
                jsr     snd_play
bm_g1:          ldaa    sp_bend         ; (a big burst every 4 frames,
                anda    #3              ; ... here and there on it, in
                beq     bm_g4           ; ... each slot by turn)
                rts
bm_g4:
                ldaa    sp_bend
                lsra
                lsra
bm_g2:          cmpa    #3
                bcs     bm_g3
                suba    #3
                bra     bm_g2
bm_g3:          ldab    #AL_SZ
                mul
                addd    #sp_al
                std     sp_t
                ldx     sp_t
                clr     A_ON,x
                clr     A_BK,x
                ldab    #EX_FRAMES
                stab    A_EX,x
                ldd     #61*256         ; (near: drawn at full size, over
                std     A_NZ,x          ; ... the mothership's hull)
                jsr     rnd
                anda    #31
                suba    #16
                staa    A_X,x
                jsr     rnd
                anda    #15
                adda    #9
                staa    A_H,x
                rts
bm_done:        ldaa    #MODE_CG6       ; (the sky as it was, empty: its
                staa    sp_modes        ; ... bonus, a moment, then off)
                jsr     ms_erase
                ldd     sp_score
                addd    #2000
                std     sp_score
                ldx     #s_mdone
                jsr     message
                ldaa    #90
                staa    sp_bpause
                rts
bm_live:        tst     sp_lht          ; (a light just hit: red a moment)
                beq     bm_f1
                dec     sp_lht
                bne     bm_f1
                ldaa    sp_lhi
                cmpa    sp_lact
                beq     bm_f1
                jsr     light_show
bm_f1:          dec     sp_ltm          ; (the lights' turns)
                beq     bm_turn
                ldaa    sp_lact
                bmi     bm_r
                clrb                    ; (the one whose turn it is
                ldaa    sp_ltm          ; ... flashes)
                anda    #4
                beq     bm_f2
                incb
bm_f2:          ldaa    sp_lact
                jmp     light_set
bm_r:           rts
bm_turn:        ldaa    sp_lact
                bmi     bm_pick
                jsr     light_drop      ; (its bomb)
                ldaa    sp_lact
                jsr     light_show
                ldaa    #$FF
                staa    sp_lact
                bra     set_interval
bm_pick:        jsr     rnd             ; (the next: a lit one, from a
                anda    #7              ; ... random start)
                cmpa    #5
                bcs     bm_f3
                suba    #5
bm_f3:          ldab    #5
bm_b1:          ldx     #sp_lth
                pshb
                tab
                abx
                pulb
                tst     0,x
                bne     bm_got
                inca
                cmpa    #5
                bne     bm_f4
                clra
bm_f4:          decb
                bne     bm_b1
                rts                     ; (none lit)
bm_got:         staa    sp_lact
                ldaa    #FLASH_T
                staa    sp_ltm
                rts
; set_interval: the frames till the next light's turn: 16 + 6 a light
; still lit, + up to 31 (sooner as they go dark)
set_interval:   ldaa    sp_lleft
                ldab    #6
                mul
                addb    #16
                stab    sp_c
                jsr     rnd
                anda    #31
                adda    sp_c
                staa    sp_ltm
                rts

; pod_gone: pod sp_li gone: a burst where it hung (in an alien's slot,
; 1 or 2), and the underside there the hull's (sp_under)
pod_gone:       ldaa    sp_li
                bsr     light_at
                stx     sp_t
                ldx     #sp_al+AL_SZ    ; (a free slot: 1, else 2)
                tst     A_EX,x
                beq     pg_f1
                ldx     #sp_al+2*AL_SZ
pg_f1:          clr     A_ON,x
                clr     A_BK,x
                ldab    #EX_FRAMES
                stab    A_EX,x
                ldd     #BOSS_NZ*256
                std     A_NZ,x
                pshx
                ldx     sp_t
                ldaa    22,x
                ldab    23,x
                pulx
                staa    A_X,x
                stab    A_H,x
                ldx     sp_t            ; (the underside)
                ldab    24,x
                ldaa    25,x
                staa    sp_c
                ldaa    26,x
                ldx     #sp_under
                abx
pg_b1:          staa    0,x
                inx
                dec     sp_c
                bne     pg_b1
                rts

; light_at: X = light A's entry in the lights table
light_at:       ldab    #LT_SZ
                mul
                addd    #lights
                std     sp_lp
                ldx     sp_lp
                rts
; light_drop: light A's bomb, aimed at you
light_drop:     bsr     light_at
                ldaa    22,x
                staa    sp_px
                ldaa    #BOSS_BH
                staa    sp_ph
                ldd     #BOSS_NZ*256
                std     sp_t
                jmp     as_fire_at
; light_show: pod A as it is: untouched (yellow), damaged (red), gone
light_show:     ldx     #sp_lth
                tab
                abx
                ldab    #2
                tst     0,x
                beq     light_set
                ldab    0,x
                cmpb    #LT_RED+1
                ldab    #0
                bcc     light_set
                incb
; light_set: pod A in state B (0 yellow, 1 red, 2 gone)
light_set:      stab    sp_ls
                bsr     light_at
                ldd     0,x             ; (its first byte)
                std     sp_la
                ldaa    2,x
                staa    sp_ln
                ldab    sp_ls           ; (its bytes in that state: three
                ldaa    #6              ; ... rows of two)
                mul
                addb    #3
                abx
                ldd     0,x
                std     sp_lv
                ldd     2,x
                std     sp_lv2
                ldd     4,x
                std     sp_lv3
                ldx     sp_la
                ldaa    sp_lv
                staa    0,x
                ldaa    sp_lv2
                staa    32,x
                ldaa    sp_lv3
                staa    64,x
                ldab    sp_ln
                cmpb    #2
                bne     ls_r
                ldaa    sp_lv+1
                staa    1,x
                ldaa    sp_lv2+1
                staa    33,x
                ldaa    sp_lv3+1
                staa    65,x
ls_r:           rts

; ps_rise: your shot (sp_sp) climbing: up RISE_SPD; reaching the
; mothership's underside (ms_under: its bottom edge, wherever it is): a
; light's hit there, and the shot's spent (never drawn over the hull)
ps_rise:        ldaa    S_H,x
                suba    #RISE_SPD
                bcs     pr_off
                cmpa    #4
                bcs     pr_off
                staa    S_H,x
                ldab    S_X,x           ; (under the mothership? its
                subb    #MS_X*4         ; ... underside there: sp_under,
                bcs     pr_r            ; ... a 2-pixel column at a time)
                cmpb    #64
                bcc     pr_r
                lsrb
                ldx     #sp_under
                abx
                ldab    0,x
                beq     pr_r1
                addb    #2              ; (the shot's top at it: stopped,
                cba                     ; ... before it's drawn over it)
                bhi     pr_r1
                ldx     sp_sp
                ldaa    S_X,x
                jsr     boss_hit
                ldx     sp_sp
pr_off:         clr     S_ON,x
pr_r:           jmp     pm_nx
pr_r1:          ldx     sp_sp
                jmp     pm_nx

; boss_hit: a shot meets the mothership's underside at across A (pixels)
boss_hit:       staa    sp_c2
                clr     sp_li
bh_b1:          ldaa    sp_li
                jsr     light_at
                ldaa    21,x            ; (a light within 3 pixels?)
                suba    sp_c2
                bpl     bh_f1
                nega
bh_f1:          cmpa    #3
                bls     bh_g1
bh_j:           jmp     bh_n
bh_g1:          ldx     #sp_lth         ; (still lit?)
                ldab    sp_li
                abx
                tst     0,x
                beq     bh_j
                dec     0,x             ; (a hit)
                ldd     sp_score
                addd    #50
                std     sp_score
                pshx
                ldx     #fx_boom
                ldaa    #3
                jsr     snd_play
                pulx
                tst     0,x
                bne     bh_hurt
                ldaa    sp_li           ; (gone now: a burst where it hung,
                ldab    #2              ; ... and shots climb past to the
                jsr     light_set       ; ... hull)
                jsr     pod_gone
                dec     sp_lleft
                ldd     sp_score
                addd    #250
                std     sp_score
                ldaa    sp_li
                cmpa    sp_lact
                bne     bh_f2
                ldaa    #$FF
                staa    sp_lact
                jsr     set_interval
bh_f2:          tst     sp_lleft        ; (all gone: it bursts apart, 4
                bne     bh_r            ; ... seconds; the escort's gone)
                ldaa    #240
                staa    sp_bend
                ldx     #sp_al
                clr     A_ON,x
                clr     A_BK,x
                clr     A_LV,x
                ldx     #sp_as          ; (and no bombs left falling: the
                ldab    #NAS            ; ... moment is yours)
bh_b2:          clr     S_ON,x
                pshb
                ldab    #SH_SZ
                abx
                pulb
                decb
                bne     bh_b2
                ldx     #fx_crash
                ldaa    #5
                jmp     snd_play
bh_hurt:        ldaa    sp_li           ; (hurt: red, flashing a moment)
                ldab    #1
                jsr     light_set
                ldaa    sp_li
                staa    sp_lhi
                ldaa    #8
                staa    sp_lht
bh_r:           rts
bh_n:           inc     sp_li
                ldaa    sp_li
                cmpa    #5
                beq     bh_x
                jmp     bh_b1
bh_x:           rts

; rnd: A = a pseudo-random byte (an 8-bit LFSR); B, X kept
rnd:            ldaa    sp_rnd
                bne     rn_f1
                inca
rn_f1:          lsla
                bcc     rn_f2
                eora    #$1D
rn_f2:          staa    sp_rnd
                rts

; ------------------------------------------------------------- the text
; chr: the character A at X (6847 internal; sp_inv: $40 dark on green, 0
; light on dark); X on
chr:            anda    #$3F
                oraa    sp_inv
                staa    0,x
                inx
                rts
; text: the string at D (0 ends it) from X
text:           std     sp_s
tx_b1:          stx     sp_t
                ldx     sp_s
                ldaa    0,x
                beq     tx_end
                inx
                stx     sp_s
                ldx     sp_t
                bsr     chr
                bra     tx_b1
tx_end:         rts
s_holds:        fcc     "THIS ROW ON TOP? HIT S          "
                fcb     0
s_cal:          fcc     "THIS ROW ON TOP? PRESS SPACE    "
                fcc     "THIS ROW ON TOP? HIT A          "
                fcc     "THIS ROW ON TOP? HIT A          "
                fcc     "THIS ROW ON TOP? HIT A          "
                fcc     "THIS ROW ON TOP? HIT A          "
                fcc     "THIS ROW ON TOP? HIT A          "
                fcc     "THIS ROW ON TOP? HIT A          "
                fcc     "THIS ROW ON TOP? HIT A          "
                fcb     0

; ------------------------------------------------------------ the pictures
; cal_pic: the CG6 band, for putting the picture in place: its rows
; hold text, "THIS ROW ON TOP? HIT S" (seen in CG6, a field of colored
; specks): if the split to the text band comes too soon, by however much
; (even one scanline), the first row the band shows is one of these.
cal_pic:        ldx     #SCREEN
                ldab    #TOP_LINES
cp_b1:          pshb
                stx     sp_scr
                ldd     #s_holds
                std     sp_s
cp_b2:          ldx     sp_s            ; (a row of the text, around the
                ldaa    0,x             ; ... ROM's hook)
                beq     cp_f1
                inx
                stx     sp_s
                anda    #$3F
                oraa    #$40
                ldx     sp_scr
                cpx     #SCR_HOOK
                bcs     cp_f0
                cpx     #SCR_HOOK+3
                bcs     cp_f2
cp_f0:          staa    0,x
cp_f2:          inx
                stx     sp_scr
                bra     cp_b2
cp_f1:          ldx     sp_scr
                pulb
                decb
                bne     cp_b1
                rts
; fill32x: X: 32 bytes of A (B lost); X on.  The pictures are drawn
; straight to the screen with the interrupts on (a missed event would lose
; the picture's place), so the ROM's hook, a JMP in the CG6 band ($4206),
; is stepped around.
fill32x:        cpx     #SCR_HOOK&$FFE0
                beq     fx_hook
                ldab    #32
fx_b1:          staa    0,x
                inx
                decb
                bne     fx_b1
                rts
fx_hook:        ldab    #SCR_HOOK&$1F   ; (the hook's row: up to it,
fx_b2:          staa    0,x             ; ... past it)
                inx
                decb
                bne     fx_b2
                inx
                inx
                inx
                ldab    #32-3-(SCR_HOOK&$1F)
fx_b3:          staa    0,x
                inx
                decb
                bne     fx_b3
                rts
; title: the title screen (text mode; the timer's not running yet), till
; SPACE is pressed and let go
; (s_title: 12 rows from row 4, the last the text screen's 16th: more
; would run past the screen, onto the ROM's hook)
title:          ldaa    #MODE_TEXT
                staa    VDG
                ldx     #SCREEN         ; (blank: dark-on-green spaces)
                ldaa    #$60
ti_b1:          staa    0,x
                inx
                cpx     #SCREEN+512
                bne     ti_b1
                ldaa    #$40
                staa    sp_inv
                ldx     #SCREEN+4*32
                ldd     #s_title
                jsr     text
ti_b2:          jsr     kbd_read        ; (SPACE down ...)
                ldaa    joy
                bita    #J_FIRE
                beq     ti_b2
ti_b3:          jsr     kbd_read        ; (... and up)
                ldaa    joy
                bita    #J_FIRE
                bne     ti_b3
                rts
s_title:        fcc     "          PLANET ZORP!          "
                fcc     "                                "
                fcc     "                                "
                fcc     "   THREE VIDEO MODES AT ONCE    "
                fcc     "   ON A STOCK TRS-80 MC-10      "
                fcc     "   WITH TANDY'S 16K PACK        "
                fcc     "                                "
                fcc     "                                "
                fcc     "      PRESS SPACE TO START      "
                fcc     "                                "
                fcc     "                                "
                fcc     "         AN ABENE GAME          "
                fcb     0
s_title_end:

; play_pic: the CG6 band: blue sky down to a red horizon
play_pic:       ldx     #SCREEN
                clrb
pp_b1:          ldaa    #$AA            ; (the sky: blue)
                cmpb    #HORIZON
                bcs     pp_f1
                ldaa    #$FF            ; (the horizon: red, $FF, the same
                cmpb    #HORIZON        ; ... in CG6 and SG6: the switch to
                                        ; ... the ground may come anywhere
                                        ; ... in its scanline, unseen)
                beq     pp_f1
                clra                    ; (beyond it: green)
pp_f1:          pshb
                jsr     fill32x
                pulb
                incb
                cmpb    #TOP_LINES
                bne     pp_b1
                rts

; cpy: sp_n2 bytes from sp_src to sp_dst
cpy:            ldd     sp_n2
                beq     cy_r
                subd    #1
                std     sp_n2
                ldx     sp_src
                ldaa    0,x
                inx
                stx     sp_src
                ldx     sp_dst
                staa    0,x
                inx
                stx     sp_dst
                bra     cpy
cy_r:           rts

; ------------------------------------------------------------------- keys
; press: C set if key A ('@'-'_') went down since the last look; B its bit
; in sp_kprev
press:          stab    sp_c
                bsr     keydn
                bne     pr_up
                ldaa    sp_kprev        ; (down: new?)
                tab
                orab    sp_c
                stab    sp_kprev
                anda    sp_c
                bne     pr_no
                sec
                rts
pr_up:          ldaa    sp_c            ; (up)
                coma
                anda    sp_kprev
                staa    sp_kprev
pr_no:          clc
                rts
; keydn: Z set if key A ('0'-'?' or '@'-'_') is down
keydn:          psha
                anda    #7              ; (its column: that strobe low)
                tab
                ldaa    #$FE
kd_b1:          tstb
                beq     kd_f1
                sec
                rola
                decb
                bra     kd_b1
kd_f1:          staa    P1DAT
                pula
                lsra                    ; (its row: that bit: '@'-'_' rows
                lsra                    ; ... 0-3, '0'-'?' rows 4-5)
                lsra
                cmpa    #8
                bcc     kd_f3
                adda    #4+8-6
kd_f3:          suba    #8
                tab
                ldaa    #1
kd_b2:          tstb
                beq     kd_f2
                asla
                decb
                bra     kd_b2
kd_f2:          anda    KBD
                ldab    #$FF
                stab    P1DAT
                tsta
                rts

#include "input.asm"

                if      * > ISR
                error   "the code runs into the ISR"
                endif
                if      s_title_end-s_title > 12*32+1
                error   "the title runs past the text screen"
                endif
                if      (RSHIP_XMIN|RSHIP_XMAX|((128-SHIP_W)/2))&1
                error   "the ship's x must stay even (its code has shifts 0, 2)"
                endif
#if MEM_20K
                if      ISR+3 > BSS
                error   "the ISR's JMP runs into BSS"
                endif
#endif

                org     BSS
sp_phase        rmb     1               ; the next event: 0 top, 1 ground,
                                        ; ... 2 status line, 3 border
sp_frame        rmb     1               ; frames (the top events)
sp_low          rmb     1               ; ground events (the beam leaves CG6)
sp_lw           rmb     1
sp_modes        rmb     4               ; each band's mode
sp_held         rmb     1               ; frames a key has been held
sp_kprev        rmb     1               ; V down last time
sp_speed        rmb     2               ; your speed (ground units a frame)
sp_maxsp        rmb     2               ; ... its top
sp_pos          rmb     2               ; the ground's place
sp_gcol         rmb     1               ; the ground's color bits ($80/$C0)
sp_bits         rmb     2               ; ground: lit block rows
sp_fm           rmb     1               ; ... a cell's block bits,
sp_dp           rmb     2               ; ... the road's descriptors,
sp_scr          rmb     2               ; ... the screen,
sp_full         rmb     1               ; ... a cell wholly in the road,
sp_cb           rmb     1               ; ... a black cell,
sp_rb           rmb     1               ; ... the row's lit blocks,
sp_nb           rmb     1               ; ... black cells a side,
sp_ne           rmb     1               ; ... edge cells a side
sp_hook         rmb     2
sp_t            rmb     2
sp_s            rmb     2
sp_c            rmb     1
sp_c2           rmb     1
sp_n            rmb     1
sp_n2           rmb     2
sp_src          rmb     2
sp_dst          rmb     2
sp_inv          rmb     1               ; chr: $40 dark on green, 0 inverse
sp_jmp          rmb     3               ; JMP to a sprite's code
sp_sx           rmb     1               ; the ship's x (pixels)
sp_sxd          rmb     1               ; ... where drawn ($FF: not)
sp_shx          rmb     1               ; ... across, as the aliens count it
sp_xr           rmb     2               ; ... its range: least, most x
sp_fcd          rmb     1               ; frames till you can fire again
sp_al           rmb     NAL*AL_SZ       ; the aliens
sp_ps           rmb     NPS*SH_SZ       ; your shots
sp_as           rmb     NAS*SH_SZ       ; ... theirs (after yours)
sp_sst          rmb     4               ; the ship's place drawn (leaving)
sp_cnt          rmb     1               ; loops
sp_cnt2         rmb     1
sp_op           rmb     2               ; ... an object
sp_sp           rmb     2               ; ... a shot
sp_sg           rmb     1               ; a sign
sp_dv           rmb     1               ; sdiv's divisor
sp_px           rmb     1               ; project: across,
sp_ph           rmb     1               ; ... height,
sp_rc           rmb     1               ; ... 256 / distance
sp_od           rmb     2               ; obj_draw: the sprite,
sp_ok           rmb     1               ; ... its size,
sp_ocx          rmb     1               ; ... middle,
sp_ocy          rmb     1
sp_ox           rmb     1               ; ... left,
sp_os           rmb     2               ; ... the place
sp_oh           rmb     1               ; ... height
sp_best         rmb     1               ; ps_move: the nearest across,
sp_tgh          rmb     1               ; ... its height
sp_gt           rmb     1               ; glide: the target,
sp_gs           rmb     1               ; ... the step,
sp_gc           rmb     1               ; ... where it is
sp_hw           rmb     2               ; hook_wait: OCR
sp_hx           rmb     2               ; draw_at: the address
sp_off          rmb     1               ; project: nonzero, off the screen
sp_mdirty       rmb     1               ; the moon wants redrawing
sp_boss         rmb     1               ; $FF: a mothership stage
sp_bend         rmb     1               ; ... frames of its bursting apart
sp_lth          rmb     5               ; ... its lights' hits left
sp_lact         rmb     1               ; ... the light whose turn it is
                                        ; ... ($FF: none)
sp_ltm          rmb     1               ; ... frames till the next turn
sp_lhi          rmb     1               ; ... a light just hit,
sp_lht          rmb     1               ; ... frames it stays red
sp_li           rmb     1               ; boss_hit: a light
sp_ls           rmb     1               ; light_set: the state,
sp_lp           rmb     2               ; ... the entry,
sp_la           rmb     2               ; ... the first byte,
sp_ln           rmb     1               ; ... bytes,
sp_lv           rmb     2               ; ... values
sp_lv2          rmb     2
sp_lv3          rmb     2
sp_under        rmb     32              ; the mothership's underside (pods go)
sp_bpause       rmb     1               ; frames of the moment after it
sp_msd          rmb     2               ; ms_draw: the data,
sp_mss          rmb     2               ; ... the screen,
sp_msr          rmb     1               ; ... rows,
sp_msn          rmb     1               ; ... bytes left in the row
sp_msw          rmb     1               ; ... $FF: upper hull recolored
sp_mt           rmb     1               ; ... a byte being recolored
sp_grace        rmb     1               ; frames before the aliens may fire
sp_nspk         rmb     1               ; the speaker's next bit
sp_kind         rmb     1               ; the timer's next event: 0 display,
                                        ; ... 1 speaker
sp_dnext        rmb     2               ; the next display event's time
sp_snext        rmb     2               ; the next speaker event's time
sp_shalf        rmb     2               ; ... cycles between them
sp_son          rmb     1               ; ... nonzero: sound on
sp_smode        rmb     1               ; ... $80 noise, else a tone
sp_spk          rmb     1               ; the speaker bit ($80 or 0)
sp_vcur         rmb     1               ; the mode the VDG's showing
sp_t2           rmb     2               ; (the ISR's)
sp_gprev        rmb     5               ; ground: each row's byte written
sp_gp           rmb     2               ; ... (the next of them)
sp_shsc         rmb     2               ; status: the score shown,
sp_shsh         rmb     1               ; ... ships,
sp_shll         rmb     1               ; ... aliens left
sp_nrnd         rmb     1               ; noise
sp_eptr         rmb     2               ; the effect playing (0: none),
sp_eleft        rmb     1               ; ... frames left in its segment,
sp_epri         rmb     1               ; ... its priority
sp_esw          rmb     2               ; ... its sweep a frame
sp_rdy          rmb     1               ; $FF: the next round's ready call
                                        ; ... is already played
sp_lead         rmb     1               ; frames of a pause left
sp_leadk        rmb     1               ; ... then: 0 the first WAVE, 1 the
                                        ; ... aliens come in
sp_orel         rmb     1               ; game over: $FF once SPACE was up
sp_crash        rmb     1               ; frames of a crash left
sp_over         rmb     1               ; frames of "game over" left
sp_vic          rmb     1               ; the level's end: its stage (0: none)
sp_vt           rmb     1               ; ... frames into it
sp_vk           rmb     1               ; ... the ship's size,
sp_vx           rmb     1               ; ... middle across,
sp_vy           rmb     1               ; ... and down
sp_score        rmb     2
sp_nextb        rmb     2               ; the score for the next extra ship
sp_ships        rmb     1
sp_level        rmb     1
sp_wave         rmb     1               ; waves begun (from 0)
sp_wleft        rmb     1               ; aliens left: this wave,
sp_lleft        rmb     1               ; ... this level
sp_msgt         rmb     1               ; frames the message has left
sp_v            rmb     2               ; num5
sp_dd           rmb     2
sp_rnd          rmb     1
                if      * > BSS_END
                error   "the variables run past BSS_END"
                endif
