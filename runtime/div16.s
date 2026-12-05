; RT_DIV16: unsigned X / D.  Returns the quotient in D and the remainder
; in X.  Division by zero gives quotient $FFFF and remainder = dividend.
; In: X = dividend, D = divisor.  Changes A, B, X and CC; the work is
; on the stack (16 shift-and-subtract steps).
	.TEXT
	EXPORT	RT_DIV16
RT_DIV16	PSHX			; dividend, shifted into the quotient
	PSHB
	PSHA			; divisor
	LDAB	#16
	PSHB
	TSX			; 0,X=count 1,X=divisor 3,X=dividend/quotient
	CLRA
	CLRB			; D = partial remainder
RT_DIV1	ASL	4,X		; next dividend bit into C, 0 into quotient bit
	ROL	3,X
	ROLB
	ROLA			; no carry out: remainder <= dividend prefix
	SUBD	1,X		; (the 6801 has no CMPD: subtract, and add back)
	BHS	RT_DIV2
	ADDD	1,X
	BRA	RT_DIV3
RT_DIV2	INC	4,X		; quotient bit = 1
RT_DIV3	DEC	0,X
	BNE	RT_DIV1
	STD	1,X		; the remainder, over the divisor
	INS			; drop the count
	PULX			; X = remainder
	PULA
	PULB			; D = quotient
	RTS
