; the sim hooks' PLM_SETINT: interrupt 0 (IRQ) and 2 (NMI) store the
; handler in sim6801's RAM vectors ($FFF8, $FFFC), which the I/O block's
; interrupt lines then reach; 1 (plm09's FIRQ, which the 6801 lacks)
; changes nothing.
	.TEXT
	EXPORT	MAIN
	IMPORT	TBEGIN,TEND,CHKA,CHKD,DONE
	IMPORT	PLM_SETINT
IO_INTSET	EQU	$FF06		; assert lines: 1 IRQ, 4 NMI
IO_INTCLR	EQU	$FF07		; release lines

MAIN	LDX	#N_SET
	JSR	TBEGIN
	LDX	#ON_IRQ
	CLRB
	JSR	PLM_SETINT
	LDX	#ON_NMI
	LDAB	#2
	JSR	PLM_SETINT
	LDX	#ON_FIRQ
	LDAB	#1
	JSR	PLM_SETINT
	LDD	$FFF8
	JSR	CHKD
	FDB	ON_IRQ
	LDD	$FFFC
	JSR	CHKD
	FDB	ON_NMI
	LDD	$FFF6		; the 6801's timer overflow vector, where
	JSR	CHKD		; the 6809 has FIRQ: untouched
	FDB	0
	LDD	$FFFA		; SWI: untouched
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

ON_IRQ	INC	HITS
	LDAA	#1
	STAA	IO_INTCLR	; acknowledge the "device"
	RTI
ON_NMI	INC	HITS
	INC	HITS
	RTI
ON_FIRQ	RTI

N_SET	.ASCIZ	"PLM_SETINT"

	.DATA
HITS	FCB	0
