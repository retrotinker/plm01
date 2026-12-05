; crtplm.o + the sim hooks (libhooks.a) used the way compiled code uses
; them (the EXTERNAL ABI: arguments pushed as words, low byte first, the
; last one also in D; the caller pops them).
	.TEXT
	EXPORT	PLM_MAIN
	IMPORT	PUTCH,PUTDEC,GETCH,EXIT
PLM_MAIN	LDD	#'H
	PSHB
	PSHA
	JSR	PUTCH
	INS
	INS
	LDD	#'I
	PSHB
	PSHA
	JSR	PUTCH
	INS
	INS
	LDD	#1234
	PSHB
	PSHA
	JSR	PUTDEC
	INS
	INS
	JSR	GETCH		; stdin is empty: 0
	PSHB
	PSHA
	JSR	PUTDEC
	INS
	INS
	TSX			; the stack is balanced at the top:
	PSHX			; S+1 = $FEFE, as STACKPTR on the 6809
	PULA
	PULB			; D = X
	PSHB
	PSHA
	JSR	PUTDEC
	INS
	INS
	LDD	#7
	PSHB
	PSHA
	JSR	EXIT
	INS
	INS
	RTS
