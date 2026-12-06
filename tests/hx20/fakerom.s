; Stand-in for the Epson HX-20's ROM, so that runtime/hx20's hooks can be
; tested in sim6801 (-c 6303 --io 0xFF00).  Only what the hooks use: the
; jump table's DSPSCR ($FF4F) and KEYIN ($FF9A), the interrupt vectors at
; $FFEE, which jump through the RAM vectors at $0106 + 3n, and a fake
; BASIC that calls the program as LOADM ,,R and EXEC do: it sets up RAM as
; the operating system leaves it (a JMP to an RTI in each RAM vector, a
; pattern over its system buffer $0380-$0477, which leaves 40 bytes for
; interrupts below S, and BASIC's work area $04B0-$0A3F), enables
; interrupts, has
; sim6801's timer raise IRQ1 every 541 instructions (the operating
; system's handler, which trashes the I/O routines' work area $50-$5F),
; calls the program at PROG (ld01 -A PROG=0x0C40) with S in the
; operating system's stack, below $04B0, and checks that it comes back
; with S intact (else exit status 99), interrupts enabled (97), the RAM
; vectors put back (98) and both areas untouched (96: the program must
; run on its own stack); else the hooks' B is the exit status.
; DSPSCR writes A to the output; KEYIN reads a key from the input (the
; byte 1 stands for PF1, which KEYIN gives as the 2-byte code $FE $31;
; the end of the input, where the real KEYIN would wait for ever, is exit
; status 91).  Both trash A, B (DSPSCR also X) and $50-$5F.  Linked by
; ld01 with fakerom.ld, which places each part and writes S-records;
; load them AFTER the program's, so that this entry point wins.
	.TEXT
	ENTRY	FBASIC
	IMPORT	PROG		; where the program is entered (ld01 -A)
SIM_IO	EQU	$FF00
OS_S	EQU	$04A0		; S before the call (the system stack is below $04B0)
VECS	EQU	$0106		; trap, SCI, TOF, OCF, ICF, IRQ1, SWI, NMI
IRQV	EQU	$0115		; IRQ1's
SYSBUF	EQU	$0380		; the system buffer, to $0477 (checked)
SYSEND	EQU	$0478
WORK	EQU	$04B0		; BASIC's work area, to $0A3F
WORKEND	EQU	$0A40

	LOC	1		; (fakerom.ld: at $FF4F) DSPSCR
	JMP	FDSPSCR
	LOC	2		; (at $FF9A) KEYIN
	JMP	FKEYIN

	.TEXT			; (at $E000)
FBASIC	LDS	#OS_S
	LDX	#VECS		; the RAM vectors: JMP FRTI, IRQ1's JMP FIRQ
FBASIC1	LDAA	#$7E
	STAA	0,X
	LDD	#FRTI
	CPX	#IRQV
	BNE	FBASIC2
	LDD	#FIRQ
FBASIC2	STD	1,X
	INX
	INX
	INX
	CPX	#VECS+24
	BNE	FBASIC1
	LDX	#SYSBUF		; the pattern over the system buffer
FBASIC3	STX	0,X
	INX
	INX
	CPX	#SYSEND
	BNE	FBASIC3
	LDX	#WORK		; and over BASIC's work area
FBASIC3A	STX	0,X
	INX
	INX
	CPX	#WORKEND
	BNE	FBASIC3A
	LDAA	#1
	STAA	SIM_IO+10	; the timer asserts IRQ
	LDAA	#2
	STAA	SIM_IO+8
	LDAA	#29		; every $21D = 541 instructions
	STAA	SIM_IO+9
	CLI			; the operating system runs with interrupts enabled
	JSR	PROG
	TPA
	SEI
	CLR	SIM_IO+10	; no more timer interrupts
	TSX			; X = S + 1
	CPX	#OS_S+1
	BEQ	FBASIC4
	LDAB	#99
	BRA	FEXIT
FBASIC4	BITA	#$10		; I
	BEQ	FBASIC5
	LDAB	#97
	BRA	FEXIT
FBASIC5	LDX	#VECS
FBASIC6	LDAA	0,X
	CMPA	#$7E
	BNE	FVEC
	PSHB
	LDD	1,X
	CPX	#IRQV
	BNE	FBASIC7
	SUBD	#FIRQ
	BRA	FBASIC8
FBASIC7	SUBD	#FRTI
FBASIC8	PULB
	BNE	FVEC
	INX
	INX
	INX
	CPX	#VECS+24
	BNE	FBASIC6
	LDX	#SYSBUF
	STX	FFROM
	LDX	#SYSEND
	STX	FTO
	BSR	FCHECK
	BNE	FWORK
	LDX	#WORK
	STX	FFROM
	LDX	#WORKEND
	STX	FTO
	BSR	FCHECK
	BNE	FWORK
	BRA	FEXIT
FWORK	LDAB	#96
	BRA	FEXIT
FVEC	LDAB	#98
	BRA	FEXIT
FEOF	LDAB	#91
FEXIT	STAB	SIM_IO+2
FEXIT1	BRA	FEXIT1

; is the pattern still from FFROM to FTO?  Z set if so; B kept
FCHECK	LDX	FFROM
FCHECK1	PSHB
	PSHX
	PULA
	PULB			; D = X
	SUBD	0,X
	PULB
	BNE	FCHECK2
	INX
	INX
	CPX	FTO
	BNE	FCHECK1
FCHECK2	RTS

FTRASH	LDX	#$50
FTRASH1	LDAA	#$E5
	STAA	0,X
	INX
	CPX	#$60
	BNE	FTRASH1
	RTS

; DSPSCR: A to the virtual screen
FDSPSCR	PSHA
	BSR	FTRASH
	PULA
	STAA	SIM_IO
	LDD	#$A55A		; A, B and X changed
	LDX	#$DEAD
	RTS

; KEYIN: A = a key, or $FE and B for a 2-byte code; X kept
FKEYIN	PSHX
	BSR	FTRASH
	PULX
	LDAA	SIM_IO+1
	BEQ	FEOF
	LDAB	#$C3
	CMPA	#1		; PF1
	BNE	FKEYIN1
	LDD	#$FE31
FKEYIN1	CLC
	RTS

; the operating system's IRQ1 handler: acknowledge the timer's interrupt
FIRQ	LDAA	#1
	STAA	SIM_IO+7	; release IRQ
	BSR	FTRASH
FRTI	RTI

FFROM	EQU	$0060		; FCHECK's range (page zero, past what FTRASH trashes)
FTO	EQU	$0062

	LOC	15		; (at $FFEE) the HD6301's vectors, into RAM
	FDB	VECS		; $FFEE trap
	FDB	VECS+3		; $FFF0 SCI
	FDB	VECS+6		; timer overflow
	FDB	VECS+9		; output compare
	FDB	VECS+12		; input capture
	FDB	VECS+15		; IRQ1
	FDB	VECS+18		; SWI
	FDB	VECS+21		; NMI
	FDB	FBASIC		; reset

	END
