; plm01 hooks template for real 6801 hardware.
;
; Copy this file, adjust the EQUs and routines for your board, assemble it
; (as01 -o hooks.o hooks.s) and link it in place of -lhooks:
;     ld01 -T0x4000 -Lruntime -o prog.aout -Cplm prog.o hooks.o -lplm
; This example drives the 6801's own serial communications interface
; (SCI), which every MC6801/6803 and HD6301/6303 has, so it needs no
; device beyond the processor: transmit on port 2 bit 4, receive on bit
; 3.  It is checked to assemble and link, but cannot run in sim6801,
; which simulates none of the on-chip peripherals.  For a board with an
; external UART (an MC6850 ACIA, say), change PUTCH and GETCH (and drop
; SCI_INIT).
;
; Hook ABI: EXTERNAL procedures receive each argument as a 16-bit word,
; pushed left to right; after TSX the return address is at 0,X and the
; last argument at 2,X (the one before it at 4,X, and so on).  The last
; argument is also in D on entry.  The caller removes the arguments.
; Return BYTE results in B, ADDRESS results in D.  Hooks may change A, B,
; X and CC; S must come back as it was.  They may call the runtime's
; routines (RT_DIV16, RT_MUL16), which ld01 links from libplm.a.

	.TEXT
	EXPORT	RT_STACKTOP,RT_CYCLES100,RT_TIMEK
	EXPORT	PLM_EXIT,PLM_HALT,PLM_SETINT
	EXPORT	PUTCH,GETCH,PUTDEC,EXIT
	IMPORT	RT_DIV16

; A 4.9152 MHz crystal: E = 1.2288 MHz, and E/128 is 9600 baud.
RT_STACKTOP	EQU	$8000		; the stack grows down from $7FFF (top of RAM)
RT_CYCLES100	EQU	123		; TIME: E clock cycles in 100 us (1.2288 MHz)
RT_TIMEK	FCB	(RT_CYCLES100-13)/5	; for RT_TIME: 22, a unit of 125 cycles
SCI_RMCR	EQU	$10		; rate and mode control
SCI_TRCSR	EQU	$11		; transmit/receive control and status
SCI_RDR	EQU	$12		; receive data
SCI_TDR	EQU	$13		; transmit data
SCI_MODE	EQU	$05		; RMCR: internal clock, E/128
SCI_TERE	EQU	$0A		; TRCSR: transmitter and receiver enabled
SCI_TDRE	EQU	$20		; TRCSR: transmit data register empty
				; (and bit 7, RDRF: a byte received)

; end of program; exit status in B.  With no OS to return to, stop here.
; (Under a ROM monitor you could return to it instead.)
PLM_EXIT	BRA	PLM_EXIT

; HALT statement
PLM_HALT	CLRB
	BRA	PLM_EXIT

; the SCI is set up on first use, unless something (a monitor) already
; enabled it, in which case its settings are kept.  Changes A.
SCI_INIT	LDAA	SCI_TRCSR
	BITA	#SCI_TERE
	BNE	SCI_INIT1
	LDAA	#SCI_MODE
	STAA	SCI_RMCR
	LDAA	#SCI_TERE
	STAA	SCI_TRCSR
SCI_INIT1	RTS

; PUTCH: PROCEDURE (C) EXTERNAL; DECLARE C BYTE;   waits for TDRE
PUTCH	BSR	SCI_INIT
PUTCH1	LDAA	SCI_TRCSR
	BITA	#SCI_TDRE
	BEQ	PUTCH1
	STAB	SCI_TDR
	RTS

; GETCH: PROCEDURE BYTE EXTERNAL;   waits for RDRF
GETCH	BSR	SCI_INIT
GETCH1	LDAA	SCI_TRCSR	; RDRF is bit 7 (and reading TRCSR, then
	BPL	GETCH1		; RDR, clears an overrun or framing error)
	LDAB	SCI_RDR
	CLRA
	RTS

; PUTDEC: PROCEDURE (N) EXTERNAL; DECLARE N ADDRESS;
; prints N in decimal followed by CR LF.  The digits come out least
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
PUTDEC3	LDAB	#13
	BSR	PUTCH
	LDAB	#10
	BRA	PUTCH

; EXIT: PROCEDURE (CODE) EXTERNAL; DECLARE CODE BYTE;
EXIT	BRA	PLM_EXIT

; PLM_SETINT: install handler X for interrupt B; called at start-up for
; each INTERRUPT procedure.  INTERRUPT n is the 6801's vector at $FFF0 +
; 2n: 0 SCI, 1 timer overflow, 2 output compare, 3 input capture, 4 IRQ,
; 6 NMI.  On a board whose vectors are in ROM there is nothing to do here:
; build the ROM image with plmc01 --vectors, which puts the INTERRUPT
; procedures' entries (and RT_START for reset) in the vector table, and
; link it with runtime/vectors.ld.  If your monitor sends the vectors
; through a RAM table instead, store X in its slot for interrupt B here.
PLM_SETINT	RTS
