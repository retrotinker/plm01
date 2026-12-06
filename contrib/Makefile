# Example programs built with an installed plm01: plmc01 writes an object
# for as01, ld01 links it with the runtime and the sim hooks, objcopy01
# writes S-records and sim6801 runs them.  With TARGET=mc10, ld01 links
# them with the MC-10 (and Alice) hooks at $5000 instead, and objcopy01
# writes cassette files (hello.c10, sum.c10, keys.c10) to load with CLOADM
# and start with EXEC (or to run in an emulator: xroar -machine mc10 -run
# keys.c10).  With TARGET=psion, plmc01 compiles them for the HD6303,
# ld01 links them twice with the Psion Organiser II XP's hooks, and
# plmob3 makes OPL procedures of them: OB3 files (HELLO.OB3, SUM.OB3,
# KEYS.OB3) to load with the Comms Link, and datapak images (.OPK) to run
# in an emulator (mame psionxp -dpak1 KEYS.OPK, then PROG, RUN, MODE to
# B:, KEYS, EXE).  With TARGET=hx20, plmc01 compiles them for the HD6303,
# ld01 links them with the Epson HX-20's hooks at $0C40, and plmhx20
# makes cassette recordings of them (hello.wav, sum.wav, keys.wav) to
# play into the HX-20's EAR input for BASIC's LOADM "CAS1:HELLO.BIN",,R
# (after the MEMSET plmhx20 prints).
#   make [TARGET=mc10|psion|hx20] [PLM01_SHARE=/usr/local/share/plm01]
.PHONY: all clean

# Supported TARGET values: "sim" (the default), "mc10", "psion" and "hx20"
TARGET ?= sim

PLM01_SHARE ?= /usr/share/plm01
RUNTIME = $(PLM01_SHARE)/runtime
PLMC ?= plmc01
SIM6801 ?= sim6801
AS01 ?= as01
LD01 ?= ld01
OBJCOPY01 ?= objcopy01
PLMOB3 ?= plmob3
PLMHX20 ?= plmhx20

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
else ifeq ($(TARGET), psion)
# OPL procedures for the Psion Organiser II XP (HD6303X): the program
# linked at 0 and at $0101, which plmob3 compares to relocate it; -w
# keeps the output on the display until a key is pressed
all: HELLO.OB3 SUM.OB3 KEYS.OB3

%.s: %.plm
	$(PLMC) --cpu 6303 -o $@ $<

%.lo: %.o
	$(LD01) -T0 -S$(RUNTIME)/psion/psion.ld -L$(RUNTIME) -L$(RUNTIME)/psion -o $@ -Cplm $< -lhooks -lplm

%.hi: %.o
	$(LD01) -T0x0101 -S$(RUNTIME)/psion/psion.ld -L$(RUNTIME) -L$(RUNTIME)/psion -o $@ -Cplm $< -lhooks -lplm

HELLO.OB3: hello.lo hello.hi
	$(PLMOB3) -w -o $@ --opk HELLO.OPK $^

SUM.OB3: sum.lo sum.hi
	$(PLMOB3) -w -o $@ --opk SUM.OPK $^

KEYS.OB3: keys.lo keys.hi
	$(PLMOB3) -w -o $@ --opk KEYS.OPK $^
else ifeq ($(TARGET), hx20)
# cassette recordings for the Epson HX-20 (HD6301): the program linked at
# $0C40, above the hooks' stack, and recorded as file NAME.BIN
all: hello.wav sum.wav keys.wav

%.s: %.plm
	$(PLMC) --cpu 6303 -o $@ $<

%.s19: %.o
	$(LD01) -T0x0C40 -S$(RUNTIME)/hx20/hx20.ld -L$(RUNTIME) -L$(RUNTIME)/hx20 -o $@ -Cplm $< -lhooks -lplm

%.wav: %.s19
	$(PLMHX20) -o $@ $<
else
$(error unknown TARGET: $(TARGET))
endif

clean:
	rm -f *.s *.o *.aout *.s19 *.c10 *.lo *.hi *.OB3 *.OPK *.wav
