; plm01 hooks for sim6801 with its I/O block at $FF00 (sim6801 --io 0xFF00,
; the address sim6809 has it at), for ld01: libhooks.a, linked with
; -Lruntime/sim -lhooks.
;
; Hook ABI (see the manual): EXTERNAL procedures receive each argument as
; a 16-bit word pushed left to right (low byte first, so each word is
; big-endian in memory); after TSX the return address is at 0,X and the
; last argument at 2,X (the one before it at 4,X, and so on).  The last
; argument is also in D on entry.  The caller removes the arguments.
; BYTE results are returned in B, ADDRESS results in D.  Hooks may change
; A, B, X and CC; S must come back as it was.
	.TEXT
	EXPORT	RT_STACKTOP,RT_CYCLES100,RT_TIMEK
	EXPORT	PLM_EXIT,PLM_HALT,PLM_SETINT
	EXPORT	PUTCH,PUTDEC,GETCH,EXIT
SIM_IO	EQU	$FF00		; sim6801 --io 0xFF00
RT_STACKTOP	EQU	$FF00		; the stack grows down from $FEFF
RT_CYCLES100	EQU	100		; TIME: sim6801 counts cycles; 1 MHz E clock
RT_TIMEK	EQU	(RT_CYCLES100-7)/6	; for RT_TIME: 15, exactly 100 cycles

; end of program; B = exit status
PLM_EXIT	STAB	SIM_IO+2
	BRA	PLM_EXIT

; HALT statement
PLM_HALT	CLRB
	BRA	PLM_EXIT

; PUTCH: PROCEDURE (C) EXTERNAL; DECLARE C BYTE;
PUTCH	STAB	SIM_IO
	RTS

; PUTDEC: PROCEDURE (N) EXTERNAL; DECLARE N ADDRESS;   prints N and a newline
PUTDEC	STD	SIM_IO+4
	RTS

; GETCH: PROCEDURE BYTE EXTERNAL;   returns 0 at end of input
GETCH	LDAB	SIM_IO+1
	CLRA
	RTS

; EXIT: PROCEDURE (CODE) EXTERNAL; DECLARE CODE BYTE;
EXIT	BRA	PLM_EXIT

; PLM_SETINT: install handler X for interrupt B; called at start-up for
; each INTERRUPT procedure.  sim6801's vectors are RAM (without --rom),
; so the handler's address is stored in the vector itself.  The numbers
; are still plm09's (0 IRQ, 1 FIRQ, 2 NMI) until milestone M4 settles the
; 6801's: 0 is IRQ ($FFF8), 2 is NMI ($FFFC), and 1 (the 6809's FIRQ,
; which the 6801 doesn't have) and any other number do nothing.
PLM_SETINT	TSTB
	BNE	PLM_SETINT1
	STX	$FFF8		; IRQ
	RTS
PLM_SETINT1	CMPB	#2
	BNE	PLM_SETINT2
	STX	$FFFC		; NMI
PLM_SETINT2	RTS
