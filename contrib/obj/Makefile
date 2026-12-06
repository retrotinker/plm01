# Two PL/M modules compiled with plmc01, assembled by as01 and linked by
# ld01 with the runtime and the sim hooks, using an installed plm01, and
# run in sim6801.  The main module (main.plm) is the one with statements.
#   make [PLM01_SHARE=/usr/local/share/plm01]
.PHONY: all demo clean

all: demo

PLM01_SHARE ?= /usr/share/plm01
RUNTIME = $(PLM01_SHARE)/runtime
PLMC ?= plmc01
SIM6801 ?= sim6801
AS01 ?= as01
LD01 ?= ld01
OBJCOPY01 ?= objcopy01

%.s: %.plm
	$(PLMC) -o $@ $<

%.o: %.s
	$(AS01) -o $@ $<

demo.s19: main.o util.o
	$(LD01) -T0x0100 -L$(RUNTIME) -L$(RUNTIME)/sim -o demo.aout -Cplm $^ -lhooks -lplm
	$(OBJCOPY01) -O srec demo.aout $@

demo: demo.s19
	$(SIM6801) --io 0xFF00 $<

clean:
	rm -f *.s *.o *.aout *.s19
