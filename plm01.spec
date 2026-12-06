Name:           plm01
Version:        0.8.1
Release:        1%{?dist}
Summary:        PL/M-80 compiler for the Motorola 6801 (in development)

License:        MIT
URL:            https://github.com/retrotinker/plm01
Source0:        %{url}/archive/v%{version}/%{name}-%{version}.tar.gz
# made by make rpm with tools/rpmdocs.py: the documentation's runtime paths
# (-Lruntime ...) changed to %%{_datadir}/plm01/runtime, where this package
# installs the runtime, and the PDF manual's to plm01-doc's directory
Patch0:         %{name}-%{version}-datadir.patch

BuildRequires:  gcc
BuildRequires:  make
# to rebuild the PDF manual from the patched Markdown: the TeX packages
# xelatex reads for it (pandoc's template skips some, such as parskip,
# when they aren't installed)
BuildRequires:  pandoc-cli
BuildRequires:  texlive-xetex
BuildRequires:  texlive-latex
BuildRequires:  texlive-amsfonts
BuildRequires:  texlive-amsmath
BuildRequires:  texlive-bookmark
BuildRequires:  texlive-booktabs
BuildRequires:  texlive-etoolbox
BuildRequires:  texlive-fontspec
BuildRequires:  texlive-geometry
BuildRequires:  texlive-hyperref
BuildRequires:  texlive-iftex
BuildRequires:  texlive-lm
BuildRequires:  texlive-lm-math
BuildRequires:  texlive-microtype
BuildRequires:  texlive-tools
BuildRequires:  texlive-unicode-math
BuildRequires:  texlive-url
BuildRequires:  texlive-xcolor
BuildRequires:  texlive-xurl
# as01 and ar01, for the runtime libraries; ld01 and objcopy01 for %%check
# (2.3.0: the long branches plmc01's code uses, and as01 -c 6301)
BuildRequires:  mc6801-tools >= 2.3.0
# for %%check: the rt, run, psion, hx20 and fuzz suites run programs in
# sim6801 --io
BuildRequires:  sim6801 >= 1.0.0
BuildRequires:  python3
BuildRequires:  groff-base
BuildRequires:  diffutils
# programs are linked with the runtime by mc6801-tools' ld01 (and
# assembled by its as01, converted by its objcopy01)
Requires:       mc6801-tools >= 2.3.0
# runs programs linked with the runtime/sim hooks
Recommends:     sim6801
Recommends:     %{name}-doc = %{version}-%{release}

%description
plm01 is a compiler for PL/M-80, plmc01, for the Motorola MC6801/6803 and
Hitachi HD6301/6303, forked from plm09 (a PL/M-80 compiler for the 6809).
It is in development: its front end (lexer, parser and semantic checks)
is complete, it writes MC6801 assembly for mc6801-tools' as01 for every
expression and statement and for every kind of procedure (EXTERNAL,
PUBLIC, REENTRANT and INTERRUPT ones included), and its runtime
libraries (start-up code, multiply, divide, copy, TIME, PARITY) and
hooks are linked with the programs by ld01, with an ld01 script for
programs that carry the 6801's vector table.  There are hooks for the
sim6801 simulator, and for the Tandy MC-10 (with the 16K RAM pack) and
the Matra & Hachette Alice under Micro Color BASIC, whose programs
objcopy01 writes as cassette files, for the Psion Organiser II XP,
whose programs plmob3 makes OPL procedures of: OB3 files, which the
Comms Link loads, and OPK images of its memory packs, and for the Epson
HX-20, whose programs plmhx20 makes cassette recordings of, WAV files
that its BASIC's LOADM loads.  An option makes
it write code for the Hitachi HD6301/6303 that uses that processor's own
instructions (XGDX, AIM, OIM, EIM, TIM).  More targets are to come.  The
PDF manual is in plm01-doc.

%package doc
Summary:        The plmc01 manual, for the PL/M-80 compiler for the Motorola 6801
BuildArch:      noarch

%description doc
The plmc01 manual (PDF): building and installing plm01, the PL/M-80 it
compiles and its semantics, the diagnostics, the runtime and hooks for
the 6801, running programs on the MC-10, the Alice, the Psion
Organiser II XP and the Epson HX-20, and the code it generates.

