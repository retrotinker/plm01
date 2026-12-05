; RT_MUL16: D = low 16 bits of X * D (unsigned).
;   Lh:Ll * Rh:Rl = Ll*Rl + ((Ll*Rh + Lh*Rl) << 8)  (mod 2^16)
; In: X = left operand, D = right operand.  Out: D = the product.
; Preserves X (it comes back off the stack); changes A, B and CC.
; Like every runtime routine it keeps its work on the stack (reached
; through TSX: the 6801 has no n,S addressing), so an interrupt may
; use it too.
	.TEXT
	EXPORT	RT_MUL16
RT_MUL16	PSHX
	PSHB
	PSHA
	TSX			; 0,X=Rh 1,X=Rl 2,X=Lh 3,X=Ll
	LDAA	3,X
	LDAB	1,X
	MUL			; D = Ll*Rl
	PSHB
	PSHA
	TSX			; 0,X=Ph 1,X=Pl 2,X=Rh 3,X=Rl 4,X=Lh 5,X=Ll
	LDAA	5,X
	LDAB	2,X
	MUL			; low byte of Ll*Rh goes into the high byte
	ADDB	0,X
	STAB	0,X
	LDAA	4,X
	LDAB	3,X
	MUL			; low byte of Lh*Rl goes into the high byte
	ADDB	0,X
	TBA
	LDAB	1,X		; D = the product
	PULX			; drop Ph:Pl
	PULX			; and Rh:Rl
	PULX			; X = Lh:Ll, the left operand again
	RTS
