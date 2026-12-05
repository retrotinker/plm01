VERSION := 0.1.0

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

PREFIX ?= /usr/local
BINDIR ?= $(PREFIX)/bin
MANDIR ?= $(PREFIX)/share/man
MANPAGES := docs/man/plmc01.1

# M1 (the skeleton): plmc01's front end is plm09's and its code generator
# still emits plm09's 6809 assembly, until M3 rewrites it for the 6801.
# runtime/ is still plm09's 6809 runtime, rewritten in M2, which brings
# back the rules that build it (crtplm.o, libplm.a and each target's
# libhooks.a, with mc6801-tools' as01 and ar01), its installation in
# DATADIR/plm01/runtime and the suites that need it.

N ?= 200

.PHONY: all install rpm srpm docs test man-test rt-test lex-test parse-test err-test run-test obj-test fuzz-test run clean

all: $(PLMC)

$(PLMC): $(PLMC_OBJS)
	$(CC) $(ALL_CFLAGS) $(LDFLAGS) -o $@ $^

$(BUILD)/src/%.o: src/%.c | $(BUILD)/src
	$(CC) $(ALL_CFLAGS) -MMD -MP -c -o $@ $<

$(BUILD)/src:
	mkdir -p $@

-include $(PLMC_OBJS:.o=.d)

# plmc01 prints VERSION (--version), so it is rebuilt when it changes
$(BUILD)/src/main.o: Makefile

# install plmc01 in BINDIR (default $(PREFIX)/bin, PREFIX default
# /usr/local) and its man page in MANDIR/man1 (default
# $(PREFIX)/share/man); DESTDIR prefixes them both for staged installs.
# (M2 adds the runtime, in DATADIR/plm01/runtime.)
install: all
	install -d $(DESTDIR)$(BINDIR) $(DESTDIR)$(MANDIR)/man1
	install -m 755 $(PLMC) $(DESTDIR)$(BINDIR)
	install -m 644 $(MANPAGES) $(DESTDIR)$(MANDIR)/man1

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

# (plm09's spec also applied a patch made by tools/rpmdocs.py, pointing the
# documentation's runtime paths at the installed runtime; plm01 installs
# no runtime until M2, which brings the patch back.)

rpm: $(TARBALL)
	rm -rf $(RPMTOP)/RPMS $(RPMTOP)/SRPMS
	rpmbuild -ba --define "_topdir $(RPMTOP)" plm01.spec

srpm: $(TARBALL)
	rpmbuild -bs --define "_topdir $(RPMTOP)" plm01.spec

.FORCE:

# M1: the suites that need only plmc01, python3 and groff.  rt (M2), run
# and fuzz (M3) and obj (M4) wait for the 6801 runtime and code generator:
# until then run_tests.sh reports them skipped.
test: man-test lex-test parse-test err-test

man-test lex-test parse-test err-test rt-test run-test obj-test: all
	tests/run_tests.sh $(@:-test=)

fuzz-test: all
	tests/run_tests.sh fuzz $(N)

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
