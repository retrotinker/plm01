# plm01 M1: this is still plm09's build, with bcc09's 6809 tools and
# sim6809, and plm01 installs no runtime yet; M3 (and M4 for contrib/obj)
# moves it to mc6801-tools and sim6801.
.PHONY: all clean

all: hello sum

# Supported TARGET values: "sim" (the default)
TARGET ?= sim

PLM01_SHARE = /usr/share/plm01
RUNTIME = $(PLM01_SHARE)/runtime
PLMC ?= plmc01
SIM6809 ?= sim6809
AS09 ?= as09
LD09 ?= ld09
OBJCOPY09 ?= objcopy09

%.o: %.s
	$(AS09) -o $@ $<

ifeq ($(TARGET), sim)
# an object for as09, linked by ld09 with the runtime and the sim hooks
%.s: %.plm
	$(PLMC) -o $@ $<

%.s19: %.o
	$(LD09) -T0100 -L$(RUNTIME) -L$(RUNTIME)/sim -o $*.aout -Cplm $< -lhooks -lplm
	$(OBJCOPY09) -O srec $*.aout $@

%: %.s19
	$(SIM6809) $<
else
$(error unknown TARGET: $(TARGET))
endif

clean:
	rm -f *.s *.o *.aout *.s19
