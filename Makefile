VERSION := 0.8.1

# CFLAGS and LDFLAGS may be replaced (rpmbuild sets its own); the language
# and warning flags are always used, and WERROR= turns off -Werror
CC      ?= gcc
CFLAGS  ?= -O2 -g
WERROR  ?= -Werror
ALL_CFLAGS = -std=c11 -Wall -Wextra $(WERROR) $(CPPFLAGS) $(CFLAGS) -DPLM01_VERSION='"$(VERSION)"'
BUILD   := build

PLMC_SRCS := $(wildcard src/*.c)
PLMC_OBJS := $(PLMC_SRCS:src/%.c=$(BUILD)/src/%.o)

PLMC := $(BUILD)/plmc01
# plmob3 makes Psion Organiser II OB3 files of programs (tools/plmob3.c)
PLMOB3 := $(BUILD)/plmob3
# plmhx20 makes Epson HX-20 cassette recordings of programs (tools/plmhx20.c)
PLMHX20 := $(BUILD)/plmhx20

# the tests run programs in sim6801 (https://github.com/retrotinker/sim6801)
SIM6801   ?= sim6801
# the runtime libraries are built, and programs assembled and linked, with
# mc6801-tools 2.3.0 or later (https://github.com/retrotinker/mc6801-tools)
AS01      ?= as01
AR01      ?= ar01
LD01      ?= ld01
OBJCOPY01 ?= objcopy01
export SIM6801 AS01 LD01 OBJCOPY01
# the fuzz suite builds its generator with the same C compiler
export CC

PREFIX ?= /usr/local
BINDIR ?= $(PREFIX)/bin
MANDIR ?= $(PREFIX)/share/man
DATADIR ?= $(PREFIX)/share
MANPAGES := docs/man/plmc01.1 docs/man/plmob3.1 docs/man/plmhx20.1

# The runtime for ld01, built in place so that -Lruntime -Lruntime/TARGET
# finds it in the source tree as in the installed one: crtplm.o (the
# start-up code, ld01 -Cplm), libplm.a (one module per routine, so ld01
# links only those a program uses) and each target's libhooks.a.
# (runtime/example/hooks.s is a template, assembled by the rt suite but
# not made a library: it is linked as an object in place of -lhooks.)
# mc10 is the Tandy MC-10's and the Matra Alice's (Micro Color BASIC),
# psion the Psion Organiser II XP's (with its ld01 script, psion.ld), hx20
# the Epson HX-20's (with its ld01 script, hx20.ld).
RT_MODULES := mul16 div16 copy time parity
RT_LIB_OBJS := $(RT_MODULES:%=runtime/%.o)
HOOK_TARGETS := sim mc10 psion hx20
HOOK_LIBS := $(HOOK_TARGETS:%=runtime/%/libhooks.a)
RUNTIME_LIBS := runtime/crtplm.o runtime/libplm.a $(HOOK_LIBS)

N ?= 200

.PHONY: all runtime install rpm srpm docs test man-test rt-test lex-test parse-test err-test run-test obj-test mc10-test xroar-mc10-test xroar-alice-test psion-test mame-psionxp-test hx20-test hex20-test fuzz-test run6303-test obj6303-test fuzz6303-test run clean

all: $(PLMC) $(PLMOB3) $(PLMHX20) runtime

runtime: $(RUNTIME_LIBS)

runtime/crtplm.o: runtime/crt0.s
	$(AS01) -o $@ $<

runtime/%.o: runtime/%.s
	$(AS01) -o $@ $<

runtime/libplm.a: $(RT_LIB_OBJS)
	rm -f $@
	$(AR01) rc $@ $^

runtime/%/libhooks.a: runtime/%/hooks.o
	rm -f $@
	$(AR01) rc $@ $^

.SECONDARY: $(HOOK_LIBS:libhooks.a=hooks.o)

$(PLMC): $(PLMC_OBJS)
	$(CC) $(ALL_CFLAGS) $(LDFLAGS) -o $@ $^

$(PLMOB3): tools/plmob3.c Makefile | $(BUILD)/src
	$(CC) $(ALL_CFLAGS) $(LDFLAGS) -o $@ $<

$(PLMHX20): tools/plmhx20.c Makefile | $(BUILD)/src
	$(CC) $(ALL_CFLAGS) $(LDFLAGS) -o $@ $<

$(BUILD)/src/%.o: src/%.c | $(BUILD)/src
	$(CC) $(ALL_CFLAGS) -MMD -MP -c -o $@ $<

$(BUILD)/src:
	mkdir -p $@

-include $(PLMC_OBJS:.o=.d)

# plmc01 prints VERSION (--version), so it is rebuilt when it changes
$(BUILD)/src/main.o: Makefile

# install plmc01, plmob3 and plmhx20 in BINDIR (default $(PREFIX)/bin,
# PREFIX default /usr/local), their man pages in MANDIR/man1 (default
# $(PREFIX)/share/man) and the runtime in DATADIR/plm01/runtime (default
# $(PREFIX)/share): the libraries with their sources (each HOOK_TARGETS
# directory, with the ld01 scripts runtime/psion/psion.ld and
# runtime/hx20/hx20.ld), runtime/
# vectors.ld (the ld01 script for --vectors programs) and runtime/example's
# template; DESTDIR prefixes them all for staged installs.
install: all
	install -d $(DESTDIR)$(BINDIR) $(DESTDIR)$(MANDIR)/man1
	install -m 755 $(PLMC) $(PLMOB3) $(PLMHX20) $(DESTDIR)$(BINDIR)
	install -m 644 $(MANPAGES) $(DESTDIR)$(MANDIR)/man1
	install -d $(DESTDIR)$(DATADIR)/plm01/runtime
	install -m 644 runtime/*.s runtime/crtplm.o runtime/libplm.a runtime/vectors.ld \
		$(DESTDIR)$(DATADIR)/plm01/runtime
	for d in $(HOOK_TARGETS) example; do \
		install -d $(DESTDIR)$(DATADIR)/plm01/runtime/$$d && \
		install -m 644 $$(ls runtime/$$d/*.s runtime/$$d/*.a runtime/$$d/*.ld 2>/dev/null) \
			$(DESTDIR)$(DATADIR)/plm01/runtime/$$d || exit 1; \
	done

# Fedora RPMs, in build/rpm.  The tarball is the release tag v$(VERSION),
# the same files as the GitHub archive the spec's Source0 names, or HEAD
# while VERSION isn't tagged yet; the spec itself comes from the work tree.
RPMTOP := $(abspath $(BUILD)/rpm)
TARBALL := $(RPMTOP)/SOURCES/plm01-$(VERSION).tar.gz
RPMTREE = $(shell git rev-parse -q --verify refs/tags/v$(VERSION) >/dev/null && echo v$(VERSION) || echo HEAD)

$(TARBALL): .FORCE
	mkdir -p $(RPMTOP)/SOURCES
	@echo "plm01-$(VERSION).tar.gz from $(RPMTREE)"
	git archive --format=tar.gz --prefix=plm01-$(VERSION)/ -o $@ $(RPMTREE)

# the patch plm01.spec applies: the documentation's runtime paths changed to
# the directory the spec installs it in (make install DATADIR=%{_datadir})
RPM_DATADIR := $(shell rpm --eval '%{_datadir}' 2>/dev/null)
RPMDOCS := README.md docs/plmc01.md docs/man/plmc01.1 docs/man/plmob3.1 docs/man/plmhx20.1
DOCPATCH := $(RPMTOP)/SOURCES/plm01-$(VERSION)-datadir.patch

$(DOCPATCH): $(TARBALL)
	rm -rf $(RPMTOP)/docpatch && mkdir -p $(RPMTOP)/docpatch/a $(RPMTOP)/docpatch/b
	tar -xzf $(TARBALL) -C $(RPMTOP)/docpatch/a --strip-components=1
	tar -xzf $(TARBALL) -C $(RPMTOP)/docpatch/b --strip-components=1
	cd $(RPMTOP)/docpatch/b && python3 -I tools/rpmdocs.py $(RPM_DATADIR) $(RPMDOCS)
	cd $(RPMTOP)/docpatch && { diff -ruN a b > $@; [ $$? -eq 1 ]; }
	rm -rf $(RPMTOP)/docpatch

rpm: $(TARBALL) $(DOCPATCH)
	rm -rf $(RPMTOP)/RPMS $(RPMTOP)/SRPMS
	rpmbuild -ba --define "_topdir $(RPMTOP)" plm01.spec

srpm: $(TARBALL) $(DOCPATCH)
	rpmbuild -bs --define "_topdir $(RPMTOP)" plm01.spec

.FORCE:

# every suite: rt, run, obj, mc10, psion, hx20 and fuzz use mc6801-tools
# and sim6801 (run6303, obj6303 and fuzz6303 too, compiling with --cpu
# 6303; psion also plmob3 and python3, hx20 plmhx20 and python3), man,
# lex, parse and err only plmc01, plmob3, plmhx20, python3 and groff;
# xroar-mc10 and xroar-alice also XRoar and the machine's ROM (MC10_ROM,
# ALICE_ROM), mame-psionxp MAME and the Psion Organiser II XP's ROM set
# (PSION_ROMS), hex20 the hex20 emulator (on PATH or HEX20) and the
# HX-20's ROMs (HX20_ROMS), and they skip themselves without
test: rt-test man-test lex-test parse-test err-test run-test obj-test mc10-test xroar-mc10-test xroar-alice-test psion-test mame-psionxp-test hx20-test hex20-test fuzz-test run6303-test obj6303-test fuzz6303-test

man-test lex-test parse-test err-test rt-test run-test obj-test mc10-test xroar-mc10-test xroar-alice-test psion-test mame-psionxp-test hx20-test hex20-test run6303-test obj6303-test: all
	tests/run_tests.sh $(@:-test=)

fuzz-test fuzz6303-test: all
	tests/run_tests.sh $(@:-test=) $(N)

run: all
	@test -n "$(F)" || { echo "usage: make run F=file.plm" >&2; exit 2; }
	tests/run_tests.sh one $(F)

# PDF manuals.  docs/tex supplies a stand-in for footnotehyper.sty, which
# pandoc's LaTeX template needs but this TeX installation lacks.
DOCS := docs/plmc01.pdf

docs: $(DOCS)

docs/%.pdf: docs/%.md docs/tex/footnotehyper.sty
	cd docs && TEXINPUTS=./tex//: pandoc $*.md -o $*.pdf --pdf-engine=xelatex

clean:
	rm -rf $(BUILD)
	rm -f runtime/*.o runtime/*.a runtime/*/*.o runtime/*/*.a
