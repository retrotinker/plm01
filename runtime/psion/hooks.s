; plm01 hooks for the Psion Organiser II XP, for ld01: libhooks.a, linked
; with -Lruntime/psion -lhooks and the script runtime/psion/psion.ld.
; The program runs from an OPL procedure that plmob3 makes of it (an OB3
; file, loaded with the Comms Link): the procedure's machine code stub
; relocates the program wherever OPL loaded the procedure, calls it, and
; the procedure returns the exit status.  Compile with plmc01 --cpu 6303.
;
; Build (see the manual, "Running on a Psion Organiser II XP"):
;     plmc01 --cpu 6303 -o prog.s prog.plm
;     as01 -o prog.o prog.s
;     ld01 -T0 -Sruntime/psion/psion.ld -Lruntime -Lruntime/psion -o prog.lo -Cplm prog.o -lhooks -lplm
;     ld01 -T0x0101 -Sruntime/psion/psion.ld -Lruntime -Lruntime/psion -o prog.hi -Cplm prog.o -lhooks -lplm
;     plmob3 -o PROG.OB3 prog.lo prog.hi
;
; The program runs on the stack plmob3 gives it (RT_STACKTOP = 0: 256
; bytes of its own by default, or the operating system's with -s 0) with
; interrupts enabled, as OPL
; runs, and returns to the procedure when it ends, on HALT, or on EXIT
; with the exit status.  The operating system's services are called with
; SWI and the service's number in the next byte (Technical Reference
; Manual 5.1.1, https://www.jaapsch.net/psion/tech05.htm); they may
; change A, B, X and the scratch words $41-$4C, which the program
; doesn't use.  Output goes to the display (16 characters by 2 lines)
; through DP$EMIT, input comes from the keyboard through KB$GETK.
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

RT_STACKTOP	EQU	0		; keep the operating system's stack
RT_CYCLES100	EQU	92		; TIME: E = 3.6864 MHz / 4 = 0.9216 MHz
RT_TIMEK	FCB	(RT_CYCLES100-13)/5	; for RT_TIME: 15, a unit of 90 cycles

DP_EMIT	EQU	16		; system services (Technical Reference Manual
KB_GETK	EQU	72		; 5.1.8): A to the display; B = a key
VECTORS	EQU	$2048		; BTA_SIO, BTA_TOI, BTA_OCI, BTA_ICI, BTA_1IQ:
				; the RAM vectors the ROM's vectors jump
				; through (Technical Reference Manual 6.5.1.3)

; end of program; back to the OPL procedure with the exit status in B.
; Puts back the RAM vectors PLM_SETINT changed (with interrupts masked
; meanwhile), and returns with interrupts enabled, as OPL runs, even if
; the program had disabled them or ends in an interrupt procedure.
PLM_EXIT	STAB	PS_RC
	SEI
	LDX	#VECTORS
	STX	PS_NEW		; the RAM vector
	LDX	#PS_SAVE	; its save slot
PLM_EXIT1	TST	0,X		; changed?
	BEQ	PLM_EXIT2
	CLR	0,X
	LDD	1,X		; the old vector
	PSHX
	LDX	PS_NEW
	STD	0,X
	PULX
PLM_EXIT2	PSHX
	LDX	PS_NEW
	INX
	INX
	STX	PS_NEW
	PULX
	INX
	INX
	INX
	CPX	#PS_SAVE+15
	BNE	PLM_EXIT1
	LDAB	PS_RC
	LDS	RT_ENTRYS
	CLI
	RTS

; HALT statement: also back to the procedure
PLM_HALT	CLRB
	BRA	PLM_EXIT

; EXIT: PROCEDURE (CODE) EXTERNAL; DECLARE CODE BYTE;
EXIT	BRA	PLM_EXIT

; PUTCH: PROCEDURE (C) EXTERNAL; DECLARE C BYTE;
; LF (10) is sent as CR and LF, so that the next line starts at its
; beginning, as on the simulator.
PUTCH	CMPB	#10
	BNE	PUTCH1
	LDAA	#13
	SWI
	FCB	DP_EMIT
	LDAB	#10
PUTCH1	TBA
	SWI
	FCB	DP_EMIT
	RTS

; GETCH: PROCEDURE BYTE EXTERNAL;   waits for a key (EXE gives 13)
GETCH	SWI
	FCB	KB_GETK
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

; CLS: PROCEDURE EXTERNAL;   clear the display, cursor top left
CLS	LDAA	#12		; FF: clear both lines
	SWI
	FCB	DP_EMIT
	RTS

; PLM_SETINT: install handler X for interrupt B; called at start-up for
; each INTERRUPT procedure.  INTERRUPT n is the HD6303X's vector at
; $FFF0 + 2n, which the ROM sends through a RAM vector: 0 SIO (the
; serial port), 1 TOI (timer 1 overflow), 3 ICI (input capture), 4 IRQ1.
; The handler's address goes into the RAM vector, and the old one is
; saved for PLM_EXIT.  2 (OCI) and 6 (NMI) are the operating system's
; keyboard and clock interrupts, which the program must leave alone, so
; they do nothing here, as 5 (SWI) and anything above 6 do.
PLM_SETINT	CMPB	#4
	BHI	PLM_SETINT9
	CMPB	#2
	BEQ	PLM_SETINT9
	STX	PS_NEW		; the handler
	TPA
	PSHA			; CC, for its I bit
	SEI			; not while the vector is half written
	PSHB
	LDAA	#3
	MUL
	ADDD	#PS_SAVE
	PSHB
	PSHA
	PULX			; X = this vector's save slot
	PULB
	ASLB			; the vector's offset from VECTORS
	PSHB
	TST	0,X		; saved already?
	BNE	PLM_SETINT1
	INC	0,X
	PSHX
	LDX	#VECTORS
	ABX
	LDD	0,X		; the old vector
	PULX
	STD	1,X
PLM_SETINT1	PULB
	LDX	#VECTORS
	ABX
	LDD	PS_NEW
	STD	0,X
	PULA
	TAP
PLM_SETINT9	RTS

	.DATA
PS_SAVE	FCB	0,0,0,0,0,0,0,0,0,0,0,0,0,0,0	; per vector: a flag (saved)
				; and the old vector
PS_NEW	FDB	0		; PLM_SETINT's handler; PLM_EXIT's vector
PS_RC	FCB	0		; PLM_EXIT's exit status