%prep
%autosetup -p1
# the patch must name the directory %%install puts the runtime in
grep -q -- '%{_datadir}/plm01/runtime/sim' docs/plmc01.md

%build
%set_build_flags
%make_build WERROR=
# the PDF manual, from the patched Markdown
make -B docs

%install
%make_install PREFIX=%{_prefix} BINDIR=%{_bindir} MANDIR=%{_mandir} DATADIR=%{_datadir} WERROR=

%check
# the suites that need nothing beyond mc6801-tools, sim6801, python3 and
# groff: all but xroar-mc10, xroar-alice and mame-psionxp (XRoar, MAME and
# the machines' ROMs)
make WERROR= rt-test man-test lex-test parse-test err-test run-test obj-test mc10-test \
    psion-test hx20-test fuzz-test run6303-test obj6303-test fuzz6303-test

%files
%license LICENSE
%doc README.md
%{_bindir}/plmc01
%{_bindir}/plmob3
%{_bindir}/plmhx20
%{_mandir}/man1/plmc01.1*
%{_mandir}/man1/plmob3.1*
%{_mandir}/man1/plmhx20.1*
%{_datadir}/%{name}/

%files doc
%license LICENSE
%doc docs/plmc01.pdf

%changelog
* Sun Dec 06 2026 John W. Linville <linville@tuxdriver.com> - 0.8.1-1
- The documentation of the HX-20 target gave the wrong LOADM statement:
  BASIC's syntax is LOADM "file"[,[offset][,R]], so LOADM
  "CAS1:NAME.BIN",R loads the program without running it; the manual,
  the man pages, contrib and the hooks' comments now say ,,R
- New test suite hex20: the HX-20 recordings loaded and run from the
  real ROMs (1.0 and 1.1) in the hex20 emulator, when it and the ROMs
  are present (not run by %%check)

* Sun Dec 06 2026 John W. Linville <linville@tuxdriver.com> - 0.8.0-1
- Milestone M8: the Epson HX-20 (its main HD6301): hooks (runtime/hx20)
  on the operating system's jump table (DSPSCR, the virtual screen, and
  KEYIN), a CLS hook, the RAM interrupt vectors of the interrupts the
  system leaves free, a stack of the program's own ($0A40-$0C3F, the
  program at $0C40) and a return to BASIC or the monitor; an ld01
  script, hx20.ld, that writes the program and its .BSS as S-records
- New command plmhx20 (with a man page): makes such a program a
  cassette recording for the HX-20's external cassette interface (a
  WAV file, as the monitor's W command records), which BASIC's
  LOADM "CAS1:..." loads, and prints the MEMSET address it needs
- %%check runs the hx20 suite (the recordings decoded and checked
  against the documented format, and the programs run in sim6801
  against a stand-in for the ROM)
- contrib: make TARGET=hx20

* Sun Dec 06 2026 John W. Linville <linville@tuxdriver.com> - 0.7.0-1
- Milestone M7: the Psion Organiser II XP (HD6303X): hooks (runtime/psion)
  on the operating system's DP$EMIT and KB$GETK services, a CLS hook, the
  RAM interrupt vectors for the interrupts the system leaves free, and a
  return to OPL with the exit status; an ld01 script, psion.ld, for
  programs that must be one block
- New command plmob3 (with a man page): makes such a program, linked at
  0 and at $0101, an OPL procedure that relocates and runs it, as an OB3
  file for the Comms Link and optionally an OPK datapak image
  (the program gets a stack of its own, 256 bytes by default: -s)
- %%check runs the psion suite (the hooks and plmob3's procedures in
  sim6801 against a stand-in for the operating system and OPL); the suite
  on the real ROM under MAME isn't run there
- contrib: make TARGET=psion

* Sun Dec 06 2026 John W. Linville <linville@tuxdriver.com> - 0.6.1-1
- RT_TIME's loop takes the same cycles on the MC6801 and the HD6301/6303
  (5 * RT_TIMEK + 15 a unit), so one set of hooks times TIME right on
  both; RT_TIMEK is now a byte in the hooks, FCB (RT_CYCLES100-13)/5
  (hooks written for 0.6.0 must change their RT_TIMEK EQU)
