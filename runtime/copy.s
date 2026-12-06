; RT_COPY: copy D bytes from the address in X to the address in the word
; RT_CDST, upwards (D = 0 copies nothing).  Used by MOVE, and to copy
; INITIAL values to their place AT a number at start-up.
;
; In:  X = source, D = count, RT_CDST = destination (the caller stores
;      it first: the 6801 has one index register, so the destination
;      pointer lives in memory).
; Out: X = source + count, RT_CDST = destination + count.  Changes A, B,
;      X and CC.
;
; RT_CDST is in .BSS (location counter 4), and a module that stores it
; must IMPORT it under .BSS (ld01 warns otherwise).  RT_COPY's three
; words (RT_CDST, RT_CSRC and RT_CEND) are in fixed memory, so RT_COPY
; isn't reentrant: an interrupt that copies while the interrupted code is
; copying must save and restore all three, which is why they are
; exported.  plmc01's interrupt entries (RT_INTn) do that when the
; INTERRUPT procedure may MOVE.
	.TEXT
	EXPORT	RT_COPY
RT_COPY	STX	RT_CSRC
	ADDD	RT_CSRC		; the end of the source (wraps past $FFFF
	STD	RT_CEND		; as the pointers do)
RT_COPY1	CPX	RT_CEND
	BEQ	RT_COPY2
	LDAA	0,X
	INX
	STX	RT_CSRC
	LDX	RT_CDST
	STAA	0,X
	INX
	STX	RT_CDST
	LDX	RT_CSRC
	BRA	RT_COPY1
RT_COPY2	RTS

	.BSS
	EXPORT	RT_CDST,RT_CSRC,RT_CEND
RT_CDST	RMB	2		; the destination (set by the caller)
RT_CSRC	RMB	2		; the source, while X is the destination
RT_CEND	RMB	2		; source + count
