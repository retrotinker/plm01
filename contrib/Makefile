# Example programs built with an installed plm01: plmc01 writes an object
# for as01, ld01 links it with the runtime and the sim hooks, objcopy01
# writes S-records and sim6801 runs them.  With TARGET=mc10, ld01 links
# them with the MC-10 (and Alice) hooks at $5000 instead, and objcopy01
# writes cassette files (hello.c10, sum.c10, keys.c10) to load with CLOADM
# and start with EXEC (or to run in an emulator: xroar -machine mc10 -run
# keys.c10).
#   make [TARGET=mc10] [PLM01_SHARE=/usr/local/share/plm01]
.PHONY: all clean

# Supported TARGET values: "sim" (the default) and "mc10"
TARGET ?= sim

PLM01_SHARE ?= /usr/share/plm01
RUNTIME = $(PLM01_SHARE)/runtime
PLMC ?= plmc01
SIM6801 ?= sim6801
AS01 ?= as01
LD01 ?= ld01
OBJCOPY01 ?= objcopy01

%.o: %.s
	$(AS01) -o $@ $<

ifeq ($(TARGET), sim)
# an object for as01, linked by ld01 with the runtime and the sim hooks
%.s: %.plm
	$(PLMC) -o $@ $<

%.s19: %.o
	$(LD01) -T0x0100 -L$(RUNTIME) -L$(RUNTIME)/sim -o $*.aout -Cplm $< -lhooks -lplm
	$(OBJCOPY01) -O srec $*.aout $@

all: hello sum

%: %.s19
	$(SIM6801) --io 0xFF00 $<
else ifeq ($(TARGET), mc10)
# a cassette file for the MC-10 or Alice with the 16K RAM pack, loaded at
# $5000 (CLEAR 100,20480 keeps BASIC below it)
all: hello.c10 sum.c10 keys.c10

%.s: %.plm
	$(PLMC) -o $@ $<

%.c10: %.o
	$(LD01) -T0x5000 -L$(RUNTIME) -L$(RUNTIME)/mc10 -o $*.aout -Cplm $< -lhooks -lplm
	$(OBJCOPY01) -O c10 -n $(shell echo $* | tr a-z A-Z) $*.aout $@
else
$(error unknown TARGET: $(TARGET))
endif

clean:
	rm -f *.s *.o *.aout *.s19 *.c10
