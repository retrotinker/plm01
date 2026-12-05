; Check harness for the runtime tests (as01), linked with each test that
; doesn't use the start-up code.  Adapted from sim6801's harness.inc (and
; plm09's sim6809 harness), as a module for ld01.
;
; A test module exports MAIN, which runs with S=$7FFF and finishes with
; JMP DONE: that exits with status = total number of failed checks.
;
; Check groups:  LDX #name / JSR TBEGIN ... checks ... JSR TEND
;   prints "OK name" if every check in the group passed, otherwise one
;   "FAIL name #nn ..." line per failed check (nn = check number, hex,
;   counting from 00 within the group).
; Checks:  JSR CHKA / FCB expected, and JSR CHKD / FDB expected; both
;   preserve every register but CC.  REPORT counts a failure of check
;   T_NUM (in .DATA) and prints "FAIL name #nn" without a newline.
	.TEXT
	ENTRY	H_START
	EXPORT	PUTS,PUTNL,PUTSP,PUTHEX,PUTHEX16
	EXPORT	TBEGIN,TEND,REPORT,CHKA,CHKD,DONE,T_NUM
	IMPORT	MAIN
IO_PUTCH	EQU	$FF00
IO_EXIT	EQU	$FF02

H_START	LDS	#$7FFF
	CLR	H_FAILS
	JMP	MAIN

; ---------------------------------------------------------------- output
; All output routines preserve every register except CC.

; print zero-terminated string at X
PUTS	PSHX
	PSHA
PUTS1	LDAA	0,X
	BEQ	PUTS2
	STAA	IO_PUTCH
	INX
	BRA	PUTS1
PUTS2	PULA
	PULX
	RTS

PUTNL	PSHA
	LDAA	#10
	STAA	IO_PUTCH
	PULA
	RTS

PUTSP	PSHA
	LDAA	#32
	STAA	IO_PUTCH
	PULA
	RTS

; print A as two hex digits
PUTHEX	PSHA
	LSRA
	LSRA
	LSRA
	LSRA
	BSR	PUTNIB
	PULA
	PSHA
	BSR	PUTNIB
	PULA
	RTS
PUTNIB	ANDA	#$0F
	ADDA	#'0
	CMPA	#'9
	BLS	PUTNIB1
	ADDA	#7
PUTNIB1	STAA	IO_PUTCH
	RTS

; print D as four hex digits
PUTHEX16	PSHA
	PSHB
	LBSR	PUTHEX
	TBA
	LBSR	PUTHEX
	PULB
	PULA
	RTS

; ---------------------------------------------------------------- groups

; begin a check group named by the string at X
TBEGIN	STX	T_NAME
	CLR	T_NUM
	CLR	T_BAD
	RTS

; end a check group: print OK if nothing failed
TEND	PSHX
	TST	T_BAD
	BNE	TEND1
	LDX	#S_OK
	LBSR	PUTS
	LDX	T_NAME
	LBSR	PUTS
	LBSR	PUTNL
TEND1	PULX
	RTS

; count a failure of check T_NUM and print "FAIL name #nn" (no newline)
REPORT	PSHX
	PSHA
	INC	T_BAD
	INC	H_FAILS
	LDX	#S_FAIL
	LBSR	PUTS
	LDX	T_NAME
	LBSR	PUTS
	LDX	#S_NUM
	LBSR	PUTS
	LDAA	T_NUM
	LBSR	PUTHEX
	PULA
	PULX
	RTS

; CHKA, CHKD: the expected value follows the JSR; step the return
; address over it and compare (H_EXP holds the expected value, H_RET
; the new return address).

; compare A with the inline byte after the JSR
CHKA	PSHB
	PSHX
	TSX			; 0..1 X, 2 B, 3..4 the return address
	LDX	3,X		; the expected byte
	LDAB	0,X
	STAB	H_EXP
	INX
	STX	H_RET
	TSX
	LDAB	H_RET		; return past it
	STAB	3,X
	LDAB	H_RET+1
	STAB	4,X
	CMPA	H_EXP
	BEQ	CHKA1
	LBSR	REPORT
	LDX	#S_GOT
	LBSR	PUTS
	LBSR	PUTHEX
	LBSR	PUTNL
CHKA1	INC	T_NUM
	PULX
	PULB
	RTS

; compare D with the inline word after the JSR
CHKD	PSHX
	PSHB
	PSHA
	TSX			; 0 A, 1 B, 2..3 X, 4..5 the return address
	LDX	4,X		; the expected word
	LDD	0,X
	STD	H_EXP
	INX
	INX
	STX	H_RET
	TSX
	LDD	H_RET		; return past it
	STD	4,X
	PULA
	PULB
	STD	H_GOT
	LDX	H_GOT
	CPX	H_EXP
	BEQ	CHKD1
	LBSR	REPORT
	LDX	#S_GOT
	LBSR	PUTS
	LBSR	PUTHEX16
	LBSR	PUTNL
CHKD1	INC	T_NUM
	PULX
	RTS

DONE	LDAA	H_FAILS
	STAA	IO_EXIT
	BRA	*

S_OK	FCC	"OK "
	FCB	0
S_FAIL	FCC	"FAIL "
	FCB	0
S_NUM	FCC	" #"
	FCB	0
S_GOT	FCC	" got "
	FCB	0

	.DATA
H_FAILS	FCB	0		; failures in whole file
T_NAME	FDB	0		; current group name
T_NUM	FCB	0		; check number within group
T_BAD	FCB	0		; failures within group
H_RET	FDB	0		; CHKA/CHKD: the return address past the value
H_EXP	FDB	0		; the expected value
H_GOT	FDB	0		; CHKD: D
