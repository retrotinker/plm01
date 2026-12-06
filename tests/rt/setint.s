; the sim hooks' PLM_SETINT: interrupt n (0 SCI, 1 timer overflow, 2 output
; compare, 3 input capture, 4 IRQ, 6 NMI) stores the handler in sim6801's
; RAM vector at $FFF0 + 2n, which the I/O block's interrupt lines then
; reach for IRQ and NMI; 5 (SWI) and 7 (reset) change nothing.
	.TEXT
	EXPORT	MAIN
	IMPORT	TBEGIN,TEND,CHKA,CHKD,DONE
	IMPORT	PLM_SETINT
IO_INTSET	EQU	$FF06		; assert lines: 1 IRQ, 4 NMI
IO_INTCLR	EQU	$FF07		; release lines

MAIN	LDX	#N_SET
	JSR	TBEGIN
	CLRB			; every number from 0 to 7, handler H0 + n
SETN	LDX	#H0
	ABX
	PSHB
	JSR	PLM_SETINT
	PULB
	INCB
	CMPB	#8
	BNE	SETN
	LDD	$FFF0		; SCI
	JSR	CHKD
	FDB	H0
	LDD	$FFF2		; timer overflow
	JSR	CHKD
	FDB	H0+1
	LDD	$FFF4		; output compare
	JSR	CHKD
	FDB	H0+2
	LDD	$FFF6		; input capture
	JSR	CHKD
	FDB	H0+3
	LDD	$FFF8		; IRQ: ON_IRQ
	JSR	CHKD
	FDB	H0+4
	LDD	$FFFA		; SWI: untouched
	JSR	CHKD
	FDB	0
	LDD	$FFFC		; NMI: ON_NMI
	JSR	CHKD
	FDB	H0+6
	LDD	$FFFE		; reset: untouched
	JSR	CHKD
	FDB	0
	CLR	HITS
	LDAA	#1
	STAA	IO_INTSET	; IRQ, masked until CLI
	NOP
	LDAA	HITS
	JSR	CHKA
	FCB	0
	CLI
	NOP			; taken before this
	SEI
	LDAA	HITS
	JSR	CHKA
	FCB	1
	LDAA	#4
	STAA	IO_INTSET	; NMI, even with I set
	NOP
	LDAA	HITS
	JSR	CHKA
	FCB	3
	JSR	TEND
	JMP	DONE

; handlers H0 + n: one byte each but the IRQ (4) and NMI (6) ones, which
; branch to theirs
H0	RTI			; 0
	RTI			; 1
	RTI			; 2
	RTI			; 3
	BRA	ON_IRQ		; 4 (and 5)
	BRA	ON_NMI		; 6 (and 7)

ON_IRQ	INC	HITS
	LDAA	#1
	STAA	IO_INTCLR	; acknowledge the "device"
	RTI
ON_NMI	INC	HITS
	INC	HITS
	RTI

N_SET	.ASCIZ	"PLM_SETINT"

	.DATA
HITS	FCB	0
