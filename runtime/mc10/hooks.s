; plm01 hooks for the Tandy MC-10 (with the 16K RAM pack) and the Matra &
; Hachette Alice, under Micro Color BASIC, for ld01: libhooks.a, linked
; with -Lruntime/mc10 -lhooks.  One library serves both machines: the
; Alice's ROM differs from the MC-10's only in its keyboard routine and
; tables ($F85F-$F9C5), and every address used here is the same in both.
;
; Build and run (the program must not load below $5000: $4000-$4FFF is
; the screen, BASIC's RAM vectors and variables, and its stack):
;     plmc01 -o prog.s prog.plm
;     as01 -o prog.o prog.s
;     ld01 -T0x5000 -Lruntime -Lruntime/mc10 -o prog.aout -Cplm prog.o -lhooks -lplm
;     objcopy01 -O c10 -n PROG prog.aout prog.c10
;     CLEAR 100,20480 : CLOADM : EXEC
;
; The program runs on BASIC's stack (RT_STACKTOP = 0) and returns to
; BASIC when it ends, on HALT, or on EXIT, which ignores the exit status.
; Output goes through the ROM's CHROUT, so it follows the device number
; at $E8 (the screen unless BASIC's LPRINT set it); input comes from the
; keyboard through POLCAT.
;
; Hook ABI (see the manual): EXTERNAL procedures receive each argument as
; a 16-bit word pushed left to right; after TSX the return address is at
; 0,X and the last argument at 2,X.  The last argument is also in D on
; entry.  The caller removes the arguments.  BYTE results are returned in
; B, ADDRESS results in D.  Hooks may change A, B, X and CC.
	.TEXT
	EXPORT	RT_STACKTOP,RT_CYCLES100,RT_TIMEK
	EXPORT	PLM_EXIT,PLM_HALT,PLM_SETINT
	EXPORT	PUTCH,GETCH,PUTDEC,EXIT,CLS
	IMPORT	RT_DIV16
	.BSS
	IMPORT	RT_ENTRYS	; (crtplm.o has it in .BSS)
	.TEXT

RT_STACKTOP	EQU	0		; keep BASIC's stack
RT_CYCLES100	EQU	89		; TIME: E = 3.579545 MHz / 4 = 0.894886 MHz
RT_TIMEK	FCB	(RT_CYCLES100-13)/5	; for RT_TIME: 15, a unit of 90 cycles

ROM_POLCAT	EQU	$FFDC		; vector: poll the keyboard; A = key, Z set if none
ROM_CHROUT	EQU	$FFDE		; vector: output A to device $E8 (0 = screen)
ROM_CLS	EQU	$FBD4		; clear the screen with B, home the cursor
MC10_VECS	EQU	$4200		; the RAM vectors: a JMP (or RTI) per interrupt

; end of program; back to BASIC with the exit status in B (which EXEC
; ignores).  Puts back the RAM vectors PLM_SETINT changed and returns with
; interrupts masked, as BASIC runs.
PLM_EXIT	SEI
	STAB	MC10_RC
	LDX	#MC10_VECS
	STX	MC10_DST
	LDX	#MC10_SAVE
PLM_EXIT1	TST	3,X		; changed?
	BEQ	PLM_EXIT2
	CLR	3,X
	PSHX
	BSR	MOVE3		; the old contents back into the vector
	PULX
PLM_EXIT2	LDD	MC10_DST
	ADDD	#3
	STD	MC10_DST
	INX
	INX
	INX
	INX
	CPX	#MC10_SAVE+28
	BNE	PLM_EXIT1
	LDAB	MC10_RC
	LDS	RT_ENTRYS
	RTS

; HALT statement: also back to BASIC
PLM_HALT	CLRB
	BRA	PLM_EXIT

; EXIT: PROCEDURE (CODE) EXTERNAL; DECLARE CODE BYTE;
EXIT	BRA	PLM_EXIT

; copy 3 bytes from X to the address in MC10_DST; changes A, B, X
MOVE3	LDAA	0,X
	LDAB	1,X
	PSHB
	PSHA
	LDAB	2,X
	LDX	MC10_DST
	STAB	2,X
	PULA
	PULB
	STD	0,X
	RTS

; PUTCH: PROCEDURE (C) EXTERNAL; DECLARE C BYTE;
; LF (10) is sent as CR (13), the MC-10's newline (CHROUT ignores LF), so
; programs written for the simulator print the same way.  CHROUT keeps
; A, B and X.
PUTCH	CMPB	#10
	BNE	PUTCH1
	LDAB	#13
PUTCH1	TBA
	LDX	ROM_CHROUT
	JMP	0,X

; GETCH: PROCEDURE BYTE EXTERNAL;   waits for a key (ENTER gives 13)
GETCH	LDX	ROM_POLCAT
	JSR	0,X
	BEQ	GETCH
	TAB
	CLRA
	RTS

; PUTDEC: PROCEDURE (N) EXTERNAL; DECLARE N ADDRESS;
; prints N in decimal followed by a newline (CR).  The digits come out
; least significant first, so they go on the stack above a 0 byte.
PUTDEC	PSHB
	PSHA
	PULX			; X = N
	CLRB
	PSHB			; the end of the digits
PUTDEC1	LDD	#10
	JSR	RT_DIV16	; D = quotient, X = remainder
	PSHB
	PSHA			; save the quotient
	PSHX
	PULA
	PULB			; B = the remainder, a digit
	ADDB	#'0
	PULX			; X = the quotient
	PSHB
	CPX	#0
	BNE	PUTDEC1
PUTDEC2	PULB
	TSTB
	BEQ	PUTDEC3
	BSR	PUTCH
	BRA	PUTDEC2
PUTDEC3	LDAB	#13
	BRA	PUTCH

; CLS: PROCEDURE EXTERNAL;   clear the screen (green), cursor home
CLS	LDAB	#$60
	JMP	ROM_CLS

; PLM_SETINT: install handler X for interrupt B; called at start-up for
; each INTERRUPT procedure.  INTERRUPT n is the 6801's vector at $FFF0 +
; 2n: 0 SCI, 1 timer overflow, 2 output compare, 3 input capture, 4 IRQ,
; 6 NMI (plmc01 allows no other number; 5, SWI, and anything above 6 do
; nothing here).  The ROM's vectors jump through RAM: vector n goes to
; $4200 + 3n, which the ROM fills with RTI.  A JMP to the handler is
; written there, and the old contents saved for PLM_EXIT.
PLM_SETINT	CMPB	#6
	BHI	PLM_SETINT9
	CMPB	#5
	BEQ	PLM_SETINT9
	STX	MC10_NEW	; the handler
	TPA
	PSHA			; CC, for its I bit
	SEI			; not while the vector is half written
	PSHB
	ASLB
	ASLB
	LDX	#MC10_SAVE
	ABX
	STX	MC10_DST	; this vector's save slot
	PULB
	LDAA	#3
	MUL
	ADDD	#MC10_VECS
	PSHB
	PSHA			; the vector, $4200 + 3n
	LDX	MC10_DST
	TST	3,X		; saved already?
	BNE	PLM_SETINT1
	INC	3,X
	TSX
	LDX	0,X
	LBSR	MOVE3		; save the old contents
PLM_SETINT1	PULX
	LDAA	#$7E		; JMP extended
	STAA	0,X
	LDD	MC10_NEW
	STD	1,X
	PULA
	TAP
PLM_SETINT9	RTS

	.DATA
MC10_SAVE	FCB	0,0,0,0,0,0,0,0,0,0,0,0,0,0	; per vector: old contents,
	FCB	0,0,0,0,0,0,0,0,0,0,0,0,0,0	; and a flag: saved
MC10_DST	FDB	0		; MOVE3's destination
MC10_NEW	FDB	0		; PLM_SETINT's handler
MC10_RC	FCB	0		; PLM_EXIT's exit status
