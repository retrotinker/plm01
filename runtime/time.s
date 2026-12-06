; RT_TIME: wait B * 100 microseconds (PL/M-80 TIME; B = 0 returns at
; once).  Changes A, B and CC.
;
; The hooks give RT_CYCLES100, the CPU (E clock) cycles in 100
; microseconds, and RT_TIMEK, a byte in their code holding
; (RT_CYCLES100 - 13) / 5 (a byte, not an EQU: as01 needs an absolute
; value for an 8-bit immediate operand, and an imported one isn't).  The
; loop uses only instructions that take the same cycles on the
; MC6801/6803 and the HD6301/6303 (extended and immediate operands and
; branches), so one RT_TIMEK is right for both: each pass of the outer
; loop takes 5 * RT_TIMEK + 15 cycles (LDAA extended 4, then RT_TIMEK
; times SUBA # 2 + BNE 3, then BRN 3, BRN 3, SUBB # 2, BNE 3), so
; RT_TIMEK is the nearest whole number and, when RT_CYCLES100 is a
; multiple of 5, the wait is exact: at 1 MHz (RT_CYCLES100 = 100,
; RT_TIMEK = 17) one unit is 100 cycles.  The call itself adds CMPB # 2
; + BEQ 3 + RTS 5, besides the JSR.  RT_TIMEK must be 1 to 255:
; RT_CYCLES100 from 18 to 1290 (a 12.9 MHz E clock).  Interrupts, if
; enabled, make the wait longer.
	.TEXT
	EXPORT	RT_TIME
	IMPORT	RT_TIMEK
RT_TIME	CMPB	#0		; not TSTB: 1 cycle on the HD6303
	BEQ	RT_TIME3
RT_TIME1	LDAA	>RT_TIMEK
RT_TIME2	SUBA	#1		; not DECA: 1 cycle on the HD6303
	BNE	RT_TIME2
	BRN	RT_TIME2	; BRN, BRN: a pass is 5 * RT_TIMEK + 15 cycles
	BRN	RT_TIME2
	SUBB	#1
	BNE	RT_TIME1
RT_TIME3	RTS
