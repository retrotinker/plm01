; Stand-in for the MC-10's (and the Alice's) Micro Color BASIC ROM, so
; that runtime/mc10's hooks can be tested in sim6801 (--io 0xFF00).  Only
; what the hooks use: the POLCAT and CHROUT vectors at $FFDC/$FFDE, the
; screen clear at $FBD4, the interrupt vectors at $FFF0, which jump
; through RAM at $4200 + 3n, and a fake EXEC: it sets up RAM as BASIC
; leaves it (an RTI in each RAM vector, interrupts masked), calls the
; program at PROG (ld01 -A PROG=0x5000) on a BASIC-like stack, and checks
; that it comes back with S intact, the RAM vectors put back and
; interrupts masked.  Linked by ld01 with fakerom.ld, which places each
; part and writes S-records; load them AFTER the program, so that this
; entry point wins.
	.TEXT
	ENTRY	FBASIC
	IMPORT	PROG		; where EXEC enters the program (ld01 -A)
SIM_IO	EQU	$FF00
BASIC_S	EQU	$4F9A		; JSR PROG enters with S = $4F98, as EXEC after CLEAR 100,20480
VECS	EQU	$4200		; BASIC's RAM vectors: SCI, TOF, OCF, ICF, IRQ, SWI, NMI

	LOC	1		; (fakerom.ld: at $FFDC)
	FDB	FPOLCAT		; [$FFDC] POLCAT
	FDB	FCHROUT		; [$FFDE] CHROUT

	.TEXT			; (at $E000)
; POLCAT: A = key, or 0 with Z set; B and X kept.  The end of input looks
; like "no key".
FPOLCAT	LDAA	SIM_IO+1
	RTS
; CHROUT: print A unchanged (so CR stays CR, and LF, which the real
; CHROUT ignores, shows up in the output); A, B and X kept.
FCHROUT	STAA	SIM_IO
	RTS

; EXEC.  B (the hooks' exit status) becomes the simulator's exit status;
; 99 means the program came back with the wrong stack pointer, 98 that a
; RAM vector wasn't put back, 97 that interrupts weren't masked.
FBASIC	LDS	#BASIC_S
	LDX	#VECS
FBASIC1	LDAA	#$3B		; RTI
	STAA	0,X
	CLR	1,X
	CLR	2,X
	INX
	INX
	INX
	CPX	#VECS+21
	BNE	FBASIC1
	SEI			; BASIC runs with interrupts masked
	JSR	PROG
	TPA
	TSX			; X = S + 1
	PSHB			; the exit status
	CPX	#BASIC_S+1
	BEQ	FBASIC2
	LDAB	#99
	BRA	FBASIC9
FBASIC2	BITA	#$10		; I
	BNE	FBASIC3
	LDAB	#97
	BRA	FBASIC9
FBASIC3	LDX	#VECS
FBASIC4	LDAA	0,X
	CMPA	#$3B
	BNE	FBASIC5
	LDD	1,X
	BNE	FBASIC5
	INX
	INX
	INX
	CPX	#VECS+21
	BNE	FBASIC4
	PULB
	BRA	FBASIC9
FBASIC5	LDAB	#98
FBASIC9	STAB	SIM_IO+2
FBASIC10	BRA	FBASIC10

	LOC	2		; (at $FBD4) clear the screen with B
FCLS	LDAA	#'[
	STAA	SIM_IO
	LDAA	#'C
	CMPB	#$60		; green, as BASIC's CLS
	BEQ	FCLS1
	LDAA	#'?
FCLS1	STAA	SIM_IO
	LDAA	#']
	STAA	SIM_IO
	RTS

	LOC	15		; (at $FFF0) the ROM's vectors: through RAM
	FDB	VECS		; SCI
	FDB	VECS+3		; timer overflow
	FDB	VECS+6		; output compare
	FDB	VECS+9		; input capture
	FDB	VECS+12		; IRQ
	FDB	VECS+15		; SWI
	FDB	VECS+18		; NMI
	FDB	FBASIC		; reset

	END
