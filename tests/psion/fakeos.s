; Stand-in for the Psion Organiser II XP's operating system, so that
; runtime/psion's hooks and plmob3's procedures can be tested in sim6801
; (-c 6303 --io 0xFF00 --rom 0x8000).  Only what the procedure and the
; hooks use, as the Technical Reference Manual describes it
; (https://www.jaapsch.net/psion/tech05.htm, tech06.htm, tech17.htm):
; - OPL running the procedure: its Q code is in RAM at PROC (ld01
;   -A PROC=0x...; tests/psion/ob3tool.py srec puts it there, with its
;   variable space zeroed after it), RTA_PC ($A9) points at the
;   QCO_RUN_ASSEM, and the code after it is called with JSR, as the XP's
;   ROM does; then OPL steps RTA_PC by one (the ROM ignores B) and runs
;   the rest: GET ($91, a key from the input), DROP_WORD ($83),
;   QI_INT_CON ($22), INT_TO_NUM ($86) and RETURN ($79), which ends the
;   run with the integer as the exit status;
; - the system services the hooks call, through SWI and the next byte:
;   DP$EMIT (16) writes A to the output, KB$GETK (72) reads B from the
;   input (the end of the input ends the run: status 91, a program
;   waiting for a key forever); every service changes the scratch words
;   $41-$4C, and DP$EMIT A, B and X, as the real ones may;
; - interrupts through the RAM vectors at $2042-$2055 (the ROM's vectors
;   jump through them), with RTI in each but NMI's, and NMI, the clock,
;   every 741 instructions (sim6801's timer), which also changes $41-$4C.
; It checks that the program comes back with the stack pointer as it
; was (else status 99), the RAM vectors as they were (98), interrupts
; enabled (97), and carry clear and B = 1 from the machine code (94).
; Linked by ld01 with fakeos.ld; load it after the procedure, so that
; its entry point wins.
	.TEXT
	ENTRY	FOS
	IMPORT	PROC		; the procedure's Q code (ld01 -A)
SIM_IO	EQU	$FF00
RTA_PC	EQU	$A9		; OPL's program counter
VECS	EQU	$2042		; BTA_2IQ, CMI, TRP, SIO, TOI, OCI, ICI, 1IQ, SWI, NMI
BTA_NMI	EQU	$2054
FVALUE	EQU	$E0		; QI_INT_CON's integer (in RAM)
OS_S	EQU	$5FE8		; S before OPL calls the code (about as on the XP)

; OPL's top loop, for one procedure
FOS	LDS	#OS_S
	LDX	#VECS		; the RAM vectors: RTI
FOS1	LDD	#FRTI
	STD	0,X
	INX
	INX
	CPX	#VECS+20
	BNE	FOS1
	LDD	#FNMI
	STD	BTA_NMI
	LDAA	#4
	STAA	SIM_IO+10	; the timer asserts NMI
	LDAA	#2
	STAA	SIM_IO+8
	LDAA	#229		; every $2E5 = 741 instructions
	STAA	SIM_IO+9
	LDX	#PROC
	STX	RTA_PC
	LDAA	0,X
	CMPA	#$89		; QCO_RUN_ASSEM
	BNE	FBAD
	CLI			; OPL runs with interrupts enabled
	JSR	1,X
	TPA
	BCS	FCALL
	CMPB	#1
	BNE	FCALL
	TSX			; X = S + 1
	CPX	#OS_S+1
	BEQ	FOS2
	LDAB	#99
	BRA	FEXIT
FOS2	BITA	#$10		; I
	BEQ	FOS3
	LDAB	#97
	BRA	FEXIT
FOS3	LDX	#VECS
FOS4	LDD	0,X
	CPX	#BTA_NMI
	BNE	FOS5
	SUBD	#FNMI
	BRA	FOS6
FOS5	SUBD	#FRTI
FOS6	BNE	FVEC
	INX
	INX
	CPX	#VECS+20
	BNE	FOS4
	LDX	RTA_PC		; OPL steps over the operator
	INX
; the rest of the Q code
FQ	LDAA	0,X
	INX
	CMPA	#$91		; GET
	BNE	FQ1
	LDAB	SIM_IO+1
	BEQ	FEOF
	BRA	FQ
FQ1	CMPA	#$83		; DROP_WORD
	BEQ	FQ
	CMPA	#$86		; INT_TO_NUM
	BEQ	FQ
	CMPA	#$22		; QI_INT_CON
	BNE	FQ2
	LDD	0,X
	STD	FVALUE
	INX
	INX
	BRA	FQ
FQ2	CMPA	#$79		; RETURN
	BNE	FBAD
	LDD	FVALUE
	TSTA
	BNE	FBAD
	BRA	FEXIT
FBAD	LDAB	#92		; a Q code this doesn't know
	BRA	FEXIT
FCALL	LDAB	#94		; carry set, or B isn't 1
	BRA	FEXIT
FVEC	LDAB	#98
	BRA	FEXIT
FEOF	LDAB	#91
FEXIT	STAB	SIM_IO+2
FEXIT1	BRA	FEXIT1

; change the scratch words $41-$4C
FTRASH	LDX	#$41
FTRASH1	LDAA	#$E5
	STAA	0,X
	INX
	CPX	#$4D
	BNE	FTRASH1
	RTS

; SWI: the service whose number follows the SWI.  Frame (TSX): 0 CC,
; 1 B, 2 A, 3-4 X, 5-6 the return address
FSWI	TSX
	LDD	5,X
	ADDD	#1		; return after the service's number
	STD	5,X
	SUBD	#1
	PSHB
	PSHA
	PULX
	LDAB	0,X
	PSHB
	BSR	FTRASH
	PULB
	TSX
	CMPB	#16		; DP$EMIT
	BEQ	FEMIT
	CMPB	#72		; KB$GETK
	BEQ	FGETK
	LDAB	#96		; a service this doesn't know
	BRA	FEXIT
FEMIT	LDAA	2,X
	STAA	SIM_IO
	LDD	#$A55A		; A, B and X changed
	STD	1,X
	LDD	#$DEAD
	STD	3,X
	RTI
FGETK	LDAB	SIM_IO+1	; A and X kept
	BEQ	FEOF
	STAB	1,X
	RTI

; NMI (the clock, here the timer): changes the scratch words
FNMI	BSR	FTRASH
FRTI	RTI

; the ROM's interrupt code: through the RAM vectors
FIRQ2	LDX	VECS		; IRQ2
	JMP	0,X
FCMI	LDX	VECS+2		; CMI
	JMP	0,X
FTRAP	LDX	VECS+4		; TRAP
	JMP	0,X
FSIO	LDX	VECS+6		; SIO
	JMP	0,X
FTOI	LDX	VECS+8		; TOI
	JMP	0,X
FOCI	LDX	VECS+10		; OCI
	JMP	0,X
FICI	LDX	VECS+12		; ICI
	JMP	0,X
FIRQ1	LDX	VECS+14		; IRQ1
	JMP	0,X
FNMIV	LDX	BTA_NMI		; NMI
	JMP	0,X

	LOC	15		; (at $FFEA) the HD6303X's vectors
	FDB	FIRQ2,FCMI,FTRAP,FSIO,FTOI,FOCI,FICI,FIRQ1
	FDB	FSWI		; (the real SWI goes through BTA_SWI too)
	FDB	FNMIV,FOS

	END