- The rt suite runs on both processors; run6303 includes the time test

* Sun Dec 06 2026 John W. Linville <linville@tuxdriver.com> - 0.6.0-1
- Milestone M6: plmc01 --cpu 6303 (or 6301) writes code for the Hitachi
  HD6301/6303, with its CPU directive for as01: XGDX where D and X trade
  values, AIM/OIM/EIM for a variable ANDed, ORed or XORed with a
  constant, TIM for IF/WHILE tests of a variable ANDed with a constant;
  the default (6801, 6803) output is unchanged
- %%check runs the run6303, obj6303 and fuzz6303 suites (in sim6801
  -c 6303)

* Sun Dec 06 2026 John W. Linville <linville@tuxdriver.com> - 0.5.0-1
- Milestone M5: hooks for the Tandy MC-10 with the 16K RAM pack and the
  Matra & Hachette Alice (runtime/mc10, one library for both ROMs) on
  Micro Color BASIC's character output, keyboard and screen clear (a CLS
  hook), its RAM interrupt vectors, BASIC's stack and a return to BASIC;
  programs linked at $5000 and written as cassette files by objcopy01
- %%check runs the mc10 suite (the hooks in sim6801 against a stand-in
  for the ROM); the suites on the real ROMs under XRoar aren't run there
- contrib: make TARGET=mc10, and keys.plm

* Sat Dec 05 2026 John W. Linville <linville@tuxdriver.com> - 0.4.0-1
- Milestone M4: REENTRANT procedures, with their frames on the 6801's
  stack (reached through TSX and the compile-time stack depth, frames of
  any size), INTERRUPT procedures numbered by the 6801's vectors (0 SCI,
  1 timer overflow, 2 output compare, 3 input capture, 4 IRQ, 6 NMI),
  --vectors and the ld01 script vectors.ld (installed with the runtime)
- the sim hooks' PLM_SETINT stores any of those vectors; RT_COPY's
  words are exported, for the interrupt entries to save
- %%check runs the obj suite, and the fuzz suite with REENTRANT programs

* Sat Dec 05 2026 John W. Linville <linville@tuxdriver.com> - 0.3.0-1
- Milestone M3: plmc01 writes MC6801 assembly for as01 (code generation
  "A": the hardware stack, its depth tracked at compile time, operands
  reached through TSX), linked by ld01 with the runtime: every
  expression and statement, and ordinary, EXTERNAL and PUBLIC procedures;
  REENTRANT and INTERRUPT procedures and --vectors are rejected until M4
- EXTERNAL and PUBLIC names may not be as01's registers, instructions or
  directives
- %%check runs the run suite and 200 fuzz programs in sim6801 too

* Sat Dec 05 2026 John W. Linville <linville@tuxdriver.com> - 0.2.0-1
- Milestone M2: the runtime rewritten for the 6801 (crtplm.o, libplm.a:
  RT_MUL16, RT_DIV16, RT_COPY, RT_TIME, RT_PARITY) with hooks for sim6801
  (runtime/sim) and a template for the 6801's on-chip serial interface
  (runtime/example), built with mc6801-tools' as01 and ar01 and installed
  in %%{_datadir}/plm01/runtime
- %%check runs the rt suite in sim6801
- BuildRequires mc6801-tools >= 2.3.0 and sim6801 >= 1.0.0, Requires
  mc6801-tools >= 2.3.0, Recommends sim6801
- The documentation's runtime paths are patched to the installed runtime,
  and the PDF manual is rebuilt from the patched Markdown

* Sat Dec 05 2026 John W. Linville <linville@tuxdriver.com> - 0.1.0-1
- First package of plm01, forked from plm09 0.7.0-3 (commit c0b93fad8905)
  for the Motorola MC6801/6803 and Hitachi HD6301/6303: the compiler
  plmc01 (the PL/M-80 front end); the 6801 code generator, runtime and
  targets are still to come
