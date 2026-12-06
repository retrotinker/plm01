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
RT_TIMEK	FCB	(RT_CYCLES100-13)/5	; for RT_TIME: 17, exactly 100 cycles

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
; each INTERRUPT procedure.  INTERRUPT n is the 6801's vector at $FFF0 +
; 2n: 0 SCI, 1 timer overflow, 2 output compare, 3 input capture, 4 IRQ,
; 6 NMI (plmc01 allows no other number; 5, SWI, and anything above 6 do
; nothing here).  sim6801's vectors are RAM (without --rom), so the
; handler's address is stored in the vector itself.  (sim6801 has no
; on-chip peripherals, so only IRQ and NMI can happen there.)
PLM_SETINT	CMPB	#6
	BHI	PLM_SETINT1
	CMPB	#5
	BEQ	PLM_SETINT1
	PSHX			; the handler
	LDX	#$FFF0
	ASLB
	ABX			; X = $FFF0 + 2n
	PULA
	PULB
	STD	0,X
PLM_SETINT1	RTS
