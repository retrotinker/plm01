; RT_TIME: wait B * 100 microseconds (PL/M-80 TIME; B = 0 returns at
; once).  Changes B, X and CC.
;
; The hooks give RT_CYCLES100, the CPU (E clock) cycles in 100
; microseconds, and RT_TIMEK = (RT_CYCLES100 - 7) / 6 (as01 can't
; compute with an imported symbol, so the hooks do).  With the MC6801's
; cycle counts each pass of the outer loop takes 6 * RT_TIMEK + 10
; cycles (LDX # 3, then RT_TIMEK times DEX 3 + BNE 3, then NOP 2, DECB 2,
; BNE 3), so RT_TIMEK is the nearest whole number and, when
; RT_CYCLES100 - 10 is a multiple of 6, the wait is exact: at 1 MHz
; (RT_CYCLES100 = 100, RT_TIMEK = 15) one unit is 100 cycles.  The call
; itself adds TSTB 2 + BEQ 3 + RTS 5, besides the JSR.  RT_CYCLES100
; must be at least 16 (RT_TIMEK >= 1).  Interrupts, if enabled, make
; the wait longer.
;
; The HD6301/6303 runs these instructions in other counts (DEX, NOP and
; DECB take 1 cycle: 4 * RT_TIMEK + 8 per pass), so a 6303 target needs
; another RT_TIMEK (milestone M6).
	.TEXT
	EXPORT	RT_TIME
	IMPORT	RT_TIMEK
RT_TIME	TSTB
	BEQ	RT_TIME3
RT_TIME1	LDX	#RT_TIMEK
RT_TIME2	DEX
	BNE	RT_TIME2
	NOP			; makes a pass 6 * RT_TIMEK + 10 cycles
	DECB
	BNE	RT_TIME1
RT_TIME3	RTS
