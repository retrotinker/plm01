# Example programs built with an installed plm01: plmc01 writes an object
# for as01, ld01 links it with the runtime and the sim hooks, objcopy01
# writes S-records and sim6801 runs them.
#   make [PLM01_SHARE=/usr/local/share/plm01]
.PHONY: all clean

all: hello sum

# Supported TARGET values: "sim" (the default)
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

%: %.s19
	$(SIM6801) --io 0xFF00 $<
else
$(error unknown TARGET: $(TARGET))
endif

clean:
	rm -f *.s *.o *.aout *.s19
