Name:           plm01
Version:        0.1.0
Release:        1%{?dist}
Summary:        PL/M-80 compiler for the Motorola 6801 (in development)

License:        MIT
URL:            https://github.com/retrotinker/plm01
Source0:        %{url}/archive/v%{version}/%{name}-%{version}.tar.gz

BuildRequires:  gcc
BuildRequires:  make
# for %%check
BuildRequires:  python3
BuildRequires:  groff-base
BuildRequires:  diffutils
Recommends:     %{name}-doc = %{version}-%{release}

%description
plm01 is a compiler for PL/M-80, plmc01, for the Motorola MC6801/6803 and
Hitachi HD6301/6303, forked from plm09 (a PL/M-80 compiler for the 6809).
It is in development: its front end (lexer, parser and semantic checks)
is complete, but its code generator still writes plm09's 6809 assembly,
and the 6801 code generator, runtime libraries and targets are to come.
The PDF manual is in plm01-doc.

%package doc
Summary:        The plmc01 manual, for the PL/M-80 compiler for the Motorola 6801
BuildArch:      noarch

%description doc
The plmc01 manual (PDF): building and installing plm01, the PL/M-80 it
compiles and its semantics, the diagnostics, and the state of the 6801
code generator, runtime and targets.

%prep
%autosetup -p1

%build
%set_build_flags
%make_build WERROR=

%install
%make_install PREFIX=%{_prefix} BINDIR=%{_bindir} MANDIR=%{_mandir} WERROR=

%check
# the suites that run before the 6801 code generator and runtime exist
# (man, lex, parse and err; the others wait for M2 and M3)
make WERROR= test

%files
%license LICENSE
%doc README.md
%{_bindir}/plmc01
%{_mandir}/man1/plmc01.1*

%files doc
%license LICENSE
%doc docs/plmc01.pdf

%changelog
* Sat Dec 05 2026 John W. Linville <linville@tuxdriver.com> - 0.1.0-1
- First package of plm01, forked from plm09 0.7.0-3 (commit c0b93fad8905)
  for the Motorola MC6801/6803 and Hitachi HD6301/6303: the compiler
  plmc01 (the PL/M-80 front end); the 6801 code generator, runtime and
  targets are still to come
