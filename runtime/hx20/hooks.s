; plm01 hooks for the Epson HX-20 (its main HD6301 CPU, with the ROM's
; operating system and BASIC), for ld01: libhooks.a, linked with
; -Lruntime/hx20 -lhooks and the script runtime/hx20/hx20.ld.  Compile
; with plmc01 --cpu 6303 (the HX-20's CPUs are HD6301s).
;
; Build (see the manual, "Running on an Epson HX-20"):
;     plmc01 --cpu 6303 -o prog.s prog.plm
;     as01 -o prog.o prog.s
;     ld01 -T0x0C40 -Sruntime/hx20/hx20.ld -Lruntime -Lruntime/hx20 -o prog.s19 -Cplm prog.o -lhooks -lplm
;     plmhx20 -o prog.wav prog.s19
; and on the HX-20, in BASIC, with the cassette recorder playing prog.wav:
;     MEMSET &Hxxxx                  (the address plmhx20 prints)
;     LOADM "CAS1:PROG.BIN",,R
;
; The program lives in the machine-language area BASIC keeps below its
; MEMSET address, which starts at $0A40 (Software Reference Manual 14.1;
; BASIC's LOADM loads from $0A40 to MEMSET - 1).  The operating system's
; own stack is the 51 bytes below $04B0 (its I/O routines use $0100-$047C),
; too few for a PL/M program, so the program has a stack of its own:
; RT_STACKTOP = $0C40, the 512 bytes $0A40-$0C3F; link the program at
; $0C40 or above.  It runs with interrupts enabled, as BASIC runs, and
; returns to whatever called it (BASIC's LOADM ,,R or EXEC, or the
; monitor's G) when it ends, on HALT, or on EXIT (B = the exit status,
; which the monitor shows after G).
;
; The operating system's routines are called through its documented jump
; table at $FED1-$FFCF (Software Reference Manual 14.2): output goes to
; the virtual screen (the LCD's 20 x 4 window) through DSPSCR ($FF4F),
; input comes from the keyboard through KEYIN ($FF9A).  They may change
; A, B, X and the I/O routines' work area ($4E-$7F), which the program
; doesn't use.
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

RT_STACKTOP	EQU	$0C40		; the stack: $0A40-$0C3F
RT_CYCLES100	EQU	61		; TIME: E = 2.4576 MHz / 4 = 0.6144 MHz
RT_TIMEK	FCB	(RT_CYCLES100-13)/5	; for RT_TIME: 9, a unit of 60 cycles

DSPSCR	EQU	$FF4F		; jump table: A to the virtual screen
KEYIN	EQU	$FF9A		; jump table: a key from the key buffer into A
				; (A = $FE: a 2-byte code, the second in B),
				; sleeping until there is one
VECS	EQU	$0109		; the RAM vectors the ROM's vectors jump
				; through: a JMP for SCI, TOF, OCF, ICF,
				; IRQ1, SWI, NMI (Software Reference Manual
				; 14.3, 14.5)

; end of program; back to the caller with the exit status in B.  Puts
; back the RAM vectors PLM_SETINT changed (with interrupts masked
; meanwhile) and the caller's stack, and returns with interrupts
; enabled, as the operating system runs, even if the program had
; disabled them or ends in an interrupt procedure.
PLM_EXIT	SEI
	STAB	HX_RC
	LDX	#VECS
	STX	HX_DST
	LDX	#HX_SAVE
PLM_EXIT1	TST	3,X		; changed?
	BEQ	PLM_EXIT2
	CLR	3,X
	PSHX
	BSR	MOVE3		; the old contents back into the vector
	PULX
PLM_EXIT2	LDD	HX_DST
	ADDD	#3
	STD	HX_DST
	INX
	INX
	INX
	INX
	CPX	#HX_SAVE+28
	BNE	PLM_EXIT1
	LDAB	HX_RC
	LDS	RT_ENTRYS
	CLI
	RTS

; HALT statement: also back to the caller
PLM_HALT	CLRB
	BRA	PLM_EXIT

; EXIT: PROCEDURE (CODE) EXTERNAL; DECLARE CODE BYTE;
EXIT	BRA	PLM_EXIT

; copy 3 bytes from X to the address in HX_DST; changes A, B, X
MOVE3	LDAA	0,X
	LDAB	1,X
	PSHB
	PSHA
	LDAB	2,X
	LDX	HX_DST
	STAB	2,X
	PULA
	PULB
	STD	0,X
	RTS

; PUTCH: PROCEDURE (C) EXTERNAL; DECLARE C BYTE;
; LF (10) is sent as CR and LF (the virtual screen's LF only moves the
; cursor down), so that the next line starts at its beginning, as on the
; simulator.
PUTCH	CMPB	#10
	BNE	PUTCH1
	LDAA	#13
	JSR	DSPSCR
	LDAB	#10
PUTCH1	TBA
	JMP	DSPSCR

; GETCH: PROCEDURE BYTE EXTERNAL;   waits for a key (RETURN gives 13).
; The 2-byte codes of the PF keys and the like (A = $FE) are skipped.
GETCH	JSR	KEYIN
	CMPA	#$FE
	BEQ	GETCH
	TAB
	CLRA
	RTS

; PUTDEC: PROCEDURE (N) EXTERNAL; DECLARE N ADDRESS;
; prints N in decimal followed by a newline.  The digits come out least
; significant first, so they go on the stack above a 0 byte.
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
PUTDEC3	LDAB	#10
	BRA	PUTCH

; CLS: PROCEDURE EXTERNAL;   clear the virtual screen, cursor home
CLS	LDAA	#12		; the virtual screen's "clear"
	JMP	DSPSCR

; PLM_SETINT: install handler X for interrupt B; called at start-up for
; each INTERRUPT procedure.  INTERRUPT n is the HD6301's vector at $FFF0
; + 2n, which the ROM sends through the RAM vector at $0109 + 3n (a JMP):
; 0 SCI (the serial link to the slave CPU), 1 TOF (timer overflow),
; 3 ICF (input capture), 6 NMI.  A JMP to the handler is written there,
; and the old contents saved for PLM_EXIT.  2 (OCF) and 4 (IRQ1) are the
; operating system's keyboard and clock interrupts, which the program
; must leave alone, so they do nothing here, as 5 (SWI) and anything
; above 6 do.
PLM_SETINT	CMPB	#6
	BHI	PLM_SETINT9
	CMPB	#5
	BEQ	PLM_SETINT9
	CMPB	#4
	BEQ	PLM_SETINT9
	CMPB	#2
	BEQ	PLM_SETINT9
	STX	HX_NEW		; the handler
	TPA
	PSHA			; CC, for its I bit
	SEI			; not while the vector is half written
	PSHB
	ASLB
	ASLB
	LDX	#HX_SAVE
	ABX
	STX	HX_DST		; this vector's save slot
	PULB
	LDAA	#3
	MUL
	ADDD	#VECS
	PSHB
	PSHA			; the vector, $0109 + 3n
	LDX	HX_DST
	TST	3,X		; saved already?
	BNE	PLM_SETINT1
	INC	3,X
	TSX
	LDX	0,X
	LBSR	MOVE3		; save the old contents
PLM_SETINT1	PULX
	LDAA	#$7E		; JMP extended
	STAA	0,X
	LDD	HX_NEW
	STD	1,X
	PULA
	TAP
PLM_SETINT9	RTS

	.DATA
HX_SAVE	FCB	0,0,0,0,0,0,0,0,0,0,0,0,0,0	; per vector: old contents,
	FCB	0,0,0,0,0,0,0,0,0,0,0,0,0,0	; and a flag: saved
HX_DST	FDB	0		; MOVE3's destination
HX_NEW	FDB	0		; PLM_SETINT's handler
HX_RC	FCB	0		; PLM_EXIT's exit status
