Name:           plm01
Version:        0.1.0
Release:        1%{?dist}
Summary:        PL/M-80 compiler for the Motorola 6809

License:        MIT
URL:            https://github.com/retrotinker/plm01
Source0:        %{url}/archive/v%{version}/%{name}-%{version}.tar.gz
# made by make rpm with tools/rpmdocs.py: the documentation's runtime paths
# (-Lruntime ...) changed to %%{_datadir}/plm01/runtime, where this package
# installs the runtime, and the PDF manual's to plm01-doc's directory
Patch0:         %{name}-%{version}-datadir.patch

BuildRequires:  gcc
BuildRequires:  make
# to rebuild the PDF manuals from the patched Markdown: the TeX packages
# xelatex reads for them (found with xelatex -recorder; pandoc's template
# skips some, such as parskip, when they aren't installed)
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
# as09 and ar09, for the runtime libraries; ld09 and objcopy09 for %%check
# (1.0.1: as09 reports an unknown operation, objcopy09 writes OS-9 editions)
BuildRequires:  bcc09 >= 1.0.1
# for %%check
BuildRequires:  sim6809 >= 1.1.0
BuildRequires:  python3
BuildRequires:  groff-base
# plmc01's output is assembled and linked with bcc09's as09 and ld09, and
# written as S-records, CoCo, FLEX or OS-9 files by its objcopy09
Requires:       bcc09 >= 1.0.1
# runs programs built with the runtime/sim hooks (it was part of this
# package before 0.5.0)
Recommends:     sim6809
Recommends:     %{name}-doc = %{version}-%{release}

%description
plm01 is a compiler for PL/M-80, plmc01, that emits Motorola 6809 assembly
language for bcc09's as09 and ld09, together with the startup code, runtime
libraries and hooks for several targets (the sim6809 simulator, the Tandy
Color Computer, OS-9 and NitrOS-9, FLEX 9 and small 6809 boards).

The sim6809 simulator and srec2flex, formerly part of plm01, are now the
separate sim6809 package.  The PDF manual is in plm01-doc.

%package doc
Summary:        The plmc01 manual, for the PL/M-80 compiler for the Motorola 6809
BuildArch:      noarch

%description doc
The plmc01 manual (PDF): building and installing plm01, the PL/M-80 it
compiles and its semantics, the diagnostics, the hooks and each target
(the sim6809 simulator, the Tandy Color Computer, OS-9 and NitrOS-9, FLEX
9 and small 6809 boards), modules and linking with bcc09's ld09, the
generated code, and the tests.

%prep
%autosetup -p1
# the patch must name the directory %%install puts the runtime in
grep -q -- '%{_datadir}/plm01/runtime/sim' docs/man/plmc01.1

%build
%set_build_flags
%make_build WERROR=
# the PDF manuals, from the patched Markdown
make -B docs

%install
%make_install PREFIX=%{_prefix} BINDIR=%{_bindir} MANDIR=%{_mandir} DATADIR=%{_datadir} WERROR=

%check
# the suites that need nothing beyond bcc09, sim6809, python3 and groff
make WERROR= rt-test man-test lex-test parse-test err-test run-test obj-test fuzz-test

%files
%license LICENSE
%doc README.md contrib
%{_bindir}/plmc01
%{_mandir}/man1/plmc01.1*
%{_datadir}/%{name}/

%files doc
%license LICENSE
%doc docs/plmc01.pdf

%changelog
* Sat Dec 05 2026 John W. Linville <linville@tuxdriver.com> - 0.1.0-1
- First package of plm01, forked from plm09 0.7.0-3 (commit c0b93fad8905)
  for the Motorola MC6801/6803 and Hitachi HD6301/6303: the compiler
  plmc01 (the PL/M-80 front end); the 6801 code generator, runtime and
  targets are still to come
