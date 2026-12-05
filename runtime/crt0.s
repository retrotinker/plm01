; plm01 start-up code (as01; built as crtplm.o, which ld01 -Cplm links
; first).  The hooks must define RT_STACKTOP and PLM_EXIT.
;
; RT_STACKTOP is one above the highest byte of the stack: TXS makes
; S = RT_STACKTOP - 1, where the 6801 pushes its first byte (it stores,
; then decrements), so the stack is the bytes below RT_STACKTOP.
; RT_STACKTOP = 0 means "keep running on the caller's stack" (for example
; a monitor's or BASIC's, so that PLM_EXIT can return with LDS RT_ENTRYS
; and RTS).  The 6801 has no direct page register to set: direct
; addressing is always page zero.
;
; RT_ENTRYS (S on entry to RT_START) is in .BSS (location counter 4):
; a module that imports it must do so under .BSS, or ld01 warns.
	.TEXT
	ENTRY	RT_START
	EXPORT	RT_START,RT_ENTRYS
	IMPORT	PLM_MAIN,PLM_EXIT,RT_STACKTOP
RT_START	STS	RT_ENTRYS
	LDX	#RT_STACKTOP
	BEQ	RT_START1
	TXS			; S = RT_STACKTOP - 1
RT_START1	JSR	PLM_MAIN
	CLRB			; normal end of program: exit status 0
	JMP	PLM_EXIT

	.BSS
RT_ENTRYS	RMB	2		; S on entry to RT_START
