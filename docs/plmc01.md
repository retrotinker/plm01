---
title: "plmc01"
subtitle: "A PL/M-80 compiler for the Motorola 6801 and Hitachi 6301 (in development) -- user manual"
author: "plm01 project"
date: "December 2026"
toc: true
toc-depth: 2
numbersections: true
geometry: margin=2.5cm
fontsize: 10pt
colorlinks: true
---

# Introduction

`plmc01` compiles programs written in a subset of PL/M-80, Intel's systems
programming language of the late 1970s, for the Motorola MC6801/6803 and
the Hitachi HD6301/6303. plm01 is a fork of
[plm09](https://github.com/retrotinker/plm09), a PL/M-80 compiler for the
6809, made from plm09 0.7.0-3 (commit `c0b93fad8905`), and it is **in
development**: this manual describes version 0.8.1, the end of milestone
**M8, the Epson HX-20**.

**What works at M8.** The front end, carried over from plm09: the lexer
(with `$INCLUDE`), the parser (with LITERALLY substitution) and the
semantic checks (declarations, types, PL/M-80's typing rules, procedures,
recursion, labels, structures, BASED variables, AT, INITIAL and DATA). It
accepts the whole language described in [The language], and reports every
error described in [Diagnostics]. `--tokens` and `--ast` show how a program
was read. The **runtime for the 6801** (M2): the start-up code, the
runtime routines (16-bit multiply and divide, copy, TIME's delay, PARITY)
and the hooks for the sim6801 simulator (see [Hooks, runtime and
modules]). And the **6801 code generator** (M3): plmc01 writes MC6801
assembly for as01, an object that ld01 links with the runtime, for every
expression and statement of the language and for ordinary (static)
procedures, EXTERNAL and PUBLIC ones included (see [Generated code]); and
(M4) REENTRANT procedures, with their frames on the 6801's stack,
INTERRUPT procedures on the 6801's own interrupts and vectors, `--vectors`
for programs that start from reset (with an ld01 script that places the
vector table), and programs of several modules. The `run` and `obj`
suites' programs and the `fuzz` suite's random programs run in sim6801
with the results plm09 gives on the 6809. And (M5) the first machines:
the **Tandy MC-10** with its 16K RAM pack and the **Matra & Hachette
Alice**, under their Micro Color BASIC, with cassette files written by
objcopy01 (see [Running on an MC-10 or Alice]). And (M6) `--cpu 6303`,
code that uses the **Hitachi HD6301/6303's own instructions** (`XGDX`,
`AIM`, `OIM`, `EIM`, `TIM`) for programs that only run on one (see
[HD6301/6303 code]). And (M7) the **Psion Organiser II XP**, whose
programs plmob3 makes OPL procedures of, OB3 files that the Comms Link
loads (see [Running on a Psion Organiser II XP]). And (M8) the **Epson
HX-20**, whose programs plmhx20 makes cassette recordings of, WAV files
that its BASIC's `LOADM` loads from the external cassette interface (see
[Running on an Epson HX-20]).

**What doesn't yet.** Code generation "B":

| Milestone | Contents |
|---|---|
| M1 (done) | the skeleton: the fork, renamed plmc01/plm01; the 6809-only parts removed; build, tests, CI, RPM and documentation for plm01 |
| M2 (done) | the runtime (start-up code, 16-bit multiply and divide, copy, TIME, PARITY) rewritten for the 6801, the sim6801 hooks, and the `rt` suite on sim6801 |
| M3 (done) | expressions and statements on the 6801 (code generation "A": the hardware stack, with the stack depth tracked at compile time and data reached through `TSX`), and the `run` (without REENTRANT) and `fuzz` suites |
| M4 (done) | procedures, REENTRANT stack frames, programs of several modules (`obj` suite), INTERRUPT procedures with the 6801's vector table and `--vectors` |
| M5 (done) | the TRS-80 MC-10 (with the 16K RAM pack) and the Matra Alice: hooks on the ROM's routines and RAM vectors, `.c10` cassette files written by objcopy01, a stand-in ROM in sim6801 (`mc10` suite), screen tests under XRoar (`xroar-mc10`, `xroar-alice`) |
| M6 (done) | `--cpu 6303`: code generation for the HD6301/6303, with `XGDX`, `AIM`, `OIM`, `EIM` and `TIM`; the `run6303`, `obj6303` and `fuzz6303` suites in `sim6801 -c 6303` |
| M7 (done) | the Psion Organiser II XP: hooks on the operating system's services and RAM vectors, plmob3 (OB3 files for the Comms Link, OPK datapak images: an OPL procedure that relocates and runs the program), a stand-in operating system in sim6801 (`psion` suite), tests on the real ROM under MAME (`mame-psionxp`) |
| M8 (done) | the Epson HX-20: hooks on the operating system's jump table and RAM vectors, a stack of the program's own, plmhx20 (cassette recordings, WAV files, as the monitor's W command records them, for BASIC's `LOADM`), a stand-in ROM in sim6801 and an independent decoder of the recordings (`hx20` suite) |
| later | code generation "B": a pool of temporaries, as an optimization |

Programs are assembled, linked and converted with
[mc6801-tools](https://github.com/retrotinker/mc6801-tools) (as01, with
`-c 6301` for the HD6301's instructions, ld01, ar01 and objcopy01), and the
tests run them in [sim6801](https://github.com/retrotinker/mc6801-tools/tree/master/sim6801) (part of mc6801-tools since 2.5.0),
whose `--io` I/O block is the one plm09's tests use in sim6809. As in plm09,
all I/O goes through a small **hooks library** chosen at link time, so
the compiler's output doesn't depend on the machine; there are hooks for
sim6801, for the MC-10 and the Alice, for the Psion Organiser II XP, for
the Epson HX-20, and a template for a board of your own (on the 6801's
serial interface).

**What was removed from plm09, and why.** The 6801 has no OS-9 and none of
the 6809's position-independent addressing (`,PCR`, `LBSR`, U as a data
pointer), so `--os9` and `--memory` and the OS-9 start-up code and hooks
went, with their tests. The CoCo, FLEX, Simon6809, 6809 Microprocessor
Kit and Grant Searle SBC targets are 6809 machines, so their hooks, test
suites and tools went too. plm09's sim and example hooks, start-up code
and runtime routines were rewritten for the 6801 in M2, and its code
generator in M3, and its ld09 script for `--vectors` programs,
`vectors.ld`, became an ld01 script in M4.

**Main features of the language**

* BYTE (8-bit) and ADDRESS (16-bit) unsigned variables, arrays and
  structures, with PL/M-80's rules for mixing the two types, and the
  built-ins `LENGTH`, `LAST`, `SIZE`, `HIGH`, `LOW`, `DOUBLE`, `SHL`,
  `SHR`, `ROL` and `ROR`.
* All PL/M arithmetic, logical and relational operators, with PL/M precedence.
* `LITERALLY` macros, scoped like other declarations.
* Pointers: `BASED` variables and the address-of (dot) operator `.X`.
* `INITIAL` and `DATA` initializations, including strings of any length up to
  255 characters, and `(*)` dimensions.
* `IF`/`THEN`/`ELSE`, `DO` blocks with their own declarations, `DO WHILE`
  and iterative `DO I = ... TO ... BY ...` loops, `DO CASE`, labels and
  `GOTO`, `HALT`.
* Procedures: typed and untyped, with parameters, nested inside each other,
  REENTRANT and INTERRUPT procedures, and `EXTERNAL` and `PUBLIC`
  procedures for assembly code and programs of several modules.
* Error messages that give the file, line and column. Every unsupported PL/M
  feature is rejected with a clear message rather than misread.

# Building

`plmc01` is plain C11. From the top of the plm01 tree:

```
make            # builds build/plmc01, build/plmob3, build/plmhx20 and
                # the runtime libraries
make test       # runs the rt, man, lex, parse, err, run, obj, mc10,
                # xroar-mc10, xroar-alice, psion, mame-psionxp, hx20,
                # fuzz, run6303, obj6303 and fuzz6303 suites
make install    # copies plmc01, plmob3 and plmhx20 to BINDIR, their man
                # pages to MANDIR/man1 and the runtime to
                # DATADIR/plm01/runtime
```

`make` compiles plmc01, plmob3 (the Psion Organiser II's OB3 maker,
see [Running on a Psion Organiser II XP]) and plmhx20 (the Epson HX-20's
cassette recorder, see [Running on an Epson HX-20]), with `-std=c11 -Wall -Wextra
-Werror` (`WERROR=` drops `-Werror`), and assembles the runtime libraries in place (see [Hooks,
runtime and modules]) with as01 and ar01 from
[mc6801-tools](https://github.com/retrotinker/mc6801-tools) 2.3.0 or
later (`AS01=` and `AR01=` name others). The `rt`, `run`, `obj`, `mc10`,
`psion`, `hx20` and `fuzz` suites of `make test` (and the 6303 ones) assemble and
link with as01, ld01 and objcopy01 and run programs in
[sim6801](https://github.com/retrotinker/mc6801-tools/tree/master/sim6801) 1.0.0 or later (mc6801-tools' `sim6801` package), found
on PATH or given by `LD01=`, `OBJCOPY01=` and `SIM6801=`; `xroar-mc10`
and `xroar-alice` also run them under XRoar with the machines' ROMs, and
`mame-psionxp` under MAME with the Psion's ROM, and they skip themselves
without; the other suites need only plmc01, plmob3, plmhx20, python3
and groff (see [Testing]).

`BINDIR` defaults to `$(PREFIX)/bin`, and `PREFIX` to `/usr/local`; for
example `make install BINDIR=~/bin`. `DESTDIR` is put in front for staged
installs. The man pages `plmc01(1)`, `plmob3(1)` and `plmhx20(1)` (from
`docs/man/`)
go to `MANDIR/man1`, `MANDIR` defaulting to `$(PREFIX)/share/man`, so
`man plmc01` summarizes the options.

<!-- installed-paths
The runtime and hooks files are installed in `@RUNTIME@`, and the commands
in this manual use that directory.
-->
<!-- source-paths -->
The runtime and hooks files go to `DATADIR/plm01/runtime` (`DATADIR`
defaults to `$(PREFIX)/share`): with an installed plm01, write
`-L/usr/local/share/plm01/runtime -L/usr/local/share/plm01/runtime/sim`
wherever this manual has `-Lruntime -Lruntime/sim`.
<!-- /source-paths -->

`make rpm` builds Fedora RPMs from `plm01.spec` (from the release tag
`v$(VERSION)`, or the committed tree before the version is tagged, into
`build/rpm`): `plm01` with plmc01, plmob3, plmhx20, their man pages and
the runtime, in
`/usr/share/plm01/runtime` (its documentation is patched to use that
directory in its commands), and the noarch `plm01-doc` with this manual
as a PDF (`/usr/share/doc/plm01-doc/plmc01.pdf`). `plmc01 --version`
prints the version:

```
$ build/plmc01 --version
plmc01 (plm01) 0.8.1
```

A first program:

```
SUM: DO;
PUTDEC: PROCEDURE (N) EXTERNAL; DECLARE N ADDRESS; END PUTDEC;
DECLARE I BYTE, TOTAL ADDRESS;
TOTAL = 0;
I = 1;
DO WHILE I <= 10;
    TOTAL = TOTAL + I;
    I = I + 1;
END;
CALL PUTDEC(TOTAL);
END SUM;
```

plmc01 compiles it to 6801 assembly (see [Generated code]), as01 makes
an object of that, ld01 links it with the start-up code, the runtime and
the hooks for sim6801 (see [How a program is linked]), objcopy01 writes
S-records, and sim6801 runs them:

<!-- installed-paths
```
$ plmc01 -o sum.s sum.plm
$ as01 -o sum.o sum.s
$ ld01 -T0x0100 -L@RUNTIME@ -L@RUNTIME@/sim -o sum.aout -Cplm sum.o -lhooks -lplm
$ objcopy01 -O srec sum.aout sum.s19
$ sim6801 --io 0xFF00 sum.s19
55
```
-->
<!-- source-paths -->
```
$ build/plmc01 -o sum.s sum.plm
$ as01 -o sum.o sum.s
$ ld01 -T0x0100 -Lruntime -Lruntime/sim -o sum.aout -Cplm sum.o -lhooks -lplm
$ objcopy01 -O srec sum.aout sum.s19
$ sim6801 --io 0xFF00 sum.s19
55
```
<!-- /source-paths -->

`make run F=sum.plm` does all that in the source tree and prints the
output. `contrib/` has examples with a Makefile for an installed plm01
(`make -C contrib`, `make -C contrib TARGET=mc10` for MC-10 cassette
files, `make -C contrib TARGET=psion` for Psion OB3 files, `make -C
contrib TARGET=hx20` for HX-20 cassette recordings, and `make -C
contrib/obj` for a program of two modules).

# Command-line usage

```
plmc01 [options] file.plm
```

| Option | Meaning |
|---|---|
| `-o FILE` | Write the assembly to *FILE*. The default is standard output. It is MC6801 code, as01 source of an object module for ld01 (see [Generated code]). |
| `-I DIR` | Also look for `$INCLUDE` files in *DIR*, after the including file's directory. May be given more than once; the directories are searched in order. See [INCLUDE]. |
| `--cpu CPU` | The processor: `6801` or `6803` (the default) for MC6801 code, which runs on every 6801 and HD6301; `6301` or `6303` for code that uses the HD6301/6303's own instructions too, and so runs only on those (see [HD6301/6303 code]). Any other *CPU* is a usage error. |
| `--vectors` | Also emit the vector table, `$FFF0`--`$FFFF`, with the reset vector and the entries of any INTERRUPT procedures, for programs that run from ROM or straight from reset; link it with the ld01 script `vectors.ld` from the runtime directory, which places the table (see [The vector table]). Only for the main module. |
| `--tokens` | Print the token stream and stop. See [Inspecting the compiler's view]. |
| `--ast` | Print the syntax tree and stop. |
| `-h`, `--help` | Print a usage summary and exit. |
| `--version` | Print `plmc01 (plm01) ` and the version, and exit. |

The load address is not a compiler option: the linker will give it. plm09's
`--os9` and `--memory` are gone (see [Introduction]), as are the options
plm09 0.7.0 had already removed (`--org`, `--obj`, `--name`, `--stack`):
plmc01 treats them as unknown options.

**Exit status**

| Status | Meaning |
|---|---|
| 0 | Success. Any warnings are still printed. |
| 1 | Compilation error, or a file couldn't be read or written. If `-o` was given and writing failed, or an error was found while the output was being written, the partial output file is removed. |
| 2 | Bad usage, for example no input file, an unknown option, or an unknown processor: `plmc01: unknown processor '6809' for --cpu (6801, 6803, 6301 or 6303)`. |

# The language

plmc01 accepts a **subset** of PL/M-80. Anything outside the subset is
rejected with an error (see [Unsupported features]), so a program that
compiles means what PL/M-80 says it means.

This chapter describes the front end, which is complete since M1. Where it
mentions what a construct becomes on the machine (registers, the stack,
the start-up code), it describes the 6801 code generator of M3 and M4.

## Lexical rules

* **Case:** case doesn't matter. `Total`, `TOTAL` and `total` are the same name, and keywords may be written in any case.
* **The `$` character:** ignored inside names and numbers, so you can use it as a separator: `MAX$COUNT`, `1$000`, `0FF$FFH`.
* **Names:** start with a letter and continue with letters, digits and `$`.
  The underscore is **not** allowed (as in PL/M-80). This is what keeps
  compiler-generated labels from ever colliding with your names.
* **Comments:** `/* ... */`. They may span several lines but don't nest.
* **Control lines:** a line with `$` in column 1 holds compiler controls;
  only `$INCLUDE(file)` has an effect, and the others are ignored with a
  warning. See [INCLUDE].
* **Numbers:** must start with a digit and fit in 16 bits (0 to 65535). An
  optional suffix gives the base:

  | Suffix | Base | Example | Value |
  |---|---|---|---|
  | none or `D` | decimal | `255`, `255D` | 255 |
  | `H` | hexadecimal | `0FFH` | 255 |
  | `O` or `Q` | octal | `377Q` | 255 |
  | `B` | binary | `1111$1111B` | 255 |

  A hexadecimal number has to start with a digit, so write `0FFH`, not `FFH`
  (`FFH` is a name).
* **Strings:** a one-character string such as `'A'` is a BYTE constant (65).
  A two-character string such as `'AB'` is an ADDRESS constant
  (`'A'`$\times$ 256 + `'B'`). Write a quote character as `''`, as in `''''`.
  A longer string, up to 255 characters, can't be a number. As in PL/M-80
  it can be used in three places:
  * an `INITIAL` or `DATA` list, as in `DECLARE MSG (*) BYTE DATA ('HELLO')`
  * a constant list, `.('HELLO', 0)`, which gives its address
  * the text of a `LITERALLY`

  Used as a value anywhere else, it is an error.
* **Reserved words:** all PL/M-80 reserved words, including ones for features
  plmc01 doesn't implement, so they can't be used as names: `ADDRESS AND AT BASED
  BY BYTE CALL CASE DATA DECLARE DISABLE DO ELSE ENABLE END EOF EXTERNAL GO
  GOTO HALT IF INITIAL INTERRUPT LABEL LITERALLY MINUS MOD NOT OR PLUS
  PROCEDURE PUBLIC REENTRANT RETURN STRUCTURE THEN TO WHILE XOR`.

## Program structure

A program is one labeled block:

```
NAME: DO;
    declarations
    statements
END NAME;
```

The name after `END` is optional, but if present it must match. The block may
optionally be followed by the keyword `EOF`. Within any block, **all
declarations must come before the first statement.**

## INCLUDE

A line with `$` in its first column is a *control line*, as in Intel's
compiler. The one control plmc01 implements is `INCLUDE` (abbreviated `IC`,
in either case), which reads another file in place of the line:

```
UTIL: DO;
$INCLUDE(:F1:HOOKS.PLM)
DECLARE I BYTE;
    ...
END UTIL;
```

* **Where the text goes:** the file's text is compiled as if it stood
  where the control line is, so it must fit there: declarations among the
  declarations, statements among the statements. An INCLUDE file may
  itself contain INCLUDE lines, up to 16 deep.
* **Finding the file:** the name is looked for first in the directory of
  the file that contains the control line, then in each `-I` directory in
  order. Each place is tried with the name as written, then in lower case,
  so the upper-case names of ISIS sources find lower-case files. An ISIS
  drive prefix (`:F0:` to `:F9:`) is dropped, and an absolute path is used
  as it is.
* **The line:** INCLUDE must be the last control on its line, and the file
  name is everything between the parentheses, without surrounding blanks.
* **Diagnostics** in an INCLUDE file name that file and its own line
  numbers, and so do the source comments in the generated assembly
  (`; inc/defs.plm:3: RETURN N + N;`).
* **Other controls** (`$NOLIST`, `$TITLE('...')`, `$PAGEWIDTH(120)`,
  `$OPTIMIZE`, and the rest) concern Intel's listing and object files. plmc01
  ignores each one, with any parenthesized argument, and warns:
  `warning: control NOLIST ignored (only INCLUDE has an effect)`. Several
  may share a line, also before an INCLUDE (`$NOLIST INCLUDE(DEFS.PLM)`).

## Declarations

```
DECLARE COUNT BYTE;
DECLARE (X, Y, Z) ADDRESS;
DECLARE FLAG BYTE, LIMIT ADDRESS, (LO, HI) BYTE;
```

* **Types:** `BYTE` is an unsigned 8-bit value (0 to 255) and `ADDRESS` an
  unsigned 16-bit value (0 to 65535).
* **Order and scope:** names must be declared before they are used. A name
  declared in an inner block or procedure hides the same name from an outer
  one. Declaring a name twice in the same block is an error.
* **Initial values:** a variable has no initial value unless it is declared
  with `INITIAL` or `DATA` (see [INITIAL and DATA]). Otherwise it starts with
  whatever is in memory.

## LITERALLY

```
DECLARE TRUE LITERALLY '0FFH', FALSE LITERALLY '0';
DECLARE BUFFER$SIZE LITERALLY '32';
DECLARE DCL LITERALLY 'DECLARE', PROC LITERALLY 'PROCEDURE';

DCL PRINT$BUFFER(BUFFER$SIZE) BYTE;
```

`DECLARE name LITERALLY 'text'` defines a parameterless macro. Every later
occurrence of *name* is replaced by the tokens of *text*, before parsing, so a
literal can stand for anything:

* a constant (`TRUE`, `BUFFER$SIZE`), including where only a number is
  allowed, such as an array dimension
* a keyword (`DCL`, `PROC`)
* part of an expression
* a whole statement (`INCR LITERALLY 'N = N + 1'`, then `INCR;`)

The rules:

* **Text:** up to 255 characters. Write a quote inside it as `''`, so
  `QUOTE LITERALLY '''A'''` stands for `'A'`.
* **Nesting:** a literal's text may use other literals, which are expanded in
  turn. A literal that expands to itself is reported as
  `literal X expands recursively`.
* **Scope:** literals follow block scope like any other declaration.
  * A literal declared in a procedure or a `DO` block is visible only there,
    from its declaration on.
  * An inner block can declare its own literal, or a variable or procedure,
    with the same name, which hides the outer literal until that block's
    `END`.
  * Declaring the same name twice in one block is an error.
* **Names being defined are not expanded:** declared names, procedure names,
  parameters, labels and the name after `END`.
* **Textual substitution:** the text is substituted *as text*, so precedence
  can surprise you. After `DECLARE TWO LITERALLY '1 + 1'`, the expression
  `TWO * 3` means `1 + 1 * 3`, which is 4. Put parentheses in the literal
  (`'(1 + 1)'`) when it is an expression.
* **Form:** a LITERALLY can't be factored (`DECLARE (A, B) LITERALLY ...`) or
  have a dimension, but it can be mixed with other items in one `DECLARE`.
* **Seeing the result:** `--ast` shows the program *after* substitution,
  which is the easiest way to check what a literal turned into.

## Arrays

```
DECLARE BUF(80) BYTE;
DECLARE (XS, YS)(10) ADDRESS;
DECLARE COUNT BYTE, TABLE(16) ADDRESS;
```

* **Declaring:** a dimension in parentheses makes an array. `BUF(80)` has the
  80 elements `BUF(0)` to `BUF(79)`. The dimension must be a number from 1
  to 65535, and the array must fit in 64 KB.
* **Element type:** the elements are BYTE or ADDRESS, and an element behaves
  exactly like a variable of that type in expressions and conversions.
* **Using an element:** `BUF(I)` is an element wherever a variable can
  appear: in expressions and as an assignment target, including multiple
  assignment (`BUF(I), BUF(J), N = 0;`).
* **Subscripts:** any expression, BYTE or ADDRESS. A BYTE subscript is
  zero-extended. **Subscripts are not checked:** as in PL/M-80, `BUF(80)`
  silently reads or writes the memory after the array.
* **Unsubscripted name:** a plain `BUF` means `BUF(0)`.
* **Not allowed:** arrays can't be parameters, and procedures can't return
  them. Pass an element (its value), or keep the array global, or in an
  outer procedure that the procedure can see.
* **Built-ins:** three PL/M-80 functions describe a variable, as constants
  worked out by the compiler:
  * `LENGTH(A)`: the number of elements
  * `LAST(A)`: the highest subscript, `LENGTH(A) - 1`
  * `SIZE(X)`: the number of bytes

  `LENGTH` and `LAST` are **BYTE** when the value is 255 or less and ADDRESS
  otherwise, as in PL/M-80. Arithmetic with them follows the BYTE rules: if
  `LENGTH(B)` is 10, then `LENGTH(B) + 250` wraps to 4. `SIZE` is always an
  ADDRESS.

  For a scalar, `LENGTH` and `LAST` give 1 and 0. The built-ins are only
  used when you haven't declared a procedure or variable with the same name
  yourself. They also accept structure references; see [Structures].

```
I = 0;
DO WHILE I < LENGTH(BUF);
    BUF(I) = ' ';
    I = I + 1;
END;
```

## INITIAL and DATA

```
DECLARE THRESHOLD BYTE INITIAL (48);
DECLARE (COUNTER, LIMIT, INCR) ADDRESS INITIAL (0, 1024, 2);
DECLARE GREETING (*) BYTE INITIAL ('HELLO, WORLD', 0);
DECLARE DAYS (*) BYTE DATA (31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31);
DECLARE MESSAGES (*) ADDRESS INITIAL (.GREETING, .('BYE', 0));
```

An `INITIAL (...)` or `DATA (...)` list after the type gives a declaration
initial values (PL/M-80 manual 6.2.9).

**Values.** The list fills the declaration's **scalars in storage order**:

* array elements from 0 up
* a structure's members in order, including member arrays, and each
  structure of an array of structures in turn
* across all the names of a factored declaration: `INITIAL (0, 1024, 2)`
  above sets COUNTER, LIMIT and INCR

Each value is one of these:

| Value | Fills |
|---|---|
| a number, as in `48`, `0FFH` or `'A'` | one scalar; a BYTE needs 0 to 255 |
| a string, `'HELLO'` | one character per BYTE, two per ADDRESS (`'ABC'` fills two ADDRESS scalars with `'AB'` and `'C'`) |
| a location reference plus or minus numbers, as in `.BUF`, `.TABLE(2) - 2`, `.('TEXT', 0)` or `.PROC` | one ADDRESS scalar with that address. Subscripts must be constants, the variable must be declared earlier and not BASED |

**Length of the list.** The list may be shorter than the declaration, and
the remaining scalars are then left uninitialized. It may not be longer.

**Implicit dimensions.** `(*)` in place of a dimension makes the array
exactly as long as its list. `FAREWELL (*) BYTE INITIAL ('GOODBYE, NOW')` has
12 elements, and `LENGTH(FAREWELL)` is 12. `(*)` can't be used in a factored
declaration, for an array of structures, or for a member.

**INITIAL or DATA:**

* **`INITIAL`** gives a variable its value when the program is **loaded**.
  The program can change it afterwards; it isn't reset on a restart.
  `INITIAL` is allowed only at the **outer level** of the program (in a
  program of several modules, of each module).
* **`DATA`** stores the values **with the program code**, so they could be
  in ROM. A DATA variable is a constant table, and the compiler rejects
  assignments to it. `DATA` is allowed at any level, including inside
  procedures.
* **Not allowed:** a BASED variable or a parameter can't be initialized.

## Structures

```
DECLARE AIRPLANE (20) STRUCTURE (SPEED BYTE, ALTITUDE ADDRESS);
DECLARE PAYROLL (100) STRUCTURE (
    LAST$NAME (15) BYTE,
    FIRST$NAME (15) BYTE,
    DOLLARS ADDRESS);

AIRPLANE(17).ALTITUDE = 9000;
PAYROLL(N).FIRST$NAME(K) = 'A';
```

A **structure** groups members of different types under one name.
`STRUCTURE (member, ...)` is a type, written where `BYTE` or `ADDRESS` would
be, so it can be combined with the other parts of a declaration:

* **Forms:**
  * a single structure: `DECLARE POINT STRUCTURE (X BYTE, Y BYTE);`
  * an array of structures: `DECLARE AIRPLANE (20) STRUCTURE (...)`
  * factored: `DECLARE (A, B) STRUCTURE (...)`, which gives both the same
    members
  * BASED: `DECLARE ITEM BASED P STRUCTURE (...)`
* **Members:** each is `name [(dimension)] BYTE` or `ADDRESS`.
  * A member can be an array.
  * A member can't be factored, BASED, or itself a structure; structures
    don't nest.
  * Member names belong to their structure, so different structures can use
    the same names, and a member name never clashes with a variable.
* **Layout:** the members are stored one after another in the order
  written, so `SIZE` of a structure is the sum of its members' sizes. An
  array of structures stores whole structures one after another.

**References.** A member is referenced as `X.M`, `X(i).M`, `X.M(j)` or
`X(i).M(j)`. Each subscript can be any expression, and each is
**unchecked**, as for arrays. A member reference can be used anywhere a
variable can: in expressions, as an assignment target, and with `.`. An
unsubscripted member array (`POINT.COORD`) means its element 0.

A whole structure (`POINT`, or `AIRPLANE(3)`) is not a value. It can only be
used in these places:

| Reference | Meaning |
|---|---|
| `.POINT`, `.AIRPLANE(3)`, `.AIRPLANE` | the address of the structure (of element 0 for an array) |
| `.PAYROLL(5).FIRST$NAME` | the address of a member array |
| `LENGTH(AIRPLANE)`, `LAST(AIRPLANE)` | the number of structures in an array of structures, and the last subscript |
| `SIZE(POINT)`, `SIZE(AIRPLANE)`, `SIZE(AIRPLANE(3))` | bytes in a structure, the whole array, or one element |
| `LENGTH(PAYROLL(5).FIRST$NAME)`, `SIZE(...)` | a member array's length and size |

**The built-in shorthand.** A member of an *array* of structures normally
needs the array's subscript (`AIRPLANE.SPEED` is an error). The built-ins
are the exception, because every element's member array has the same size:
`LENGTH(PAYROLL.FIRST$NAME)` is 15.

**Pointers.** Structures combine naturally with BASED variables and the dot
operator. For example, a procedure can take a structure's address and look
at it through a BASED structure:

```
TOTAL: PROCEDURE (Q) ADDRESS;
    DECLARE Q ADDRESS, R BASED Q STRUCTURE (KEY BYTE, INFO (3) ADDRESS);
    ...  R.INFO(K) ...
END TOTAL;

X = TOTAL(.RECORD);
```

A linked list can be built in an array of structures with an ADDRESS member
holding `.NODE(i)`, and walked with a BASED structure.

**Not allowed:** structures can't be parameters, values, or iterative DO
indexes. Pass `.X` and use a BASED structure instead.

## BASED variables and the dot operator

```
DECLARE (NORTH$ERROR, EAST$ERROR) BYTE;
DECLARE ERROR$POINTER ADDRESS;
DECLARE ERROR BASED ERROR$POINTER BYTE;

ERROR$POINTER = .NORTH$ERROR;
ERROR = 0;                          /* clears NORTH$ERROR */
```

A **BASED variable** has no storage of its own. Each reference to it uses
the memory whose address is, *at that moment*, in its **base**.

* **Declaring:** `BASED base` must come right after the variable's name:
  * `DECLARE ITEM BASED PTR BYTE;`
  * `DECLARE (A BASED P, B BASED Q) ADDRESS;`
  * `DECLARE (LIST BASED LP) (100) ADDRESS;` (the parentheses are
    optional)
* **The base:** an ADDRESS scalar declared earlier. It can't be an array,
  an element, or itself BASED. Parameters and locals make good bases.
* **Arrays:** a BASED array's element `A(i)` is at `base + i` (BYTE) or
  `base + 2*i` (ADDRESS), and `A` alone means `A(0)`. As with ordinary
  arrays nothing is range-checked, so `DECLARE (BUF BASED P) (1) BYTE` can
  index any amount of memory.
* **Not allowed:** a BASED variable can't be a parameter or the index of an
  iterative DO.

The **dot operator** gives an ADDRESS value:

| Form | Value |
|---|---|
| `.X` | the address of variable `X` (of element 0 if `X` is an array) |
| `.A(i)` | the address of element `A(i)` |
| `.B` for a BASED `B` | the current value of its base (plus the offset for `.B(i)`) |
| `.P` | the entry address of procedure `P`. `P` must be declared at the outer level, and is written without arguments |
| `.(constants)` | the address of the listed bytes, stored with the program: numbers from 0 to 255 and strings of any length up to 255, as in `.('HELLO', 13, 0)` |

Together they give PL/M its pointers: pass `.BUF` to a procedure whose
parameter is the base of a BASED array, walk a string by adding 1 to a
base, or keep tables of addresses. The 6801, like the 6809, stores ADDRESS
values high byte first, so a BYTE BASED on an ADDRESS variable sees its
high byte.

## AT

```
DECLARE BUFFER (3) BYTE;
DECLARE (CHAR$A, CHAR$B, CHAR$C) BYTE AT (.BUFFER);
DECLARE STATUS BYTE AT (0FF00H);
```

`AT (address)` places a variable at an address of your choosing instead of
giving it storage of its own (PL/M-80 manual 6.2.8).

* **Placement:** the first name of the declaration is at the address, and
  any others follow it in order, so `CHAR$A`, `CHAR$B` and `CHAR$C` above
  are `BUFFER(0)`, `BUFFER(1)` and `BUFFER(2)`. `AT` goes after the type
  and before any `INITIAL`.
* **The address** is a restricted expression, as for `INITIAL`:
  * a number, as in `AT (0FF00H)`: the variable is at that fixed address,
    for example a memory-mapped I/O register. Plus or minus numbers is
    allowed.
  * the location of a variable declared earlier, plus or minus numbers:
    `AT (.BUFFER)`, `AT (.TABLE(3) - 2)`, `AT (.REC.VAL(1) + 1)`. The new
    variable is an **alias**: it shares that variable's storage, wherever
    that is. Subscripts must be constants.
* **Byte order:** the 6801 is big-endian, so `DECLARE ITEM BYTE AT
  (.DATUM)`, where `DATUM` is an ADDRESS, is the *high-order* byte of
  `DATUM` (on the 8080 it would be the low-order byte). Use
  `AT (.DATUM + 1)` for the low-order byte.
* **Any type:** scalars, arrays and structures can be declared `AT`, in
  procedures as well as in the main program.
* **With INITIAL:** the values are stored at the address.
  * For an alias they are part of the load image: they become part of the
    storage they land in (`FCB`/`FDB` in place of `RMB`), and may run on
    into the variables declared after it; a later alias's values replace
    earlier ones.
  * For a number, the main program copies them there at start-up, from a
    copy kept with the code, before its first statement. So INITIAL AT a
    number must be in the main module (the one with statements).
* **Not allowed:** `AT` with `BASED`, with `DATA`, for a parameter, or
  with the address of a procedure, of a constant list or of a BASED
  variable.

## Procedures

```
NAME: PROCEDURE [(PARAM, ...)] [BYTE | ADDRESS] [EXTERNAL | REENTRANT]
                [INTERRUPT n];
    declarations
    statements
END [NAME];
```

* **Parameters:** each one must be declared, with its type, in the
  procedure's own declarations.
* **Typed and untyped:**
  * A typed procedure (`BYTE` or `ADDRESS`) returns a value with
    `RETURN expression;` and is used inside expressions.
  * An untyped procedure is invoked with `CALL` and may use a bare `RETURN;`.
  * Using one kind where the other is expected is an error.
* **No arguments:** a typed procedure with no parameters is called just by
  writing its name: `X = NEXTCHAR;`.
* **Nesting:** procedures may be nested. An inner procedure can use the
  parameters and variables of the procedures around it, and of the program.
* **Argument conversion:** arguments are converted to the parameter's
  declared type, and `RETURN` values to the procedure's type. See
  [Types and conversions](#conversions).
* **Reaching `END`:** an untyped procedure just returns. A typed procedure
  that might reach its `END` without a `RETURN` gets a warning, and the value
  it returns is then undefined.
* **Static storage:** as in classic PL/M-80, the parameters and local
  variables of an ordinary procedure live at fixed memory locations, not on
  the stack. Such a procedure must not call itself, directly or through
  other procedures, unless it is `REENTRANT`. plmc01 reports both cases:

  ```
  error: procedure A is recursive (A -> B -> A) but not REENTRANT
  ```

### REENTRANT procedures

```
SUM$ARRAY: PROCEDURE (PTR, N) BYTE REENTRANT;
    DECLARE PTR ADDRESS,
        ARRAY BASED PTR (1) BYTE,
        N BYTE;
    IF N=0 THEN RETURN ARRAY(0);
    ELSE RETURN ARRAY(N) + SUM$ARRAY(PTR, N-1);
END SUM$ARRAY;
```

A `REENTRANT` procedure keeps its parameters and variables on the stack, so
every activation has its own (PL/M-80 manual 8.1.7). It may call itself,
directly or through other procedures, and it may be called from an
interrupt procedure while it is running.

* **Calling ahead:** inside a REENTRANT procedure, a REENTRANT procedure may
  be called (or have its address taken) before it is declared. That allows
  indirect recursion: `IS$EVEN` can call `IS$ODD`, declared after it, which
  calls `IS$EVEN`. Anywhere else, names must be declared first.
* **Cycles:** every procedure on a cycle of calls must be REENTRANT.
* **What is on the stack:** the parameters, and the variables declared in
  the procedure and in its `DO` blocks, including arrays and structures.
  Exceptions: `DATA` (read-only, kept with the code), and variables `AT` a
  number or `AT` a variable that is not on the stack.
* **Rules:**
  * only at the outer level of the main program;
  * no procedure declarations inside it;
  * not `EXTERNAL`;
  * its variables take at most 32767 bytes.
* **Stack use:** each activation needs its variables, its arguments and
  2 bytes (the return address), plus room for intermediate results. Deep
  recursion needs a big enough stack. Variables near the stack pointer
  (within 255 bytes of it, counting what the current statement has
  pushed) are reached in one instruction after `TSX`; those further into
  a big frame cost an address computation each time (see [Generated
  code]), so declare the scalars before big arrays.
* **Pointers:** `.X` of a variable on the stack is its address in the
  current activation, valid until the procedure returns.

### INTERRUPT procedures, ENABLE and DISABLE

```
DECLARE TCSR BYTE AT (08H), OCR ADDRESS AT (0BH);
TICK: PROCEDURE INTERRUPT 2;        /* the timer's output compare */
    DECLARE ACK BYTE;
    ACK = TCSR;                     /* acknowledge: read TCSR, */
    OCR = OCR + 1000;               /* then write OCR */
    TICKS = TICKS + 1;
END TICK;
```

`INTERRUPT n` makes a procedure run when interrupt *n* occurs (PL/M-80
manual 8.1.6). The 8080's numbers are RST levels; plmc01's are the 6801's
vectors, in the order of the vector table: interrupt *n*'s vector is at
`$FFF0` + 2*n*.

| n | Interrupt | Vector |
|---|---|---|
| 0 | SCI: the serial interface (receive, transmit, overrun) | `$FFF0` |
| 1 | timer overflow | `$FFF2` |
| 2 | timer output compare | `$FFF4` |
| 3 | timer input capture | `$FFF6` |
| 4 | IRQ (the external interrupt pin) | `$FFF8` |
| 6 | NMI | `$FFFC` |

5 (`$FFFA`, SWI, which a program would have to execute itself) and 7
(reset) are not allowed. **These numbers differ from plm09's** (0 IRQ, 1
FIRQ, 2 NMI on the 6809): a plm09 program's `INTERRUPT 0` (IRQ) is
`INTERRUPT 4` here, its `INTERRUPT 2` (NMI) `INTERRUPT 6`, and the 6801 has
no FIRQ; plmc01 compiles `INTERRUPT 0` and `INTERRUPT 2` all the same, as
the SCI and output compare interrupts.

* **What happens:** on any interrupt the 6801 stacks every register (CC,
  B, A, X and the return address: 7 bytes), sets I (masking IRQ and the
  on-chip interrupts) and enters the procedure through a small entry
  routine, `RT_INTn`, which saves what the interrupted code keeps in
  memory and calls it. When the procedure returns (`RETURN` or `END`),
  `RTI` restores the interrupted program's registers, including CC, so
  interrupts are enabled again.
* **Acknowledge the device:** IRQ stays asserted until the device that
  raised it is serviced, and the on-chip interrupts until their flag is
  cleared (by reading the status register, then the data or timer
  register, as the data sheet describes). The procedure must do that
  (with variables `AT` the registers), or it will be entered again as
  soon as it returns. NMI is an edge: it comes again only on the next one,
  and it can interrupt its own procedure.
* **Installation:** at start-up the program calls the hooks' `PLM_SETINT`
  for each INTERRUPT procedure, which points that interrupt at `RT_INTn`
  (the sim6801 hooks store it in the vector, the MC-10, Psion and HX-20
  hooks in the RAM vector the ROM's vector jumps through: see [The hooks
  provided]).
  For a ROM-based system, `--vectors` writes `RT_INTn` into the vector
  table (see [The vector table]).
* **`ENABLE;` and `DISABLE;`** clear and set the I mask (`CLI`, `SEI`).
  NMI can't be disabled. Programs start with interrupts as the hooks leave
  them: masked after a reset (and in the simulator), and on the MC-10,
  whose BASIC runs with them masked; enabled on the Psion and the
  HX-20, whose operating systems need them.
* **CALL:** an interrupt procedure may also be called like any untyped
  procedure. Interrupts aren't masked for such a call, and when it returns
  they are enabled, as by `ENABLE`.
* **GOTO out:** an interrupt procedure may `GOTO` a label at the outer level
  of the main program. Control never returns to the interrupted code, and
  interrupts stay masked until `ENABLE`.
* **HALT** enables interrupts before it stops the program, as in PL/M-80.
* **The flags and MOVE:** the entry routine saves the interrupted code's
  flags (see [The flags](#flags)), and, if the procedure may use MOVE
  (itself, through the procedures it calls, or through an EXTERNAL
  procedure, which might be another module's), the three words of
  `RT_COPY` (see [The runtime routines]), so a MOVE may be interrupted by
  one.
* **Shared procedures:** a procedure that might be running when an interrupt
  procedure calls it again must be `REENTRANT` (its static variables would
  otherwise be overwritten). The runtime routines `RT_MUL16` and
  `RT_DIV16` use only the stack and are safe, and `RT_COPY` is made safe
  by the entry routine.
* **Rules:**
  * untyped, with no parameters;
  * only at the outer level of the main program, and in a program of
    several modules only in the main module, which installs them;
  * not `EXTERNAL`;
  * each number at most once, and only 0 to 4 and 6.

### EXTERNAL procedures

An `EXTERNAL` procedure is written in assembly language, usually in the hooks
file. Its PL/M declaration gives only the parameters and their types:

```
PUTCH: PROCEDURE (C) EXTERNAL;
    DECLARE C BYTE;
END PUTCH;
```

The body may contain only the parameter declarations. In the assembly the
procedure is called by its exact PL/M name, so it must not be a name as01
reserves: a 6801 register (`A`, `B`, `D`, `X`), or an as01 instruction or
directive that a PL/M name can spell (`NOP`, `ABX`, `FCB`, `EQU`,
`ORG`, ...; HD6301 instructions such as `XGDX` included). The calling convention is described under [Calling convention for
EXTERNAL procedures]. The module IMPORTs the name, which the linker finds
in the hooks library, in another object file (your own assembly, which
must `EXPORT` it), or as a PUBLIC procedure of another PL/M module; see
[Modules and linking].

### PUBLIC procedures

`PUBLIC` makes a procedure callable from outside its module, by its own
name:

```
GCD: PROCEDURE (A, B) ADDRESS PUBLIC;
    DECLARE (A, B, T) ADDRESS;
    ...
END GCD;
```

* **Inside the module** it is an ordinary procedure, called as usual.
* **From outside** it is called with the EXTERNAL convention (see
  [Calling convention for EXTERNAL procedures]): every argument pushed
  as a 16-bit word, the last one also in D, `JSR GCD`, the result in B or
  D. So
  another PL/M module calls it through an `EXTERNAL` declaration, and
  assembly code (hooks, say) can call it too. plmc01 puts an entry for this
  under the procedure's name, next to its code, and EXPORTs that name; see
  [Generated code].
* **Rules:** PUBLIC procedures are declared at the outer level of their
  module, and can't also be EXTERNAL. As for EXTERNAL, the name must not be
  a name as01 reserves. PUBLIC may be combined with REENTRANT (the entry passes
  the arguments on in the procedure's own convention) and INTERRUPT.
* In a program of one module, PUBLIC only adds that entry. It is meant for
  programs of several modules: see [Modules and linking].

## Statements

| Statement | Form |
|---|---|
| Assignment | `X = expression;` or `A(i) = expression;` |
| Multiple assignment | `X, A(i), Z = expression;` (evaluated once, converted for each target) |
| Call | `CALL NAME;` or `CALL NAME(arg, ...);` (untyped procedures only) |
| Conditional | `IF condition THEN statement; [ELSE statement;]` |
| Block | `[LABEL:] DO; declarations statements END [LABEL];` |
| Loop | `[LABEL:] DO WHILE condition; statements END [LABEL];` |
| Counted loop | `[LABEL:] DO I = start TO limit [BY step]; statements END [LABEL];` (see [Iterative DO]) |
| Case | `[LABEL:] DO CASE expression; statement-0; statement-1; ... END [LABEL];` (see [DO CASE]) |
| Return | `RETURN;` or `RETURN expression;` (inside procedures only) |
| Halt | `HALT;` stops the program through the hooks' `PLM_HALT` (enabling interrupts first if the program has INTERRUPT procedures) |
| Interrupt masks | `ENABLE;` and `DISABLE;` (see [INTERRUPT procedures, ENABLE and DISABLE]) |
| Empty | `;` |
| Jump | `GOTO label;` or `GO TO label;` (see [Labels and GOTO]) |

* **ELSE:** an `ELSE` belongs to the nearest `IF` that doesn't already have
  one. To put several statements under `THEN` or `ELSE`, wrap them in
  `DO; ... END;`.
* **Labels:** any executable statement may carry labels, `L1: L2: stmt`.
  `END name` after a `DO` block must match one of the DO's labels. See
  [Labels and GOTO].
* **Loop and case blocks:** `DO WHILE`, iterative `DO` and `DO CASE` blocks
  may not contain declarations at their top level. A simple `DO` block inside
  them may.

## Labels and GOTO

```
        I = 0;
AGAIN:  I = I + 1;
        IF I < 10 THEN GOTO AGAIN;

        DO WHILE 1;
            IF DONE THEN GOTO FINISHED;     /* leave the loop */
            ...
        END;
FINISHED: ;
```

**Labels** (PL/M-80 manual 5.3, 9.3):

* **Where:** a label can be put on any executable statement, and a statement
  can have several (`L1: L2: N = 0;`). A labeled null statement `L: ;` marks
  a place, for example just before an `END`. Declarations and procedures
  can't be labeled.
* **Scope:** a label belongs to the **smallest block** that contains it.
  Every `DO` block counts as a block (simple, WHILE, iterative and CASE), and
  so does every procedure, but an `IF` does not.
  * A label may be used **before** it is defined.
  * The same name can be a label in two different blocks.
  * A label shares the block's names with its variables and procedures, so
    a clash is an error.
* **Labels on a DO:** a label on a `DO` statement belongs to the enclosing
  block, not to the DO's own block. So `GOTO L` to the label of
  `L: DO; ... END;` runs the whole block again.
* **The program's name:** the label on the program's first `DO` is outside
  every block, and can't be a GOTO target.

**GOTO** transfers control to a label that is visible from where the GOTO is:

* **Allowed:** a label in the same block, or in any block that encloses it.
  This lets you leave loops, `DO CASE` blocks and nested blocks early.
* **Not allowed:** jumping **into** a block. Its labels aren't visible from
  outside, so this is reported as `L is not declared`.
* **Leaving a procedure:** a GOTO in a procedure may jump out of it, even
  through several nested calls, but **only to a label at the outer level of
  the main program**. Anything else is an error. plmc01 then discards
  everything those calls left on the stack, which is safe because procedures
  keep their parameters and locals in fixed storage.

`GO TO`, written as two words, is the same as `GOTO`.

### LABEL declarations

```
DECLARE (AGAIN, DONE) LABEL;
DECLARE RESTART LABEL PUBLIC;
DECLARE MONITOR LABEL EXTERNAL;
```

A label is normally declared just by labeling a statement. A LABEL
declaration (PL/M-80 manual 6.3) declares it explicitly at the start of a
block, before the statements (a procedure's body, a simple `DO`, or the
program), and can give it an attribute.

* **Definition:** the declared label must label a statement at the **outer
  level of the same block**. A statement with that label inside a nested
  block is a different label, implicitly declared in that block.
* **Undefined labels:** a declared label that no statement has is an error
  if a GOTO uses it (or it is PUBLIC); otherwise it only gets a warning.
* **Factoring:** `DECLARE (A, B) LABEL PUBLIC;` declares each name, with
  the attribute.
* **`PUBLIC`:** the label is also exported under its own name, as
  `RESTART EQU G_RESTART` and `EXPORT RESTART`, so assembly code (your
  hooks) can jump to it.
* **`EXTERNAL`:** the label is an assembly-language label with exactly that
  name, for example an entry point in the hooks or a ROM monitor; `GOTO
  MONITOR` becomes a jump to `MONITOR`, and the module IMPORTs `MONITOR`,
  which the linker must find in another object or library (for a fixed ROM
  address, a small assembly object with `MONITOR EQU $E000` and `EXPORT
  MONITOR`). It can't label a PL/M statement. A GOTO
  to it from inside a procedure resets the stack first, as for a GOTO out of
  a procedure.
* **Rules:**
  * no dimension, `BASED`, type or initialization;
  * PUBLIC and EXTERNAL labels only at the outer level of the main program;
  * their names can't be names as01 reserves (as for EXTERNAL procedures), and must not clash with
    other labels in the assembly (such as hook entry points).

## Iterative DO

```
DO I = 1 TO 10;
    TOTAL = TOTAL + I;
END;

DO I = 1 TO 2 * N - 1 BY 2;     /* odd numbers */
    PROD = PROD * I;
END;
```

The index `I` must be a scalar variable, BYTE or ADDRESS (not an array
element). The loop works exactly as described in the PL/M-80 manual:

1. **Start:** `start` is evaluated **once**, converted to the index's type,
   and assigned to the index.
2. **Test:** `limit` is evaluated and converted to the index's type. If the
   index is **greater than** the limit, the loop ends.
3. **Body:** the statements in the block run.
4. **Step:** `step` (1 if there's no `BY`) is evaluated and converted to the
   index's type, and added to the index. If the addition **wraps around**
   past 255 (BYTE) or 65535 (ADDRESS), the loop ends. Otherwise it goes back
   to step 2.

Things that follow from these rules:

* **Re-evaluation:** the limit and the step are evaluated on *every* pass, so
  changing a variable they use inside the body changes the loop.
* **Final value:** after a normal exit the index is the first value past the
  limit. `DO I = 1 TO 10` leaves `I` = 11.
* **Wrap-around:** a BYTE loop `DO I = 0 TO 255` runs 256 times and ends
  because the increment wraps, leaving `I` = 0. Without the wrap rule it
  would never end.
* **Conversions:** these can surprise you. With a BYTE index, a limit of 300
  becomes 44.
* **No counting down:** arithmetic is unsigned, so `BY -1` on a BYTE index
  means `BY 255`, and a start above the limit runs the body zero times.
* **Step of zero:** this gives an endless loop unless the limit is passed
  some other way.

## DO CASE

```
DO CASE SCORE;
    ;                               /* 0: nothing */
    CONVERSIONS = CONVERSIONS + 1;  /* 1 */
    SAFETIES = SAFETIES + 1;        /* 2 */
    DO;                             /* 3: several statements */
        FIELDGOALS = FIELDGOALS + 1;
        POINTS = POINTS + 3;
    END;
END;
```

* **Choosing a case:** the selector expression is evaluated once, and
  statement number *selector* runs, counting from **0**. Exactly one
  statement runs, then control continues after `END`.
* **Null and grouped cases:** a null statement `;` is a case that does
  nothing. Use a `DO; ... END;` block to make one case of several statements.
* **Out of range:** a selector of the number of cases or more is undefined in
  PL/M. **plmc01 runs no case**: it range-checks the selector and skips the
  block.

## Expressions

Operators, from highest to lowest precedence:

| Precedence | Operators | Notes |
|---|---|---|
| 1 (highest) | `( )` | grouping |
| 2 | unary `-`, unary `+` | negation (two's complement) |
| 3 | `*` `/` `MOD` | multiply, divide, remainder |
| 4 | `+` `-` `PLUS` `MINUS` | add, subtract; add with carry, subtract with borrow |
| 5 | `=` `<>` `<` `>` `<=` `>=` | comparisons |
| 6 | `NOT` | bitwise complement |
| 7 | `AND` | bitwise and |
| 8 (lowest) | `OR` `XOR` | bitwise or, exclusive or |

* **Grouping:** operators of equal precedence group left to right, so
  `A - B - C` is `(A - B) - C`. Comparisons do too: `A < B = C` compares the
  result of `A < B` with `C`.
* **Low precedence of `NOT`:** `NOT` binds more loosely than the comparisons,
  so `NOT A < B` means `NOT (A < B)`.
* **Evaluation order:** the order in which operands are evaluated is not
  defined, as in PL/M. Avoid expressions where a procedure call changes a
  variable used elsewhere in the same expression. (plmc01 evaluates the right
  operand of a binary operator before the left one; only PLUS and MINUS
  can tell the difference without calls, see below.)

### PLUS and MINUS

```
DECLARE (AL, AH, BL, BH, SL, SH) ADDRESS;     /* 32-bit numbers AH:AL ... */
SL = AL + BL;
SH = AH PLUS BH;                              /* SH:SL = AH:AL + BH:BL */
```

`A PLUS B` is `A + B + carry`, and `A MINUS B` is `A - B - borrow` (PL/M-80
manual 12.2). They have the precedence and the result types of `+` and `-`,
and are meant for arithmetic on numbers wider than 16 bits, low part first.

On the 8080 the carry is the CPU's flag, so the manual warns that the
result can't be predicted. plmc01 defines it instead, as described in
[The flags](#flags): the carry is the one out of the last `+`, `-`, `PLUS`,
`MINUS`, `SCL`, `SCR` or `DEC` executed, and nothing else changes it.

### HIGH, LOW, DOUBLE, SHL, SHR, ROL and ROR

These PL/M-80 built-in procedures (manual 11.1.3 and 11.1.4) are used in
expressions:

| Call | Type | Value |
|---|---|---|
| `HIGH(x)` | BYTE | the high byte of an ADDRESS; 0 for a BYTE |
| `LOW(x)` | BYTE | the low byte of an ADDRESS; a BYTE unchanged |
| `DOUBLE(x)` | ADDRESS | a BYTE zero-extended; an ADDRESS unchanged |
| `SHL(p, n)`, `SHR(p, n)` | the type of `p` | `p` shifted left or right by `n` bits, zeros shifted in |
| `ROL(p, n)`, `ROR(p, n)` | BYTE | `p`, converted to BYTE, rotated left or right by `n` bits |

* **Examples** from the manual: `ROR(10011101B, 1)` is `11001110B`, and
  `ROL(10011101B, 2)` is `01110110B`.
* **The count** `n` is any expression, converted to BYTE. A count of 0 is
  undefined in PL/M-80; plmc01 returns `p` unchanged. Shifting by the width
  or more gives 0, and rotating by 8 gives `p` back.
* **Types matter:** `SHL(1, 8)` is 0, because the constant 1 is a BYTE;
  write `SHL(DOUBLE(1), 8)` for 256. Likewise `HIGH(W) + LOW(W)` is BYTE
  arithmetic.
* **Your own names win:** like `LENGTH`, these names are built-ins only
  where they aren't declared, so a program can still declare its own
  `HIGH` procedure or a variable called `LOW`.
* **On every target:** they compile to inline code (shifts, rotates and
  `TFR`s, with a short loop for a computed count), not to calls, so they
  need nothing from the hooks. They don't change the flags (see below).

### The flags: CARRY, ZERO, SIGN, PARITY, SCL, SCR and DEC {#flags}

```
S(0) = DEC(X(0) + Y(0));                /* BCD: two digits per BYTE */
S(1) = DEC(X(1) PLUS Y(1));
IF CARRY THEN CALL OVERFLOW;
```

PL/M-80's chapter 12 gives access to the 8080's flags, warning that the
compiler's optimizations make them unpredictable. plmc01 keeps them in
memory instead, so they are exact:

* **What sets them:** the last `+`, `-`, `PLUS`, `MINUS`, `SCL`, `SCR` or
  `DEC` executed, at its width (8 bits for a BYTE operation, 16 for an
  ADDRESS one). Before any of them the carry is 0 and the result 0.
* **Nothing else changes them:** not comparisons, `*`, `/`, `MOD`, logical
  operators, shifts, assignments, calls, loops (the `+` that steps an
  iterative `DO` doesn't count), or interrupt procedures (their entry code
  saves and restores them). They are kept across statements and procedure
  calls.
* **Within an expression,** the right operand is evaluated first (and a
  count before its pattern): in `(1 PLUS 1) PLUS (200 + 100)`, `200 + 100`
  sets the carry used by `1 PLUS 1`.
* **To test a value,** add 0 to it: `B = B + 0; IF PARITY THEN ...`.

| Built-in | Type | Value |
|---|---|---|
| `CARRY` | BYTE | `0FFH` if the carry (or borrow) is set, else 0 |
| `ZERO` | BYTE | `0FFH` if the result was 0 |
| `SIGN` | BYTE | `0FFH` if the result's top bit (bit 7 of a BYTE, 15 of an ADDRESS) is set |
| `PARITY` | BYTE | `0FFH` if the result's low byte has an even number of 1 bits |
| `SCL(p, n)`, `SCR(p, n)` | the type of `p` | `p` rotated left or right `n` times *through the carry*: a 9-bit rotation for a BYTE, 17-bit for an ADDRESS. The carry goes in at one end, and the bit that leaves the other end becomes the carry |
| `DEC(x)` | BYTE | decimal adjust of `x` (converted to BYTE) after a BYTE addition of two BCD numbers, with the CPU's `DAA`, using that addition's carry and half carry. It sets the carry if the decimal result overflows |

* **DEC** only makes sense right after a BYTE `+` or `PLUS`, as in
  `DEC(A + B)`: the half carry it needs is only kept for BYTE operations
  (after an ADDRESS one, or a subtraction, it is undefined).
* **SCL and SCR** with a count of 0 return `p` and leave the carry as it
  was; `SCL(W, 1)` followed by `SCL(V, 1)` shifts the 32-bit number V:W
  left.
* **Cost:** only programs that use these (or PLUS and MINUS) keep the
  flags, after each `+`, `-`, `PLUS`, `MINUS`, `SCL`, `SCR` and `DEC`:
  one `ROL` for the carry (two instructions instead for BYTE operations
  when `DEC` is used), and one or two stores of the result when `ZERO`,
  `SIGN` or `PARITY` is used.

### INPUT and OUTPUT: not supported

PL/M-80's `INPUT(port)` and `OUTPUT(port)` use the 8080's `IN` and `OUT`
instructions and its separate space of 256 I/O ports. The 6801 has no I/O
instructions and no port space: its devices, including its own on-chip
ports and timer, are memory-mapped, so plmc01 doesn't provide them. A
program that uses either without declaring it gets

```
INPUT is not supported: the 6801 has no I/O instructions; declare a BYTE variable AT the device's address
```

Declare the device's registers AT their address instead, as a BYTE
variable or array:

```
DECLARE IO(16) BYTE AT (0FF00H);    /* the simulator's I/O block */
IO(0) = 'A';                        /* print a character */
C = IO(1);                          /* read one */
```

Since they aren't built in, `INPUT` and `OUTPUT` are ordinary names that a
program may declare for its own variables or procedures.

### MOVE and TIME

* **`CALL MOVE(count, source, destination);`** copies `count` bytes from
  the address `source` to the address `destination`, first byte first. All
  three are ADDRESS values; a count of 0 copies nothing. If the areas
  overlap with the destination above the source, bytes are copied that
  have already been overwritten (the manual leaves overlap undefined).
* **`CALL TIME(n);`** waits `n` × 100 microseconds (`n` is converted to
  BYTE, so at most 25.5 ms). It is a loop timed in CPU cycles, from the
  hooks' `RT_CYCLES100` (cycles in 100 µs; 100 for a 1 MHz CPU), and
  interrupts make the wait longer. The delay loop is the runtime's
  `RT_TIME`, exact to the cycle at 1 MHz (see [The runtime routines]),
  and each target's clock rate comes with its hooks.

### MEMORY and STACKPTR

* **`MEMORY`** is a BYTE array of unknown length: the memory after the
  program's own. `.MEMORY` is its address; `MEMORY(i)` can be read and
  written, with any subscript. `LENGTH`, `LAST` and `SIZE` can't be used
  on it.
  * It is the end of the linked program's data and variables (of all its
    modules, the runtime and the hooks, the uninitialized `.BSS` words
    included: ld01's `__end`), and runs up to whatever comes next, usually
    the stack. Any module may use it.
* **`STACKPTR`** is an ADDRESS variable that is the stack pointer: reading
  it gives S and assigning it sets S. On the 6801, S is the address of the
  first free byte, one below the last byte pushed (the 6809's S points at
  the last byte pushed), so `STACKPTR` is what `STS` would store. Within
  an expression it includes the operands pushed so far. As the manual
  warns, moving the stack is at your own risk; a later `RETURN` uses the
  stack as it then is.
* Like the built-in procedures, these names can be declared by the
  program, which then hides them.

## Types and conversions {#conversions}

The type of every expression is worked out at compile time:

| Expression | Result type |
|---|---|
| constant 0--255 | BYTE |
| constant 256--65535, or a two-character string | ADDRESS |
| variable, or array element | its declared type |
| structure member `X.M`, `X(i).M(j)` | the member's type |
| `LENGTH(A)`, `LAST(A)` | BYTE if 255 or less, otherwise ADDRESS |
| `HIGH(x)`, `LOW(x)`, `ROL(p, n)`, `ROR(p, n)` | BYTE |
| `DOUBLE(x)` | ADDRESS |
| `SHL(p, n)`, `SHR(p, n)`, `SCL(p, n)`, `SCR(p, n)` | the type of `p` |
| `DEC(x)`, `CARRY`, `ZERO`, `SIGN`, `PARITY` | BYTE |
| `STACKPTR` | ADDRESS |
| `SIZE(X)` | ADDRESS |
| typed procedure call | the procedure's type |
| `a + b`, `a - b`, `a PLUS b`, `a MINUS b`, `a MOD b`, `a AND b`, `a OR b`, `a XOR b` | BYTE if *both* operands are BYTE, otherwise ADDRESS |
| `a * b`, `a / b` | always ADDRESS |
| `a = b`, `a < b`, ... | BYTE: `0FFH` for true, `0` for false |
| `-a`, `NOT a` | the type of `a` |

Rules that follow from this table:

* **BYTE arithmetic wraps at 8 bits, before any widening.** If `B` is a BYTE
  holding 200, `B + 100` is 44, *even when the result is assigned to an
  ADDRESS*. When you need the full result, make one operand an ADDRESS, for
  example by copying `B` into an ADDRESS variable first: `W = B; W = W + 100;`.
* **A constant above 255 makes the operation 16-bit.** `B + 300` is ADDRESS
  arithmetic.
* **Multiplication never wraps at 8 bits.** `200 * 200` is 40000.
* **Unsigned only.** All arithmetic and comparisons are unsigned. `0FFFFH > 1`
  is true.
* **Assignment converts:** an ADDRESS stored in a BYTE keeps its low byte, and
  a BYTE stored in an ADDRESS is zero-extended. The same applies to arguments
  and `RETURN` values.
* **Division by zero** gives a quotient of `0FFFFH` and a remainder equal to
  the dividend. Programs should not rely on this.

## Conditions

`IF` and `DO WHILE` test **only bit 0** of their condition. A comparison gives
`0FFH` or `0`, so this works as expected for comparisons and for `AND`, `OR`
and `NOT` applied to them. For other values it means `IF 2` is false and
`IF 3` is true. `AND` and `OR` always evaluate both operands; they do not
short-circuit.

## Unsupported features

These parts of PL/M-80 are recognized and rejected with an error:

| Feature | Error message |
|---|---|
| `PUBLIC` or `EXTERNAL` on a variable | `PUBLIC on a variable is not supported`, `EXTERNAL on a variable is not supported` |
| embedded assignment `:=` | `embedded assignment ':=' is not supported` |
| a string of three or more characters used as a value | `strings longer than 2 characters are not supported` |

All of PL/M-80's built-in procedures (`LENGTH`, `LAST`, `SIZE`, `HIGH`,
`LOW`, `DOUBLE`, `SHL`, `SHR`, `ROL`, `ROR`, `SCL`, `SCR`, `DEC`, `CARRY`,
`ZERO`, `SIGN`, `PARITY`, `MOVE`, `TIME`) and predeclared variables
(`MEMORY`, `STACKPTR`) are provided, except the 8080 port I/O `INPUT` and
`OUTPUT` (see [INPUT and OUTPUT: not supported]).

# Diagnostics

Errors and warnings go to standard error in the form
`file:line:column: error: message`:

```
$ build/plmc01 e1.plm
e1.plm:3:5: error: Y is not declared
```

Compilation stops at the first error. Warnings don't stop compilation and
don't change the exit status. Columns count from 1, and tabs advance to the
next multiple of 8 plus 1.

| Message | Cause |
|---|---|
| `expected X, found Y` | syntax error; *X* is what the parser needed at this point |
| `X is not declared` | name used before (or without) its declaration |
| `X is already declared at line N` | second declaration in the same scope |
| `parameter X of P is not declared` | parameter without a `DECLARE` in the procedure |
| `procedure P expects N arguments, got M` | wrong number of arguments |
| `X is not a procedure` | `CALL X` where X is a variable |
| `X is not a procedure or an array` | `X(...)` in an expression where X is a scalar variable |
| `X is not an array` | `X(i) = ...` where X is a scalar |
| `array A takes exactly one subscript` / `an array takes exactly one subscript` | `A(i, j)` in an expression / as a target |
| `array dimension must be from 1 to 65535`, `expected an array dimension (a number), found ...` | dimension 0, or not a number |
| `array X is too large (more than 65535 bytes)` | e.g. `DECLARE X(40000) ADDRESS` |
| `parameter X cannot be an array` | a parameter declared with a dimension |
| `LENGTH needs the name of a variable` (or `LAST`, `SIZE`) | argument isn't a declared variable |
| `HIGH takes one argument` (or `LOW`, `DOUBLE`, `DEC`, `TIME`), `SHL takes two arguments, a pattern and a count` (or `SHR`, `ROL`, `ROR`, `SCL`, `SCR`), `CARRY takes no arguments` (or `ZERO`, `SIGN`, `PARITY`), `MOVE takes three arguments, ...` | wrong number of arguments to a built-in |
| `built-in LOW returns a value and must be used in an expression, not CALLed` | `CALL` of a typed built-in |
| `built-in TIME is untyped, so it can't be used in an expression (use CALL TIME)` | `TIME` or `MOVE` in an expression |
| `INPUT is not supported: the 6801 has no I/O instructions; declare a BYTE variable AT the device's address` (or `OUTPUT`) | an undeclared `INPUT` or `OUTPUT` |
| `LENGTH can't be used with MEMORY, whose size isn't known` (or `LAST`, `SIZE`; `STACKPTR`) | a built-in on a predeclared variable |
| `STACKPTR is not a procedure or an array` | `STACKPTR(...)` |
| `structure X cannot be used as a value; select a member, as in X.M` | a whole structure, or a structure array's element, as a value or target |
| `X is not a structure`, `structure X has no member M` | bad member reference |
| `X is an array of structures: select one, as in X(i).M` | `X.M` without the array's subscript (outside the built-ins) |
| `X is not an array`, `X.M is not an array` | a subscript on something that isn't an array |
| `structures cannot be nested ...`, `structure members cannot be factored`, `a structure member cannot be BASED`, `member M is declared twice` | bad member list |
| `parameter X cannot be a structure` | a structure declared as a parameter |
| `a BASED variable cannot be declared AT`, `AT cannot be used with DATA`, `parameter X cannot be declared AT` | `AT` in the wrong place |
| `AT needs a number or the location of a variable` | e.g. `AT (.P)` for a procedure, or `AT (.(1, 2))` |
| `an AT address must be a number or a location reference plus or minus numbers`, `subscripts in an AT address must be constants`, `an AT address cannot use the address of a BASED variable` | e.g. `AT (2 * 100H)`, `AT (.B(I))` |
| `literal X expands recursively (more than 32 levels)` | a literal whose text uses itself |
| `a LITERALLY declaration cannot be factored`, `... cannot have a dimension` | `DECLARE (A, B) LITERALLY ...`, `DECLARE A(3) LITERALLY ...` |
| `expected a string, found ...` | `LITERALLY` not followed by a string |
| `strings are limited to 255 characters` | a string over 255 characters |
| `strings longer than 2 characters are not supported` | a long string used as a value (it can be used in `INITIAL`/`DATA`, `.(...)` and `LITERALLY`) |
| `INITIAL is only allowed at the outer level of the main program (use DATA)` | `INITIAL` in a procedure or a `DO` block |
| `more initial values than scalars to initialize` | the list is longer than the declaration |
| `an initial value for a BYTE must be from 0 to 255`, `an address can only initialize an ADDRESS` | value doesn't fit its scalar |
| `an initial value must be a number, a string, or a location reference plus or minus numbers` | e.g. `INITIAL (X + 1)` or `INITIAL (2 * 3)` |
| `subscripts in an initial value must be constants`, `an initial value cannot use the address of a BASED variable` | bad location reference |
| `an implicit dimension (*) needs INITIAL or DATA`, `(*) cannot be used ...` | `(*)` without a list, factored, for a structure array or member |
| `X is DATA and cannot be assigned` | assignment to a DATA variable |
| `a BASED variable cannot be initialized`, `parameter X cannot be initialized` | initialization not allowed there |
| `the INITIAL values of X fall outside the program's variables` | INITIAL AT an alias, with values before the first variable or after the last |
| `an initial address of X would be split between two variables`, `the INITIAL values of X overwrite part of an initial address` | INITIAL AT an alias, with an address across two variables, or a value over one byte of another variable's initial address |
| `the index of an iterative DO must be a scalar variable` | `DO A = ...` where A is an array, a procedure, BASED, or undeclared |
| `L is not a label` | `GOTO X` where X is a variable or procedure |
| `label L is declared here but no statement at the outer level of this block has it` | a declared label used by a GOTO (or PUBLIC) but never defined |
| warning: `label L is declared but never used` | a declared label that is neither defined nor used |
| `L is declared LABEL EXTERNAL, so it cannot label a statement here` | definition of an EXTERNAL label |
| `PUBLIC and EXTERNAL labels must be declared at the outer level of the main program`, `a LABEL declaration cannot have a dimension`, `a LABEL declaration cannot be BASED` | LABEL in the wrong place or with the wrong options |
| `PUBLIC name X is also a 6801 register name`, `EXTERNAL name X is also a 6801 register name`, `PUBLIC name X is also an as01 instruction or directive name` (or `EXTERNAL`) | a label or procedure name as01 would misread: `A`, `B`, `D`, `X`, or a mnemonic or directive such as `NOP`, `ABX` or `FCB` |
| `a PUBLIC procedure must be declared at the outer level of the module`, `a procedure cannot be both PUBLIC and EXTERNAL` | PUBLIC in the wrong place |
| `INITIAL ... AT a number must be in the main module (the one with statements), which stores the values at start-up` | INITIAL AT a fixed address in a module without statements |
| `an INTERRUPT procedure must be in the main module (the one with statements), which installs it` | INTERRUPT in a module without statements |
| `a GOTO out of a procedure must go to a label at the outer level of the main program` | the target is in an enclosing procedure, or in a block of the main program |
| `a label must be followed by a statement (use 'L: ;')` | a label right before `END` |
| `L is a label, not a variable or procedure`, `cannot assign to label L` | a label used as a value |
| `P, the base of X, is not declared` | `BASED` names an undeclared base |
| `the base of a BASED variable must be an ADDRESS scalar that is not itself BASED` | base is BYTE, an array, a procedure, or BASED |
| `parameter X cannot be BASED`, `a LITERALLY declaration cannot be BASED` | `BASED` in the wrong place |
| `the dot operator needs a variable, an array element or a procedure` | e.g. `.LENGTH(A)` |
| `the address of a procedure needs a procedure declared at the outer level, written without arguments` | `.P` for a nested procedure, or `.P(1)` |
| `a number in a constant list must fit in a byte`, `expected a number or a string, ...` | bad item in `.(...)` |
| `typed procedure F must be used in an expression, not CALLed` | `CALL` of a BYTE or ADDRESS procedure |
| `untyped procedure P cannot be used in an expression` | value taken from an untyped procedure |
| `cannot assign to procedure P` | procedure name on the left of `=` |
| `RETURN outside a procedure` | `RETURN` in the main program |
| `untyped procedure P cannot return a value` / `RETURN in typed procedure F needs a value` | `RETURN` does not match the procedure's type |
| `procedure P is recursive (...) but not REENTRANT` | direct or indirect recursion through a procedure that is not REENTRANT |
| `X is not declared (only a REENTRANT procedure can use a REENTRANT procedure declared after it)` | a REENTRANT procedure used before its declaration outside a REENTRANT procedure |
| `a REENTRANT procedure must be declared at the outer level of the main program`, `REENTRANT procedure P cannot contain procedure declarations`, `an EXTERNAL procedure cannot be REENTRANT` | REENTRANT in the wrong place |
| `the variables of REENTRANT procedure P take more than 32767 bytes` | too big a stack frame |
| `INTERRUPT n: the 6801's interrupts are 0 (SCI), 1 (timer overflow), 2 (output compare), 3 (input capture), 4 (IRQ) and 6 (NMI)`, `an INTERRUPT number must be from 0 to 255` | bad interrupt number: 5 (SWI) or above 6 |
| `INTERRUPT n is already used by procedure P` | two procedures for one interrupt |
| `INTERRUPT procedure P must be untyped and have no parameters`, `an INTERRUPT procedure must be declared at the outer level of the main program`, `an EXTERNAL procedure cannot be an INTERRUPT procedure` | INTERRUPT in the wrong place |
| `END X does not match ...` | label after `END` differs from the block or procedure |
| `declarations must come before statements` | `DECLARE` or procedure after the first statement |
| `declarations are only allowed in procedures and simple DO blocks` | `DECLARE` inside `DO WHILE` |
| `an EXTERNAL procedure may only declare its parameters` / `... cannot have statements` | body of an `EXTERNAL` procedure |
| `EXTERNAL name X is also a 6801 register name` | external called `A`, `B`, `D` or `X` |
| `invalid digit`, `invalid number`, `number ... does not fit in 16 bits` | bad numeric constant |
| `invalid character`, `unterminated comment`, `unterminated string`, `empty string` | lexical errors |
| `cannot find INCLUDE file 'X'` | no such file in the including file's directory or a `-I` directory, as written or in lower case |
| `INCLUDE needs a file name in parentheses, as in $INCLUDE(FILE.PLM)`, `INCLUDE file name without a closing ')'`, `INCLUDE needs a file name` | a malformed `$INCLUDE` line |
| `INCLUDE must be the last control on its line` | text after `$INCLUDE(...)` |
| `INCLUDE files nested more than 16 deep (does a file include itself?)` | INCLUDE recursion |
| `a control name is expected after '$'` | a control line without a control name |
| `control X without a closing ')'` | an ignored control's argument runs to the end of the line |
| warning: `control X ignored (only INCLUDE has an effect)` | any control other than `INCLUDE` |
| warning: `typed procedure F may reach its END without RETURN` | last statement is not `RETURN` or `HALT` |
| `plmc01: --vectors is only for the main module (the one with statements)` | `--vectors` for a module without statements |

# Hooks, runtime and modules

A plm01 program is linked from the compiled modules, start-up code, a
runtime library (only the routines the program uses) and a **hooks
library** chosen at link time, which holds everything that depends on the
machine: character I/O (`PUTCH`, `GETCH`, `PUTDEC`), the end of the
program (`PLM_EXIT`, `PLM_HALT`), the initial stack, TIME's clock rate
(`RT_CYCLES100`) and the installation of INTERRUPT procedures
(`PLM_SETINT`). They are 6801 code, assembled with as01 and linked with
ld01 (mc6801-tools 2.3.0 or later), and compiled programs call them (M3);
assembly-language modules can use them too (see [Linking assembly-language
modules]).

## How a program is linked

A program is linked from these pieces, all in `runtime/` (built by `make`):

| File | Source | Contents |
|---|---|---|
| `crtplm.o` | `crt0.s` | the start-up code, `RT_START`; linked first by ld01's `-Cplm` |
| `libplm.a` | `mul16.s`, `div16.s`, `copy.s`, `time.s`, `parity.s` | the runtime routines, one module each, so ld01 links only those the program uses |
| `sim/libhooks.a` | `sim/hooks.s` | the hooks for sim6801; linked by `-lhooks` from the `-Lruntime/sim` directory |
| `mc10/libhooks.a` | `mc10/hooks.s` | the hooks for the MC-10 and the Alice under Micro Color BASIC (`-Lruntime/mc10`; see [Running on an MC-10 or Alice]) |
| `psion/libhooks.a` | `psion/hooks.s` | the hooks for the Psion Organiser II XP (`-Lruntime/psion`, with the ld01 script `psion/psion.ld`; see [Running on a Psion Organiser II XP]) |
| `hx20/libhooks.a` | `hx20/hooks.s` | the hooks for the Epson HX-20 (`-Lruntime/hx20`, with the ld01 script `hx20/hx20.ld`; see [Running on an Epson HX-20]) |
| (none) | `example/hooks.s` | a template for real hardware, assembled and linked as an object in place of `-lhooks` |

The main module exports `PLM_MAIN` (its statements); the modules IMPORT
what they use (the hooks, the runtime routines, the EXTERNAL procedures),
and ld01 resolves those names from the objects and libraries. Nothing in
the compiled code depends on the target, so the same object file can be
linked for different machines; only the hooks directory and the load
address change:

```
ld01 -T0x0100 -Lruntime -Lruntime/sim -o prog.aout -Cplm prog.o -lhooks -lplm
objcopy01 -O srec prog.aout prog.s19
sim6801 --io 0xFF00 prog.s19
```

ld01's default layout puts the code at the `-T` address (`crtplm.o`
first, so the program starts at that address), the initialized data
(`.DATA`) after it, and then the uninitialized data (`.BSS` and common
blocks), which isn't stored in the file: ld01's `.bss` is a real `NOLOAD`
section, unlike ld09's, so its contents are whatever was in memory. The
runtime keeps only scratch words there (`RT_ENTRYS` and `RT_COPY`'s
pointers), which it writes before reading.

**Programs started from reset** (from ROM, or by a simulator's reset)
need the vector table: compile the main module with `--vectors`, and link
with the ld01 script `vectors.ld` from the runtime directory, which keeps
the default layout and puts the table at `$FFF0`. The script makes ld01
write S-records itself, each section at its own address (an a.out file
would have to fill the gap up to `$FFF0`); `-T` still moves the code:

```
ld01 -T0x0100 -Sruntime/vectors.ld -Lruntime -Lruntime/sim -o prog.s19 -Cplm prog.o -lhooks -lplm
```

(see [The vector table]).

**Start-up.** `RT_START`, the program's entry point, saves the stack
pointer it was entered with in `RT_ENTRYS`, sets S from `RT_STACKTOP`
(unless that is 0), calls `PLM_MAIN`, and then jumps to `PLM_EXIT` with
B = 0. The 6801 has no direct page register: direct addressing always
reaches page zero, so there is nothing else to set up. `RT_STACKTOP` is
one above the stack: `TXS` makes S = `RT_STACKTOP` − 1, where the 6801
pushes its first byte, so the stack is the memory below `RT_STACKTOP`, as
on the 6809.

## What a hooks file must define

A hooks file is an as01 source file whose symbols are EXPORTed:

| Symbol | Purpose |
|---|---|
| `RT_STACKTOP` | The initial stack: the stack is the memory below this address (S = `RT_STACKTOP` − 1). The value 0 means "keep the caller's stack". |
| `PLM_EXIT` | Jumped to when the program ends, with the exit status in B (0 for a normal end). Must not return. |
| `PLM_HALT` | Jumped to by `HALT`. |
| `RT_CYCLES100`, `RT_TIMEK` | Only for programs that use `TIME`: CPU (E clock) cycles in 100 microseconds, 18 to 1290 (an `EQU`), and `RT_TIMEK`, a byte holding the count `RT_TIME` uses: `RT_TIMEK FCB (RT_CYCLES100-13)/5` (a byte rather than an `EQU`, because as01 needs an absolute value for an 8-bit immediate operand and an imported symbol isn't one). The same formula is right for the MC6801 and the HD6303. |
| `PLM_SETINT` | Only for programs with INTERRUPT procedures: called at start-up with B = the interrupt number (0 to 4 or 6: the vector at `$FFF0` + 2B; see [INTERRUPT procedures, ENABLE and DISABLE]) and X = the entry routine; it must make that interrupt go to X (with the vectors in ROM, it can do nothing, and the program is built with `--vectors`). May change A, B, X and CC. |
| each `EXTERNAL` | A label with the procedure's PL/M name in upper case. |

A symbol that a program needs and no object or library defines is reported
by ld01 (`undefined symbol`), and nothing is linked.

`RT_ENTRYS` is in `crtplm.o`'s `.BSS`; a hooks file that sets
`RT_STACKTOP` to 0 can IMPORT it (under `.BSS`, see below) and return to
whatever started the program (BASIC or a monitor) with `LDS RT_ENTRYS` /
`RTS`.

**IMPORT in the right location counter.** ld01 warns when a module
imports a symbol under another location counter than the one that
defines it (`RT_CDST is imported under LOC0 in t.o, but defined in LOC4
in ...`): import the routines and the hooks' `EQU`s under `.TEXT`, and
`RT_ENTRYS` and `RT_CDST` (and `RT_CSRC`, `RT_CEND`) under `.BSS`. The tests treat any ld01 warning
as a failure.

## Calling convention for EXTERNAL procedures

This is the hook ABI, plm09's carried over to the 6801; compiled code
calls EXTERNAL procedures this way.

* **Arguments:** each one is pushed as a **16-bit word**, from left to right.
  BYTE values are zero-extended first. A word is pushed low byte first
  (`PSHB`, then `PSHA`), so it sits in memory high byte first, as the
  6801 stores words.
* **Where to find them:** the 6801 has no `n,S` addressing; after `TSX`
  (X = S + 1) the return address is at `0,X`, the last argument at `2,X`,
  the one before it at `4,X`, and so on: the offsets plm09's hooks used
  from S. The last argument is **also in D**, so most one-argument hooks
  never need to touch the stack.
* **Cleanup:** the caller removes the arguments after the call (plmc01's
  code with one `PULX` per argument, which leaves the result alone).
* **Results:** a BYTE result is returned in **B** and an ADDRESS result in
  **D**.
* **Registers:** a hook may change A, B, X and CC. S must come back as it
  was. (The 6801 has no other registers: REENTRANT frames, which plm09
  kept in Y, are reached through the stack, so a hook called from a
  REENTRANT procedure has nothing more to keep.)
* **Runtime routines:** hooks may call `RT_MUL16` and `RT_DIV16` after an
  `IMPORT` of them; ld01 links them from `libplm.a`.

Example: a two-argument hook `POKE(ADDR, VALUE)`:

```
        EXPORT  POKE
; POKE: PROCEDURE (ADDR, VALUE) EXTERNAL; DECLARE ADDR ADDRESS, VALUE BYTE;
POKE    TSX
        LDX     4,X         ; first argument: ADDR
        STAB    0,X         ; last argument: VALUE, also in D (B = low byte)
        RTS
```

## The runtime routines

`libplm.a` has one module per routine, so ld01 links only those the
program uses. Each keeps S balanced and documents what it changes (the
6801 has only A, B, X, S and CC, so there is no frame or data pointer to
preserve):

| Routine | In | Out | Changes |
|---|---|---|---|
| `RT_MUL16` | X = left, D = right | D = the low 16 bits of X × D (unsigned) | A, B, CC; X comes back unchanged |
| `RT_DIV16` | X = dividend, D = divisor | D = quotient, X = remainder (unsigned); dividing by 0 gives `$FFFF` and the dividend | A, B, X, CC |
| `RT_COPY` | X = source, D = count, the word `RT_CDST` = destination | the bytes copied upwards; X = source + count, `RT_CDST` = destination + count | A, B, X, CC |
| `RT_TIME` | B = n | after n × 100 µs (n = 0 returns at once) | B, X, CC |
| `RT_PARITY` | B | B = `$FF` if B has an even number of 1 bits, else 0 | A, B, CC; X is kept |

* **`RT_MUL16`** multiplies with three `MUL`s (the high bytes' product
  can't reach the low 16 bits), and **`RT_DIV16`** shifts and subtracts
  16 times; both keep their work on the stack (reached through `TSX`), so
  an interrupt may use them too. The code generator calls them for every
  `*`, `/` and `MOD` that isn't BYTE × BYTE (which is an inline `MUL`).
* **`RT_COPY`** serves MOVE and the start-up copy of INITIAL values to a
  variable AT a fixed address. The 6801 has one index register, so only
  the source pointer can be in a register: the caller stores the
  destination in the word `RT_CDST` (in `.BSS`, imported under `.BSS`)
  before the call. `RT_COPY` keeps its other pointers in fixed memory too
  (`RT_CSRC`, `RT_CEND`), so it isn't reentrant: an interrupt procedure
  that copies while the interrupted code is copying must save all three.
  `copy.o` exports them, and plmc01's interrupt entries save and restore
  them whenever the INTERRUPT procedure may MOVE (see [INTERRUPT
  procedures, ENABLE and DISABLE]); assembly-language interrupt handlers
  that call `RT_COPY` must do the same. A count of 0 copies nothing, and
  the pointers may wrap around past `$FFFF`.
* **`RT_TIME`** is a delay loop that takes the same cycles on the MC6801
  and the HD6301/6303, whichever `--cpu` the program was compiled with: it
  uses only instructions whose counts the two processors share (immediate
  and extended operands and branches; not `DEX`, `DECB`, `TSTB` or `NOP`,
  which the HD6303 runs in one cycle). For each unit, `LDAA RT_TIMEK`
  (extended, 4 cycles), then `RT_TIMEK` passes of `SUBA #1` / `BNE`
  (2 + 3), then `BRN`, `BRN`, `SUBB #1`, `BNE` (3 + 3 + 2 + 3), which is
  5 × `RT_TIMEK` + 15 cycles. `RT_TIMEK` is a byte the hooks hold,
  `(RT_CYCLES100-13)/5`, the nearest whole number to
  (`RT_CYCLES100` − 15) / 5, so a unit is exactly `RT_CYCLES100` cycles
  whenever `RT_CYCLES100` is a multiple of 5, as at 1 MHz
  (`RT_CYCLES100` = 100, `RT_TIMEK` = 17: 100 cycles), and within 2 cycles
  otherwise. The call adds 10 cycles (`CMPB #0`, `BEQ`, `RTS`) besides
  its `JSR`. It changes A, B and CC.
* **`RT_PARITY`** is the PARITY built-in (the 8080's P flag).

## The hooks provided

Each hooks file implements the same procedures, so a program that uses
only these will run unchanged on any target:

```
PUTCH:  PROCEDURE (C) EXTERNAL;    DECLARE C BYTE;    END PUTCH;
PUTDEC: PROCEDURE (N) EXTERNAL;    DECLARE N ADDRESS; END PUTDEC;
GETCH:  PROCEDURE BYTE EXTERNAL;                      END GETCH;
EXIT:   PROCEDURE (CODE) EXTERNAL; DECLARE CODE BYTE; END EXIT;
```

`PUTDEC` prints a number in decimal followed by a newline. The hooks
directories of `runtime/` compared:

| | `sim` | `mc10` | `psion` | `hx20` | `example` |
|---|---|---|---|---|---|
| for | sim6801 with `--io 0xFF00` | the MC-10 (16K RAM pack) and the Alice, under Micro Color BASIC | the Psion Organiser II XP, from an OPL procedure made by plmob3 | the Epson HX-20, loaded by BASIC's `LOADM` from plmhx20's recording | real hardware: the 6801's on-chip serial interface (SCI) |
| `PUTCH` | the I/O block's character output (+0) | the ROM's `CHROUT`; LF sent as CR | the display, through DP$EMIT; LF sent as CR LF | the virtual screen, through DSPSCR; LF sent as CR LF | SCI, waits until it can send |
| `GETCH` | standard input (+1); 0 at end of input | the ROM's `POLCAT`: waits for a key | KB$GETK: waits for a key | KEYIN: waits for a key (2-byte codes skipped) | SCI, waits for a character |
| `PUTDEC` | the I/O block's decimal output (+4/+5) | via `RT_DIV16`, ends with CR | via `RT_DIV16`, ends with CR LF | via `RT_DIV16`, ends with CR LF | via `RT_DIV16`, ends with CR LF |
| `EXIT`, end of program | exit status (+2) | back to BASIC (the exit status is lost) | back to the procedure, which returns the exit status | back to BASIC (the exit status is lost) or the monitor (shown in B) | stops in a loop |
| `HALT` | exit status 0 | back to BASIC | back to the procedure (0) | back to BASIC or the monitor | stops in a loop |
| `PLM_SETINT` | stores X in the vector at `$FFF0` + 2B (B = 0 to 4 or 6; 5, SWI, and 7, reset, do nothing) | a `JMP` to X in BASIC's RAM vector `$4200` + 3B (0 to 4 or 6), put back at the end | X in the operating system's RAM vector for B = 0, 1, 3 or 4, put back at the end; 2 and 6 (its own) do nothing | a `JMP` to X in the operating system's RAM vector `$0109` + 3B for B = 0, 1, 3 or 6, put back at the end; 2 and 4 (its own) do nothing | does nothing: use `--vectors` |
| `RT_CYCLES100` (`TIME`) | 100: sim6801 counts cycles, taken as a 1 MHz E clock | 89 (0.894886 MHz) | 92 (0.9216 MHz) | 61 (0.6144 MHz) | 123 (1.2288 MHz: a 4.9152 MHz crystal); edit a copy |
| stack (`RT_STACKTOP`) | `$FF00` (`$FEFF` down, below the I/O block) | 0: BASIC's | 0: plmob3's, 256 bytes by default (`-s`) | `$0C40`: 512 bytes of its own, `$0A40`--`$0C3F` | `$8000` |
| other | | `CLS` | `CLS` | `CLS` | |

**sim.** sim6801's I/O block (`--io BASE`) has sim6809's layout, and the
sim hooks put it at `$FF00`, where sim6809 has it, clear of the 6801's
vectors at `$FFF0`--`$FFFF`. Without `--rom` the whole of sim6801's
memory is RAM, the vectors included, so `PLM_SETINT` simply stores the
entry address in the vector, and the I/O block's interrupt lines (+6,
+7) and timer (+8 to +11) then reach it: IRQ (`INTERRUPT 4`) and NMI
(`INTERRUPT 6`). sim6801 doesn't simulate the on-chip peripherals, so the
SCI and timer interrupts (0 to 3) never happen there, though their
vectors are stored all the same. With `--rom 0xFFF0` the vectors are ROM
and the stores are ignored, as on a board whose vectors are in ROM: then
only `--vectors` fills them.

**example.** The template drives the serial interface that every
MC6801/6803 and HD6301/6303 has on chip (transmit on port 2 bit 4,
receive on bit 3), so it needs no device beyond the processor: an
external UART, such as the MC6850 ACIA plm09's template used, would
need a board built around it. It sets the SCI up on first use (internal
clock, E/128: 9600 baud with a 4.9152 MHz crystal), unless something (a
monitor) has already enabled it, in which case its settings are kept.
sim6801 doesn't simulate the on-chip peripherals, so the template can't
run there; the `rt` suite checks that it assembles and links.

## Writing hooks for a new machine

Copy `runtime/example/hooks.s` to a directory of your own, change the
I/O routines and the `EQU`s (`RT_STACKTOP`, `RT_CYCLES100`, the SCI
settings), assemble it, and link the object in place of `-lhooks`:

```
as01 -o hooks.o hooks.s
ld01 -T0x4000 -Lruntime -o prog.aout -Cplm prog.o hooks.o -lplm
```

Add any extra routines your programs need as further labels, EXPORT them,
and declare them in PL/M as `EXTERNAL`. (`ar01` can also make your own
`libhooks.a` from the object, to use with `-L`.)

## Linking assembly-language modules

Modules written in 6801 assembly link with the runtime and the hooks as
compiled ones do: as EXTERNAL procedures of a PL/M program, or even as
the main program. A main module exports `PLM_MAIN`, and calls the runtime
and the hooks as compiled code does:

```
; squares.s: a main module in 6801 assembly, calling a runtime routine
; and a hook as plmc01's code does
        .TEXT
        EXPORT  PLM_MAIN
        IMPORT  PUTDEC,RT_MUL16
PLM_MAIN LDD    #1
LOOP    STD     N
        LDX     N
        JSR     RT_MUL16        ; D = X * D = N * N
        PSHB                    ; PUTDEC(N * N): the argument pushed
        PSHA                    ; as a word, and in D
        JSR     PUTDEC
        INS                     ; the caller removes it
        INS
        LDD     N
        ADDD    #1
        CPX     #5              ; (RT_MUL16 gave X back: N)
        BNE     LOOP
        RTS

        .DATA
N       FDB     0
```

```
$ as01 -o squares.o squares.s
$ ld01 -T0x0100 -Lruntime -Lruntime/sim -o squares.aout -Cplm squares.o -lhooks -lplm
$ objcopy01 -O srec squares.aout squares.s19
$ sim6801 --io 0xFF00 squares.s19
1
4
9
16
25
```

`ld01 -m` shows which modules were linked: `crtplm.o`, `squares.o`, the
sim hooks and `libplm.a(mul16.o)`, but not the runtime routines the
program doesn't use:

```
crt0            +crtplm.o
squares         +squares.o
hooks           +libhooks.a(hooks.o)
mul16           +libplm.a(mul16.o)
div16           -libplm.a(div16.o)
copy            -libplm.a(copy.o)
time            -libplm.a(time.o)
parity          -libplm.a(parity.o)
```

## Modules and linking

A program can be split into **modules** that are compiled separately and
then linked, PL/M-80's way of building larger programs. Each module is an
object, and ld01 links them with `crtplm.o`, the runtime and the hooks
(`contrib/obj` is an example, with its Makefile):

```
ld01 -T0x0100 -Lruntime -Lruntime/sim -o demo.aout -Cplm main.o util.o -lhooks -lplm
```

The `obj` test suite links such programs and runs them in sim6801.

* **The main module:** as in PL/M-80, a module whose outer level has
  **statements** is the main module, and a program has exactly one. The
  others contain only declarations: procedures, variables, literals. Only
  the main module may have INTERRUPT procedures, `--vectors` or INITIAL
  `AT` a number (which it stores at start-up).
* **PUBLIC and EXTERNAL:** a module calls another module's PUBLIC
  procedure through an EXTERNAL declaration with the same parameters and
  type. Nothing checks that the two declarations agree, as with
  assembly-language EXTERNAL procedures. A PUBLIC name must not clash with
  another module's PUBLIC name, or with a runtime or hook symbol.
* **Local names:** all other names (variables, procedures, labels) are
  local to their module, so modules may use the same names.
* **The flags are per module:** the carry and result that PLUS, MINUS,
  CARRY, ZERO, SIGN and PARITY use are those of the last `+ - PLUS MINUS
  SCL SCR DEC` executed *in the same module*.

# Running on an MC-10 or Alice

The `mc10` hooks run programs on a **Tandy MC-10** with the 16K RAM pack
and on the **Matra & Hachette Alice** (the French MC-10, taken to have
the same 16K added, as XRoar's `alice` machine has), under the Micro
Color BASIC in their ROMs. One library serves
both: the Alice's ROM differs from the MC-10's only in its keyboard
routine and tables, and every ROM address the hooks use is the same in
both. Compile, assemble, link at `$5000` and write a cassette file:

<!-- installed-paths
```
$ plmc01 -o hello.s hello.plm
$ as01 -o hello.o hello.s
$ ld01 -T0x5000 -L@RUNTIME@ -L@RUNTIME@/mc10 -o hello.aout -Cplm hello.o -lhooks -lplm
$ objcopy01 -O c10 -n HELLO hello.aout hello.c10
```
-->
<!-- source-paths -->
```
$ build/plmc01 -o hello.s hello.plm
$ as01 -o hello.o hello.s
$ ld01 -T0x5000 -Lruntime -Lruntime/mc10 -o hello.aout -Cplm hello.o -lhooks -lplm
$ objcopy01 -O c10 -n HELLO hello.aout hello.c10
```
<!-- /source-paths -->

then, on the machine, with the tape in the recorder:

```
CLEAR 100,20480
CLOADM
EXEC
```

* **Cassette files:** `objcopy01 -O c10` writes the program as a cassette
  file of the MC-10's format (a name block, `-n`, up to 8 characters, then
  the data blocks, with the load and entry addresses), the form MC-10
  emulators read; `-O cas` is the same bytes under the name Color
  Computer emulators use, and `-O wav` the same recording as audio (8-bit
  mono WAV at 43200 Hz) to play into a real machine's cassette input.
  `CLOADM` (or `CLOADM"HELLO"`) loads the program where it was linked and
  remembers its entry point, which `EXEC` then calls. An emulator can do
  both at once: `xroar -machine mc10 -run hello.c10` (or `-machine
  alice`) attaches the tape, starts it and types `CLOADM:EXEC`. (These
  machines have no motor control, so XRoar's tape is otherwise paused:
  after typing `CLOADM` yourself, press play in its tape dialog.)
* **Load address and memory:** with the RAM pack the machine has 20K of
  RAM, `$4000`--`$8FFF`: the internal 4K at `$4000`--`$4FFF`, the pack at
  `$5000`--`$8FFF`. The text screen is `$4000`--`$41FF`, BASIC keeps its
  RAM vectors and variables at `$4200`--`$4345` and its program from
  `$4346`, and the ROM's own variables fill the 6803's internal RAM,
  `$0080`--`$00FF` (the on-chip registers are `$0000`--`$001F`). BASIC
  puts its string space and its stack at the top of RAM (`EXEC` enters a
  program with S = `$8F97`), so a program linked at `$5000`, the start of
  the RAM pack, can run without anything more if it ends well below that.
  `CLEAR 100,20480` makes BASIC keep everything below `$5000` (its
  strings at `$4F9B`--`$4FFF`, its stack under them), which leaves all of
  `$5000`--`$8FFF` to the program and its `MEMORY`; then `EXEC` enters it
  with S = `$4F98`. Without the RAM pack there is no room
  for a program beside BASIC's: these hooks assume the pack.
* **Running and returning:** `EXEC` calls the program, which runs on
  BASIC's own stack (`RT_STACKTOP` is 0) and returns to BASIC when it
  ends, on `HALT`, or on `EXIT` (whose exit status BASIC ignores).
* **Vectors:** never use `--vectors` here: the vector table at `$FFF0` is
  in ROM.
* **Output** goes through the ROM's `CHROUT` (through its vector at
  `$FFDE`), so to the screen, scrolling at the bottom, or to the printer
  while BASIC has redirected it. The ROM ignores LF (10), so `PUTCH(10)`
  is sent as CR, the MC-10's newline, and `PUTDEC` ends its number with
  CR: a program written for the simulator prints the same way here.
  Lower-case letters show as inverse video. `CLS` (`CLS: PROCEDURE
  EXTERNAL;`) clears the screen and puts the cursor at the top.
* **Input:** `GETCH` waits for a key with the ROM's `POLCAT` (through its
  vector at `$FFDC`), which scans the keyboard and returns a key when it
  is pressed; ENTER gives 13. There is no cursor and no echo.
* **Interrupts:** the ROM's vectors at `$FFF0` jump through RAM: interrupt
  *n*'s vector holds `$4200` + 3*n*, where BASIC puts an `RTI` for each
  (it uses no interrupts). `PLM_SETINT` writes a `JMP` to the program's
  entry there (keeping the old contents), and `PLM_EXIT` puts them back,
  so INTERRUPT *n* keeps the 6801's meaning (see [INTERRUPT procedures,
  ENABLE and DISABLE]). The machine itself can raise the 6803's timer
  interrupts, which BASIC leaves disabled: 1 (timer overflow, every 65536
  E cycles, about 73 ms), 2 (output compare) and 3 (input capture), each
  enabled by its bit in TCSR (`$08`); the test suite runs a timer
  overflow procedure under XRoar. Whether anything raises IRQ (4) or NMI
  (6) depends on what is plugged into the expansion port. BASIC runs with
  interrupts masked, so a program must `ENABLE` them, and the end of the
  program masks them again. The procedure must clear the timer's flag
  (for the overflow: read TCSR, then the counter at `$09`).
* **TIME:** `RT_CYCLES100` is 89, for the E clock of 0.894886 MHz (the
  3.579545 MHz crystal divided by 4); `TIME(n)` waits n units of 90
  cycles, 100.6 µs each.

For example, `contrib/hello.plm` (which prints 1, 4, 9, 16, 25 and `!`
with `PUTDEC` and `PUTCH`), run in XRoar with `-run`, leaves this
on the MC-10's screen; `F HELLO` is BASIC's, when `CLOADM` finds the
program on the tape, and the program doesn't clear the screen first:

```
F HELLO   1
4
9
16
25
!
```

`make -C contrib TARGET=mc10` builds the examples as cassette files,
among them `keys.plm`, which echoes keys until ENTER.

**What the hooks use from the ROM.** These addresses were found by
disassembling the ROMs (MAME's `mc10.rom` and `alice.rom`), and are the
same in both:

| Address | What | Used by |
|---|---|---|
| `$FFDC` | vector to `POLCAT` (`$F883`): A = the key, or 0 with Z set; keeps B and X | `GETCH` |
| `$FFDE` | vector to `CHROUT` (`$F9C6`): A to the screen, or the printer if `$E8` isn't 0; keeps A, B and X | `PUTCH`, `PUTDEC` |
| `$FBD4` | clears the screen with the character in B (`$60`, green: what BASIC's `CLS` does) and homes the cursor (`$4280`) | `CLS` |
| `$4200`--`$4214` | the RAM vectors: 3 bytes each for SCI, timer overflow, output compare, input capture, IRQ, SWI and NMI, which the ROM's vectors at `$FFF0`--`$FFFC` point to | `PLM_SETINT`, `PLM_EXIT` |

The test suite checks these hooks in sim6801, against a stand-in for the
ROM (the `mc10` suite), and on emulated machines with the real ROMs under
XRoar (`xroar-mc10`, `xroar-alice`): see [Testing].

# Running on a Psion Organiser II XP

The `psion` hooks run programs on a **Psion Organiser II XP**: an
HD6303X at 0.9216 MHz with 16K of RAM, a 2-line, 16-character display
and its own operating system in a 32K ROM. A program for it becomes an
**OPL procedure**: plmob3, a command of plm01's, makes it an OB3 file,
the form of a translated procedure that the Psion Comms Link transfers,
and the procedure runs the program wherever OPL has loaded it. Compile
with `--cpu 6303`, assemble, link twice with the ld01 script `psion.ld`
(at 0 and at `$0101`) and give both links to plmob3:

<!-- installed-paths
```
$ plmc01 --cpu 6303 -o hello.s hello.plm
$ as01 -o hello.o hello.s
$ ld01 -T0 -S@RUNTIME@/psion/psion.ld -L@RUNTIME@ -L@RUNTIME@/psion -o hello.lo -Cplm hello.o -lhooks -lplm
$ ld01 -T0x0101 -S@RUNTIME@/psion/psion.ld -L@RUNTIME@ -L@RUNTIME@/psion -o hello.hi -Cplm hello.o -lhooks -lplm
$ plmob3 -w -o HELLO.OB3 --opk HELLO.OPK hello.lo hello.hi
```
-->
<!-- source-paths -->
```
$ build/plmc01 --cpu 6303 -o hello.s hello.plm
$ as01 -o hello.o hello.s
$ ld01 -T0 -Sruntime/psion/psion.ld -Lruntime -Lruntime/psion -o hello.lo -Cplm hello.o -lhooks -lplm
$ ld01 -T0x0101 -Sruntime/psion/psion.ld -Lruntime -Lruntime/psion -o hello.hi -Cplm hello.o -lhooks -lplm
$ build/plmob3 -w -o HELLO.OB3 --opk HELLO.OPK hello.lo hello.hi
```
<!-- /source-paths -->

`make -C contrib TARGET=psion` builds the examples this way. plmob3's
options (also in its man page, `plmob3(1)`):

```
$ plmob3 --help
usage: plmob3 [options] low.s19 high.s19
  (the program linked by ld01 with its script psion.ld at 0 and at $0101)
  -o FILE       the OB3 file (default: NAME.OB3)
  -n NAME       the procedure's name (default: from -o, or from low.s19)
  -m BYTES      reserve BYTES after the program, for MEMORY (default 0)
  -s BYTES      give the program a stack of its own of BYTES (default 256;
                0: it runs on the operating system's, about 200 bytes)
  -w            wait for a key (OPL's GET) when the program ends
  --opk FILE    also write a datapak image (OPK) holding the procedure
  -h, --help    print this summary
  --version     print the version
```

Its errors are printed as `plmob3: message`, with exit status 1 (and
nothing written): for example `plmob3: hello.lo must be the program of
hello.lo linked $0101 higher (ld01 -T)` for the wrong files, or
`plmob3: bad procedure name "9x": up to 8 letters and digits, starting
with a letter`. If the two links differ in a way that isn't a 16-bit
address, it says `can't relocate the byte at $nnnn (only 16-bit
addresses can be)`; as01 doesn't make such code (an 8-bit operand must
be absolute), so this is a safety net.

**Loading with the Comms Link.** With the Comms Link plugged into the
Organiser's top slot and its PC program `CL` running in the directory
that holds `HELLO.OB3`, the Comms Link's `XTRECV:` procedure copies the
file into the Organiser, from the calculator (CALC) or an OPL
procedure; file type 3 is a procedure file, copied as it is
(the Comms Link manual, chapter 7.5,
<https://www.jaapsch.net/psion/mancomms.htm>; its menu's RECEIVE takes
only source text):

```
XTRECV:("HELLO","A:HELLO",3)
```

The procedure's name is its file name on the Organiser (here `HELLO`
in A:, the internal memory; `B:` or `C:` is a datapak). `-n` only names
it in an OPK image and gives the default OB3 file name.

**Running.** The procedure runs like any other: from the PROG menu (RUN,
then the name; MODE changes the device), from the calculator (`HELLO:`,
which then shows the result), or called by another procedure. Its value
is the program's exit status, as a floating-point number (0 when the
program simply ends, or what `EXIT` gives). OPL clears the display when
the procedure returns to a menu, so a program should end with
`CALL GETCH;`, or be made with `plmob3 -w`, whose procedure waits for a
key (OPL's GET) after the program. `contrib/hello.plm` made with `-w`
and run from the calculator leaves this on the display before the key:

```
25
!
```

(its last two lines: the display scrolls up on a newline at the
bottom), and this after it:

```
HELLO:
=0
```

**Datapak images.** `--opk FILE` also writes an OPK file: an image of an
8K datapak (16K or more for a bigger program) holding the procedure, the
format the Organiser Developer kit and emulators use. MAME runs it in a
slot: `mame psionxp -dpak1 HELLO.OPK` (slot B:), then PROG, RUN, MODE
for `RUN B:`, `HELLO`, EXE. The test suite runs its Psion programs so
(see [Testing]).

**How the procedure works.** OPL loads a procedure onto its language
stack (from whatever device it is on, A: included) each time it runs, at
an address that depends on what else is on the stack, so the program
can't be linked for one place. plmob3 finds its addresses by comparing
the two links: the bytes that differ are the 16-bit addresses (anything
else that differs is refused). The procedure's Q code is OPL's
QCO_RUN_ASSEM operator, which runs the machine code after it: a stub of
120 bytes (109 with `-s 0`), which finds its own address, adds the
program's to each address in a relocation table (a byte per address, the
distance from the one before, about 75 cycles each), calls the program
(`crtplm.o`'s `RT_START`), stores its exit status in the Q code after
the stub, and returns to OPL, which runs that Q code: (GET and) the
exit status, returned. An OB3 file is the program's size plus about one
byte per address plus 149 bytes (2 more with `-w`, 11 fewer with `-s 0`), and the
procedure's own variable space holds `-m` and `-s`. docs/DESIGN.md has
the design and its sources.

* **Memory:** the XP's RAM is `$2000`--`$5FFF`. The operating system's
  variables start at `$2000`, followed by its allocated cells (among
  them A:, the internal memory, with the procedures and files stored
  there), which grow upwards; OPL's language stack grows down from
  `$5F00`, and the processor's stack is `$5F00`--`$5FFF`. OPL keeps 256
  bytes free between the two. On an XP with nothing else stored, a
  procedure on a datapak can be about 14K: under MAME, a 12.5K OB3 file
  ran from B:, and a 15K one stopped with `OUT OF MEMORY IN B:BIG`. A
  procedure in A: also takes its size there, so it can be about half
  that. Page zero is the processor's and the operating system's
  (`$40`--`$DF`, and `$E0`--`$FF` for device drivers): no AT variables
  there.
* **MEMORY:** `-m BYTES` reserves that much right after the program, in
  the procedure's variable space, which OPL zeroes; without it MEMORY
  has no room.
* **The stack:** the program runs on a stack of its own, 256 bytes by
  default, in the procedure's variable space after MEMORY's bytes
  (`RT_STACKTOP` is 0: the hooks keep the stack plmob3's stub sets).
  Recursion and large REENTRANT frames need more: `-s BYTES` sets the
  size (the test suite's `deep`, 100 REENTRANT calls, uses `-s 1024`,
  and `bigframe`, six levels of frames of some 360 bytes, `-s 2560`). A
  program that overflows it overwrites MEMORY's bytes and then its own
  code. `-s 0` saves the 256 bytes of RAM and runs the program on the
  operating system's stack, where about 200 bytes are free: a program
  run from the PROG menu reads STACKPTR as 24545 (`$5FE1`), and the
  operating system's interrupts and services need some of what is left
  above `$5F00`. A program that goes deeper there overwrites OPL's
  language stack, and the Organiser stops with `TRAP` on its display
  until its battery is taken out (a cold start, which loses the stored
  data); under MAME, `deep` does that with `-s 0`.
* **Running and returning:** the program runs with interrupts enabled,
  as OPL does, and returns to the procedure when it ends, on `HALT`, or
  on `EXIT`, with interrupts enabled again. ON/CLEAR does nothing while
  it runs (OPL checks for it between Q codes), so a program that never
  ends can only be stopped by taking the battery out.
* **Vectors:** never use `--vectors`: the vector table is in ROM.
* **Output** goes to the display through the operating system's
  DP$EMIT, which wraps from the end of the top line to the bottom line
  and scrolls the display up on a newline at the bottom. `PUTCH(10)` is
  sent as CR and LF, so that a new line starts at its beginning, and
  `PUTDEC` ends its number so. DP$EMIT's control characters work too: 8
  backspace, 9 tab, 11 the cursor home, 12 clear the display, 13 the
  start of the line, 14 and 15 clear the top or bottom line, 16 the
  bell; 0 to 7 are the user-defined characters. `CLS` (`CLS: PROCEDURE
  EXTERNAL;`) clears the display and puts the cursor at the top left.
* **Input:** `GETCH` waits for a key with KB$GETK, from the operating
  system's keyboard buffer: EXE gives 13, DEL 8, ON/CLEAR 1, MODE 2, the
  arrows 3 to 6.
* **Interrupts:** the ROM's vectors jump through RAM vectors at
  `$2042`--`$2055`. `PLM_SETINT` puts the program's entry in the RAM
  vector of INTERRUPT 0 (SIO, the serial port), 1 (TOI, timer 1
  overflow), 3 (ICI, input capture) and 4 (IRQ1), keeping the old one,
  which `PLM_EXIT` puts back. 2 (OCI) and 6 (NMI) are the operating
  system's keyboard (every 50 ms) and clock (every second) interrupts,
  which the program must leave alone: their procedures are never
  installed. The keyboard interrupt resets the free-running counter
  every 50 ms, so timer 1 never overflows; what can raise the others
  depends on what is in the top slot.
* **TIME:** `RT_CYCLES100` is 92, for the E clock of 0.9216 MHz (the
  3.6864 MHz crystal divided by 4); `TIME(n)` waits n units of 90
  cycles, 97.7 µs each, longer by the keyboard interrupt's time unless
  interrupts are disabled. Under MAME, `TIME(100)` measured with the
  free-running counter (interrupts disabled) takes 9027 cycles, as
  sim6801's HD6303 counts them (the HD6301 data sheet's).

**What the hooks use from the operating system** (Technical Reference
Manual, <https://www.jaapsch.net/psion/tech.htm>: 5.1 calling services,
5.1.8 their numbers, 6.5.1 the variables, 7.6 and 8.3 the services):

| What | Used by |
|---|---|
| `SWI` followed by a byte, the service's number; services may change A, B, X and the scratch words `$41`--`$4C` | the hooks |
| DP$EMIT (16): the character in A to the display | `PUTCH`, `PUTDEC`, `CLS` |
| KB$GETK (72): waits for a key, returns it in B; keeps A and X | `GETCH` |
| `$2048`--`$2051`: BTA_SIO, BTA_TOI, BTA_OCI, BTA_ICI, BTA_1IQ, the RAM vectors | `PLM_SETINT`, `PLM_EXIT` |
| RTA_PC (`$A9`): OPL's program counter, at the QCO_RUN_ASSEM when the stub is called | the stub |

The test suite checks the hooks and plmob3's procedures in sim6801
against a stand-in for the operating system and OPL (the `psion`
suite), and on an emulated XP with its real ROM under MAME
(`mame-psionxp`): see [Testing].

# Running on an Epson HX-20

The `hx20` hooks run programs on an **Epson HX-20**: a portable computer
of 1983 with two HD6301 CPUs (the main one runs the programs; the slave
one drives the cassette interfaces, the printer and the serial ports), a
614.4 kHz E clock, 16K of RAM, a 20-character, 4-line LCD and 32K of ROM
with its operating system, BASIC and a monitor. A program for it becomes
a **cassette recording**: plmhx20, a command of plm01's, makes it a WAV
file that, played into the HX-20's external cassette input (EAR), its
BASIC's `LOADM` loads into memory, just as if the monitor's W command
had recorded it. Compile with `--cpu 6303` (the HX-20's CPUs are
HD6301s), assemble, link at `$0C40` with the ld01 script `hx20.ld`, and
give the S-records to plmhx20:

<!-- installed-paths
```
$ plmc01 --cpu 6303 -o hello.s hello.plm
$ as01 -o hello.o hello.s
$ ld01 -T0x0C40 -S@RUNTIME@/hx20/hx20.ld -L@RUNTIME@ -L@RUNTIME@/hx20 -o hello.s19 -Cplm hello.o -lhooks -lplm
$ plmhx20 -o hello.wav hello.s19
HELLO.BIN: $0C40-$0D96, entry $0C40; MEMSET &H0D97 or above
```
-->
<!-- source-paths -->
```
$ build/plmc01 --cpu 6303 -o hello.s hello.plm
$ as01 -o hello.o hello.s
$ ld01 -T0x0C40 -Sruntime/hx20/hx20.ld -Lruntime -Lruntime/hx20 -o hello.s19 -Cplm hello.o -lhooks -lplm
$ build/plmhx20 -o hello.wav hello.s19
HELLO.BIN: $0C40-$0D96, entry $0C40; MEMSET &H0D97 or above
```
<!-- /source-paths -->

(`contrib/hello.plm`; `make -C contrib TARGET=hx20` builds the examples
this way.) plmhx20 prints the tape file's name, the program's addresses,
its entry point and the lowest `MEMSET` address BASIC's `LOADM` loads it
under. Its options (also in its man page, `plmhx20(1)`):

```
$ plmhx20 --help
usage: plmhx20 [options] prog.s19
  (the program linked by ld01 with its script hx20.ld)
  -o FILE       the WAV file (default: NAME.wav, in lower case)
  -n NAME[.EXT] the file's name and type on the tape (default: from
                prog.s19, type BIN): up to 8 and 3 letters and digits
  -l            long gaps between the data blocks, where the tape
                may stop (by default the short gaps the monitor's W
                command writes)
  -q            don't print the program's addresses and MEMSET
  -h, --help    print this summary
  --version     print the version
```

Its errors are printed as `plmhx20: message`, with exit status 1: for
example `plmhx20: hello.s19: the program starts at $0A40, below $0C40:
the HX-20 hooks' stack is $0A40-$0C3F (link at $0C40 or above)` for a
program linked too low, or `plmhx20: bad file name "hello.basic": up to
8 letters and digits, a dot, up to 3`.

**Loading from BASIC.** Connect the PC's (or a cassette recorder's)
audio output to the HX-20's EAR socket (the white plug of Epson's
cassette cable; the user manual's chapter 6), with the volume high. Select BASIC on the
menu (2), reserve the memory with the address plmhx20 printed (it
protects the program from BASIC, and `LOADM` refuses to load anything
above it), and load and run the program while the recording plays:

```
MEMSET &H0D97
LOADM "CAS1:HELLO.BIN",,R
```

`CAS1:` is the external cassette (`CAS0:` the microcassette). The two
commas matter: `LOADM`'s form is `LOADM "file"[,[offset][,R]]`, and
after a single comma BASIC reads `R` as the offset (the variable R,
0), so `LOADM "CAS1:HELLO.BIN",R` loads the program but doesn't run it.
Without `,,R`, `LOADM` only loads it, and `EXEC &H0C40` runs it, again
as often as wanted. The program's output stays on BASIC's screen when it
returns, followed by BASIC's prompt, `>`. With a `MEMSET` address too
low for the program, `LOADM` stops with `BD Error`.
`MEMSET` must also leave room for MEMORY, if the program uses it (it
starts at the last address plus one); `MEMSET` is kept until the next
one or a cold start, so the program stays in memory between runs.

**Loading from the monitor.** The monitor (1 on the menu) loads it too,
but its R command checks the addresses against its A command's range
first, and its G command starts it:

```
A
0C40
0D96
0
/
R C,HELLO.BIN
G0C40
```

(A asks for T, the top address, L, the last, O, the offset, and E, the
entry point, each ended by RETURN; `/` ends it, here leaving E, which R
doesn't use.) `R C,HELLO.BIN,R` would start the program too, but with a
jump, so that it can't return; G calls it with a return address that is
its own breakpoint, so that when the program returns the monitor shows
`Break` and the registers, B holding the exit status (this is how the
ROM's code behaves; it wasn't seen on a machine). `B` returns to the
menu.

**The recording.** It is the file the monitor's W command records (the
Software Reference Manual's chapters 6 and 9; docs/DESIGN.md has the
details): a header block (`HDR1`, the name, the type `BIN`, which BASIC's
`LOADM` takes for a machine-language file by the type's fourth byte,
02), data blocks of 256 bytes holding the program in the binary load
module format (records of up to 64 bytes, each with its address and a
checksum, and a last one with the entry point) and an EOF block; each
block is recorded twice, with a CRC, between gaps of '1' bits (5 seconds
before and after the file). A '1' bit is a period of about 1.02 ms, a
'0' half that, so a recording takes some 19 seconds plus about 17
seconds per kilobyte of program (less if it has many zero bits);
contrib's `hello.wav` (343 bytes) is 23.9 seconds long (1 MB). The data blocks are separated by short gaps, as the
monitor's W command records them, which the HX-20 reads with its
recorder running throughout; `-l` records long ones (about a second),
where a recorder under the HX-20's remote control (REM) may stop, and
says so in the header.

* **Memory:** the RAM is `$0000`--`$3FFF` (the main CPU's I/O ports and
  the real-time clock take `$0000`--`$007F`): the operating system's I/O
  routines use `$0080`--`$04AF` (their work areas, the RAM vectors at
  `$0100`--`$011D` and a 260-byte system buffer), BASIC `$04B0`--`$0A3F`,
  and from `$0A40` up is the machine-language area, which BASIC keeps
  free below its `MEMSET` address (BASIC's programs and files are
  stored above it). `LOADM` loads only from `$0A40` up to `MEMSET`
  less 1. The hooks keep the bottom 512 bytes for the program's stack,
  so the program is linked at `$0C40`, the lowest address plmhx20
  accepts; it may be linked higher (the `obj` programs are tested at
  `$2000`), and must end by `$3FFF` (16K; plmhx20 refuses more). Page
  zero is the I/O ports', the clock's and the operating system's: no AT
  variables there.
* **MEMORY** starts right after the program (`hx20.ld` writes its .BSS
  as zeros, so that the recording covers everything up to there) and is
  free up to `MEMSET` less 1.
* **The stack:** the operating system's stack is the 51 bytes below
  `$04B0`, too few for a PL/M program, so the program runs on a stack of
  its own, `$0A40`--`$0C3F` (`RT_STACKTOP` is `$0C40`), and goes back to
  the caller's at the end. Recursion and REENTRANT frames of more than
  512 bytes in all (the test suite's `bigframe`) overwrite the bottom of
  the machine-language area and then BASIC's work area; hooks with a
  bigger stack (a copy with another `RT_STACKTOP`, the program linked
  that much higher) would need it.
* **Running and returning:** the program runs with interrupts enabled,
  as the operating system does, and returns to whatever called it
  (`LOADM ,,R`, `EXEC` or G) when it ends, on `HALT`, or on `EXIT`, with
  interrupts enabled again; BASIC ignores the exit status, the monitor
  shows it as B.
* **Vectors:** never use `--vectors`: the vector table is in ROM.
* **Output** goes to the virtual screen, the operating system's text
  screen whose window is the LCD's 20 × 4 characters (BASIC's screen),
  through its DSPSCR routine. `PUTCH(10)` is sent as CR and LF, so that
  a new line starts at its beginning, and `PUTDEC` ends its number so.
  The virtual screen's control characters work too: 5 clears to the end
  of the line, 8 deletes back, 9 tabs, 11 homes the cursor, 12 clears,
  13 goes to the start of the line, 26 clears to the end of the screen
  (and 1, 4, 6, 16 to 19 move the window and the like). `CLS`
  (`CLS: PROCEDURE EXTERNAL;`) clears the screen and puts the cursor at
  the top left.
* **Input:** `GETCH` waits for a key with KEYIN, from the operating
  system's key buffer (the CPU sleeps meanwhile): RETURN gives 13. The
  2-byte codes of the PF keys and others (KEYIN's `$FE` and a second
  byte) are skipped. BREAK isn't handled.
* **Interrupts:** the ROM's vectors jump through RAM vectors, a `JMP`
  each at `$0106` + 3n. `PLM_SETINT` puts a `JMP` to the program's entry
  in the RAM vector of INTERRUPT 0 (SCI: the serial link to the slave
  CPU, which the operating system uses for its cassette, printer, serial
  and sound routines, none of which the hooks call), 1 (TOF, timer
  overflow; the microcassette's counter uses it), 3 (ICF, input capture)
  and 6 (NMI), keeping the old one, which `PLM_EXIT` puts back. 2 (OCF)
  and 4 (IRQ1) are the operating system's keyboard scan and its clock,
  keyboard and power switch interrupts, which the program must leave
  alone: their procedures are never installed.
* **TIME:** `RT_CYCLES100` is 61, for the E clock of 614.4 kHz (the
  2.4576 MHz crystal divided by 4); `TIME(n)` waits n units of 60
  cycles, 97.7 µs each, longer by the operating system's interrupts
  unless they are disabled. sim6801's HD6303 counts 60, 600, 6000 and
  15000 cycles for `TIME(1)`, `TIME(10)`, `TIME(100)` and `TIME(250)`.

**What the hooks use from the operating system** (the Software
Reference Manual, 14.2 the jump table, 14.3 the ROM vectors, 14.5 the RAM
vectors, 2.12 KEYIN, 15.4 the virtual screen's control codes; the
Operation Manual's appendix A, the memory map):

| What | Used by |
|---|---|
| DSPSCR (`$FF4F` in the jump table, `JMP $DFF1`): the character in A to the virtual screen | `PUTCH`, `PUTDEC`, `CLS` |
| KEYIN (`$FF9A`): waits for a key, returns it in A (`$FE`: a 2-byte code, the second in B); keeps X | `GETCH` |
| `$0109`--`$011D`: the RAM vectors of SCI, TOF, OCF, ICF, IRQ1, SWI and NMI (a `JMP` each) | `PLM_SETINT`, `PLM_EXIT` |

Those addresses are the same in the ROM versions 1.0 and 1.1. The test
suite checks the hooks and plmhx20's recordings in sim6801 against a
stand-in for the ROM (the `hx20` suite), and on hex20
(https://github.com/kobolt/hex20), an emulator of the whole HX-20 with
its cassette interface, with the real ROMs, 1.0 and 1.1 (the `hex20`
suite; see [Testing]). Nothing has run on a real HX-20 yet; MAME's
`ehx20` (0.289) doesn't reach the menu, and doesn't connect its
cassette input at all.

**Checked on hex20.** With the ROMs and a recording, hex20 runs what a
user would do: BASIC, `MEMSET` with the address plmhx20 printed
(`&H0D97` for `contrib/hello.plm`), `LOADM "CAS1:HELLO.BIN",,R`, the
recording played into the cassette input. BASIC shows `Searching` and
`Found: HELLO    BIN`, loads the blocks and calls the program, which
runs on its own stack and returns to BASIC, whose prompt, `>`, follows
its output. `contrib/hello.plm` leaves this on the LCD (the 1 and 4
have scrolled off the top):

```
9
16
25
!>
```

and the hx20 tests' `hello` (`CLS`, `PUTDEC`, a message, lower case,
then `EXIT(42)`, which BASIC ignores):

```
0
65535
PL/M ON AN HX-20
az!>
```

So far that has shown: the recordings load, with short and long gaps,
at `$0C40` and at `$2000`; `LOADM` runs them with `,,R`, refuses a
`MEMSET` too low (`BD Error`), and `EXEC` runs a loaded program;
`PUTCH`, `PUTDEC` and `CLS` through DSPSCR; `GETCH` through KEYIN, with
RETURN as 13 and PF1 (`$FE $F1`) skipped; STACKPTR within the program's
stack; MEMORY after the program; an INTERRUPT 1 procedure (the timer's
overflow) counting 20 overflows while the operating system's interrupts
go on, and its RAM vector put back; and 30 of the `run` programs and the
two `obj` programs printing just what they print in sim6801. Not yet
tried there: the monitor's A, R and G, NMI, SCI and ICF procedures,
`TIME`'s length (hex20 mis-executes the HD6301's BRN, which `TIME`'s
loop uses: see docs/DESIGN.md), and programs with `DEC` (hex20 has no
DAA).

# Generated code

Since M3, plmc01 writes MC6801 assembly for as01 (mc6801-tools 2.3.0 or
later): one object module per source file, which ld01 links with the
start-up code, the runtime and the hooks. By default it uses only
MC6801/6803 instructions, so it runs on the HD6301/6303 too; with
`--cpu 6303` (M6) it uses the HD6301's own instructions where they pay
(see [HD6301/6303 code]). REENTRANT and INTERRUPT procedures and
`--vectors` came with M4.

## Layout

Every module is written as as01 source in this order:

```
        .TEXT
        EXPORT  PLM_MAIN              ; (main module) and each PUBLIC name
PLM_MAIN                              ; main module: INITIAL AT copies,
        ...                           ;   then the statements
        RTS
P_PROC1                               ; each procedure (a REENTRANT one after
        ...                           ;   its frame's EQUs), its PUBLIC entry
RT_INT4                               ; interrupt entries (main module)
        ...
V_D     FCB     ...                   ; DATA variables, INITIAL AT templates
        .DATA
V_X     RMB     1                     ; RT_MAINS, RT_CC, RT_RES, then all the
V_G     FCB     ...                   ;   variables in declaration order
V_A     EQU     V_G+1                 ; AT aliases and fixed addresses
        IMPORT  __end                 ; MEMORY, if used
        .TEXT
L12     FCB     ...                   ; constant lists
        LOC     15                    ; --vectors: the vector table
        FDB     ...
        .TEXT
        IMPORT  PUTDEC                ; EXTERNAL procedures and labels, runtime
        .BSS                          ;   and hook routines used
        IMPORT  RT_CDST               ; MOVE, INITIAL AT a number, interrupt
        END                           ;   entries that save RT_COPY's words
```

* **Startup:** execution starts at `RT_START` in `crtplm.o`, which the
  linker puts at the `-T` address. It sets the stack (unless `RT_STACKTOP`
  is 0), calls `PLM_MAIN`, and jumps to `PLM_EXIT` with status 0 (see
  [How a program is linked]). There is no direct page register to set up:
  the 6801's direct addressing always reaches page zero, and as01 uses it
  by itself for any address in `$0000`--`$00FF` it knows, such as a
  variable `AT` a page-zero address.
* **Variables** all go in `.DATA`, after the code of every module, the
  runtime and the hooks: `RT_MAINS` (for a GOTO out of a procedure) and
  the flags `RT_CC` and `RT_RES`, when used, then each variable in
  declaration order, `RMB` or, with INITIAL values, `FCB`/`FDB`; the
  `EQU`s of AT variables come after all the storage, so an alias may
  cover several variables. ld01 stores `.DATA`'s `RMB` space as zeros, so
  the variables are part of the S-record image and start as 0, as in
  plm09. None of them go in `.BSS`, which ld01 neither stores nor clears
  (a variable there would start with whatever was in memory), and which
  would separate variables an alias may span; the only `.BSS` words are
  the runtime's own (`RT_ENTRYS`, `RT_CDST`, ...), which it writes before
  reading.
* **Runtime routines:** ld01 links each routine of `libplm.a` only if a
  module IMPORTs it. For a typical small program the code is a few hundred
  bytes, and the start-up code and runtime routines a few dozen.

## The vector table

With `--vectors`, the main module also has the 6801's vector table,
`$FFF0`--`$FFFF`, as eight words under location counter 15: the entries
of its INTERRUPT procedures, `RT_START` (in `crtplm.o`) for reset, and 0
for the others, SWI's included. For the program of [Example
(REENTRANT and INTERRUPT)](#example-reentrant-and-interrupt):

```
; vectors: SCI, timer overflow, output compare, input capture, IRQ, SWI, NMI, reset
        LOC     15
        FDB     0,0,0,0
        FDB     RT_INT4,0,0,RT_START
        .TEXT
```

ld01's default layout would put location counter 15 with the data, so
link with the script `vectors.ld` from the runtime directory, which
places it at `$FFF0`. It is ld01's default layout (`ld01 -P`) with that
section added and `OUTPUT_FORMAT(srec)`: ld01 writes S-records itself,
with each section at its address, where an a.out file would have to fill
the gap between the data and `$FFF0`. `-T` still sets the code's address,
and the script checks that the table is 16 bytes:

<!-- installed-paths
```
ld01 -T0x0100 -S@RUNTIME@/vectors.ld -L@RUNTIME@ -L@RUNTIME@/sim -o prog.s19 -Cplm prog.o -lhooks -lplm
sim6801 --io 0xFF00 --reset prog.s19
```
-->
<!-- source-paths -->
```
ld01 -T0x0100 -Sruntime/vectors.ld -Lruntime -Lruntime/sim -o prog.s19 -Cplm prog.o -lhooks -lplm
sim6801 --io 0xFF00 --reset prog.s19
```
<!-- /source-paths -->

(`--reset` starts sim6801 at the reset vector, as the 6801 starts; add
`--rom 0xFFF0` to make the vectors ROM, as on a real board, where only
the table fills them.) A program built this way can still be loaded into
RAM and started at its S9 address, since `PLM_SETINT` installs the
interrupt entries too.

## Example

The program from [Building] compiles to (in part):

```
; 6: DO WHILE I <= 10;
L1
        LDAB    V_I
        CMPB    #$0A
        LBHI    L2
; 7: TOTAL = TOTAL + I;
        LDAB    V_I
        CLRA
        PSHB
        PSHA
        LDD     V_TOTAL
        TSX
        ADDD    0,X
        PULX
        STD     V_TOTAL
; 8: I = I + 1;
        LDAB    V_I
        ADDB    #$01
        STAB    V_I
        LBRA    L1
L2
```

Each statement is preceded by its source line as a comment, which makes the
listing (`as01 -l`) and simulator traces (`sim6801 -t`) easy to follow.

## Example (REENTRANT and INTERRUPT)

```
EX: DO;
PUTDEC: PROCEDURE (N) EXTERNAL; DECLARE N ADDRESS; END PUTDEC;
DECLARE TICKS ADDRESS;
FACT: PROCEDURE (N) ADDRESS PUBLIC REENTRANT;
    DECLARE N BYTE;
    IF N <= 1 THEN RETURN 1;
    RETURN N * FACT(N - 1);
END FACT;
TICK: PROCEDURE INTERRUPT 4;
    TICKS = TICKS + 1;
END TICK;
CALL PUTDEC(FACT(8));
END EX;
```

compiles to (in part; comments added after `;;`):

```
PLM_MAIN
        LDX     #RT_INT4                ; install the IRQ handler
        LDAB    #4
        LBSR    PLM_SETINT
; 12: CALL PUTDEC(FACT(8));
        LDAB    #$08                    ;; the argument, as a BYTE
        PSHB
        LBSR    P_FACT
        INS                             ;; dropped; the result is in D
        ...

; procedure FACT (REENTRANT)
V2_N    EQU     2                       ;; above the return address
P_FACT                                  ;; (no variables: no room made)
; 6: IF N <= 1 THEN RETURN 1;
        TSX
        LDAB    V2_N,X
        CMPB    #$01
        LBHI    L1
        LDD     #$0001
        RTS
L1
; 7: RETURN N * FACT(N - 1);
        TSX
        LDAB    V2_N,X
        SUBB    #$01
        PSHB
        LBSR    P_FACT
        INS
        PSHB                            ;; the right operand, pushed:
        PSHA
        TSX
        LDAB    V2_N+2,X                ;; so N is 2 bytes further
        CLRA
        PULX
        LBSR    RT_MUL16
        RTS

; PUBLIC FACT: called by its name with the EXTERNAL convention
FACT
        TSX
        LDAB    3,X                     ;; the low byte of the word
        PSHB
        LBSR    P_FACT
        INS
        RTS

; IRQ interrupt: procedure TICK (INTERRUPT 4, vector $FFF8)
RT_INT4
        LBSR    P_TICK
        RTI                     ; restores the registers: interrupts enabled again
```

## Conventions

* **Registers:** a BYTE value is computed in B and an ADDRESS value in D
  (A undefined for a BYTE). A BYTE is widened with `CLRA` only where a
  16-bit value is needed (a constant is loaded as a word straight away).
  X is a scratch register: nothing is kept in it from one operand to the
  next. The 6801 has no Y, U or DP register.
* **Binary operators:** the right operand is evaluated first and pushed
  (`PSHB`, or `PSHB` / `PSHA` for a word, which leaves it high byte first
  in memory), then the left one into B or D. The 6801 has no `n,S`
  addressing, so the two are combined through X: `TSX` (X = S + 1, the
  address of the byte pushed last), then `op 0,X` (`ADDB 0,X`,
  `ADDD 0,X`, ...), and the operand is dropped with `INS` (a byte) or
  `PULX` (a word), which leave A, B and CC alone. When the right operand
  is a constant or a variable of the right size, it's used directly as the
  instruction operand instead (`ADDB V_I`, `CMPB #$0A`). The order
  matters: the flags (see [The flags: CARRY, ZERO, SIGN, PARITY, SCL, SCR
  and DEC](#flags)) are those of the last operation evaluated, and the
  `fuzz` suite's model follows it.
* **Stack depth:** the code generator counts the bytes the code of each
  statement has pushed at every point (operands, arguments, saved
  values); every statement starts and ends with none. A byte pushed *k*
  bytes before the last one is at `k,X` after `TSX`, and so are a
  REENTRANT procedure's variables, at their offset in the frame plus the
  depth (see below).
* **Comparisons:** BYTE compares are `CMPB`; ADDRESS compares are `SUBD`
  (the 6801 has no `CMPD`; the difference in D isn't needed afterwards).
  They use the unsigned branches `BLO`, `BHS`, `BHI`, `BLS`, `BEQ` and
  `BNE`.
  * In an `IF` or `WHILE`, the code branches straight on the comparison.
  * As a value, a comparison produces `$FF` or `$00` in B
    (`Bcc Lt` / `CLRB` / `BRA Le` / `Lt LDAB #$FF`).
  * Statement-level control flow uses as01's long branches (`LBHI`,
    `LBRA`, ...), which it makes short branches when the target is in
    reach, so there's no limit on the size of a block.
* **Iterative DO:**
  * The start value is stored in the index.
  * At the top of the loop the index is compared with the limit, which is
    re-evaluated there (`LBHI`/`LBLO` to the exit).
  * After the body the step is added with `ADDB`/`ADDD`, and the result
    stored. `LBCC` goes back to the top; a carry means the addition wrapped,
    and the loop ends (`STAB`/`STD` leave C alone).
* **DO CASE:** a table of the cases' addresses (`FDB Lcase`), which ld01
  relocates (the 6801 has no PC-relative addressing). A BYTE selector is
  range-checked with `CMPB #n` / `LBHS` past the block, and added twice to
  the table's address with `LDX #table` / `ABX` / `ABX`; an ADDRESS
  selector with `SUBD #n` / `LBHS`, then `ASLD` / `ADDD #table+2n` (which
  gives table + 2 × selector) and X = D. Then `LDX 0,X` / `JMP 0,X`. Each
  case but the last ends with `LBRA` past the block.
* **X = D** is `PSHB` / `PSHA` / `PULX`, and D = X `PSHX` / `PULA` /
  `PULB`: the 6801 has no `TFR`, and the stack, unlike a scratch word,
  is safe from interrupts.
* **GOTO:**
  * Every statement leaves the stack as it found it, so a GOTO within a
    procedure, or within the main program, is just `LBRA`.
  * If any GOTO leaves a procedure, `PLM_MAIN` saves its stack pointer in
    `RT_MAINS` on entry (`STS RT_MAINS`). Such a GOTO is
    `LDS RT_MAINS` / `LBRA label`, which discards the return addresses and
    intermediate values of the calls it leaves.
* **Array elements:** indexed addressing on the 6801 is only `n,X` with
  `n` from 0 to 255, and there is no `D,X`.
  * *Constant subscript:* the element is an ordinary operand, `V_A+6`
    (extended addressing, or direct in page zero).
  * *Computed BYTE subscript, elements of 1 to 4 bytes:* the subscript in
    B is added to the array's address with `ABX` once per byte of an
    element: `LDAB V_I` / `LDX #V_TABLE` / `ABX` / `ABX`, then `LDD 0,X`.
  * *Other computed subscripts:* the byte offset is computed in D (a BYTE
    subscript times another element size with `LDAA #size` / `MUL`, an
    ADDRESS one with `ASLD` for a power of two, otherwise `LDX #size` and
    `RT_MUL16`), the address added with `ADDD #V_A`, and X = D.
  * *Storing to a computed element:* the value is pushed first, X is
    formed, and the value is pulled (which leaves X alone) and stored
    through X.
* **BASED variables:**
  * The base is loaded into X (`LDX V_P`), and the variable is used as
    `0,X` or `k,X`, so a store needs no extra registers. An offset over 255
    is added to the base in D (`LDD V_P` / `ADDD #k`, X = D; a store
    saves its value around that).
  * Computed subscripts go as for arrays, with `LDX V_P` or `ADDD V_P` in
    place of the array's address.
* **Dot operator:**
  * `LDD #V_X+k`, `LDD V_P` / `ADDD #k` for a BASED variable, the
    element's address in D for a computed subscript.
  * Constant lists become `FCB` data after the procedures.
* **INITIAL and DATA:**
  * INITIAL variables are emitted as `FCB`/`FDB` in
    `.DATA`, so the values are part of the load image. The rest of a partly
    initialized variable is `RMB`.
  * INITIAL AT a number has its values in a template among the code, which
    `PLM_MAIN` copies to the address with `RT_COPY` before anything else
    (`LDD #M_X` / `STD RT_CDST` / `LDX #template` / `LDD #n` /
    `JSR RT_COPY`), then it stores any initial addresses.
  * DATA variables are emitted the same way, among the code.
  * Addresses become label expressions such as `FDB V_TABLE+2`.
* **AT:** a variable declared `AT` gets no storage: its label is an `EQU`,
  `M_X EQU $FF00` for a fixed address or `V_X EQU V_BUFFER+1` for an alias.
  `M_X` is used as a plain absolute operand.
* **Structures:**
  * A member reference whose subscripts are all constants is a fixed
    location, `V_X+offset` (structure subscript × structure size + member
    offset + member subscript × member size), and is used directly as an
    operand.
  * Computed subscripts are scaled as array subscripts are (`MUL` for a
    BYTE subscript, shifts or `RT_MUL16` for an ADDRESS one); two computed
    subscripts are added on the stack (`TSX` / `ADDD 0,X`), and the
    member's offset is folded into the address (`ADDD #V_X+offset`).
  * BASED structures and the dot operator use the same paths as arrays.
* **HIGH, LOW, DOUBLE:** `LOW` is just its argument (the low byte is in
  B), `HIGH` is `TAB` (or `CLRB` for a BYTE), `DOUBLE` is `CLRA` for a
  BYTE.
* **SHL, SHR, ROL, ROR:** a constant count gives straight-line code:
  `ASLB` or `ASLD`, `LSRB` or `LSRD` per bit, a whole byte moved with
  `TBA`/`CLRB` or `TAB`/`CLRA` when a 16-bit count is 8 or more, and a
  rotate as `TBA` / `ASLA` / `ROLB` (or `LSRA` / `RORB`), going the
  shorter way round. A computed count is pushed and counted down with
  `TSX` / `DEC 0,X`.
* **The flags:** when a program uses them, every `+`, `-`, `PLUS`, `MINUS`,
  `SCL`, `SCR` and `DEC` is followed by `ROL RT_CC`, which shifts the carry
  into bit 0 of that byte without touching A or B (for a BYTE operation in
  a program that uses `DEC`: `TPA` / `STAA RT_CC`, keeping the half carry
  in bit 5 too: the 6801's CC has H in bit 5 and C in bit 0, as the
  6809's), and, if `ZERO`, `SIGN` or `PARITY` is used, by a store of the
  result in `RT_RES` (a BYTE twice).
  * PLUS is `LSR RT_CC` (the carry back into C) and `ADCB`, plus `ADCA` on
    the high bytes for ADDRESS (the 6801 has no 16-bit add with carry);
    MINUS uses `SBCB`/`SBCA`.
  * SCL and SCR are `LSR RT_CC` and then `ROLB`(+`ROLA`) or (`RORA`+)`RORB`
    per bit. A computed count is counted down on the stack with `INC` and
    `DEC`, which leave C alone (the 6801's `TST` clears it).
  * DEC puts the kept carry and half carry into CC, leaving I alone
    (`TPA` ... `TAP`), and uses `DAA` on A.
  * `CARRY` is `LDAB RT_CC` / `ANDB #1` / `NEGB`; `ZERO` is `LDD RT_RES` /
    `SUBD #1` (which borrows only for 0) / `LDAB #0` / `SBCB #0`; `SIGN`
    is `LDAB RT_RES` / `ASLB` / `LDAB #0` / `SBCB #0` (the 6801 has no
    `SEX`; `LDAB` leaves C alone); and `PARITY` a call of `RT_PARITY`.
* **Other built-ins:**
  * `STACKPTR` is read with `TSX` / `DEX` and D = X (`TSX` gives S + 1),
    and set with X = D, `INX`, `TXS` (which makes S = X − 1); see
    [MEMORY and STACKPTR].
  * `MOVE` evaluates the count, the source and the destination, in that
    order, stores the destination in `RT_CDST` (imported under `.BSS`),
    and calls `RT_COPY` with the source in X and the count in D.
  * `TIME` calls `RT_TIME` with the count in B.
  * Like every runtime routine, `RT_COPY`, `RT_TIME` and `RT_PARITY` are
    linked only when a module uses them.
* **Multiplication and division:** BYTE × BYTE uses the 6801's `MUL`
  (`TBA`, then the right operand in B). All other multiplications call
  `RT_MUL16` with the left operand in D and the right in X (the product
  is the same either way round, and a pushed right operand comes back
  with one `PULX`); divisions and `MOD` call `RT_DIV16` with the left
  operand in X and the right in D (quotient in D, remainder in X, which
  `MOD` moves to D).
* **Procedure calls:** arguments are stored in the procedure's fixed
  parameter locations and the procedure is called with `LBSR` (as01 makes
  it a `BSR` when in reach, a `JSR` otherwise). If an argument itself
  contains a call, all arguments are evaluated and pushed first, then
  pulled and stored. That makes `F(1, F(2, 3))` work even though `F` has
  only one set of parameter locations. A procedure returns with `RTS`
  (only one, if it ends with `RETURN`).
* **EXTERNAL calls** follow the hook ABI (see [Calling convention for
  EXTERNAL procedures]): each argument pushed as a word (`PSHB` /
  `PSHA`), the last one also in D, `JSR NAME` (an `LBSR` to an imported
  name), and one `PULX` per argument afterwards, which leaves the result
  in B or D alone.
* **REENTRANT procedures** keep their parameters and variables in a frame
  on the hardware stack, with no frame pointer (the 6801 has no register
  to spare for one):
  * *The frame:* the caller pushes the arguments in their declared widths
    (`PSHB`, or `PSHB` / `PSHA`), the first one deepest, and calls; the
    procedure makes room for its variables (`PSHX` per two bytes and
    `DES` for an odd one, up to 16 bytes; otherwise S − n computed with
    `TSX`, `SUBD #n`, `TXS`). Between statements, `TSX` gives X = S + 1,
    and from there the variables are at offsets 0 up, in declaration
    order, then the return address, then the arguments, the last one
    nearest. Each variable's offset is an `EQU` before the procedure
    (`V2_N EQU 2`).
  * *Access:* a variable is `TSX` and `op V2_N+d,X`, where *d* is the
    stack depth at that point (the bytes the statement has pushed since),
    so the same variable has different offsets in different places. A
    variable used as the right operand is used in place, as a static one
    is. Indexed offsets stop at 255: further into a big frame, X is
    computed instead (`TSX`, D = X, `ADDD #V2_N+d`, X = D, with D, and CC
    when needed, saved around it), then `op 0,X`. An element with a BYTE
    subscript is `TSX` / `ABX` and `op V2_A+d,X`; the address of a frame
    variable (the dot operator) is S + 1 + its offset + *d*, computed the
    same way.
  * *Return:* the result is computed in B or D, the variables dropped
    (`PULX` / `INS`, which leave D alone, up to 16 bytes; otherwise S + n
    computed with D saved on the way), and `RTS`. The caller drops the
    arguments the same way.
  * *EXTERNAL calls* from a REENTRANT procedure need nothing special: the
    hook's arguments are pushed and counted in the depth like any others,
    and there is no frame register for a hook to change.
  * A GOTO out of a REENTRANT procedure resets S from `RT_MAINS`, which
    discards its frame with everything else.
* **INTERRUPT procedures** are ordinary (static) procedures, entered from
  an entry routine `RT_INTn` written after the procedures. The 6801
  stacks every register on any interrupt, so the routine saves only what
  lives in memory: the flags `RT_CC` and `RT_RES`, if the program uses
  them, and `RT_COPY`'s words `RT_CDST`, `RT_CSRC` and `RT_CEND`, if the
  procedure may MOVE (it, a procedure it calls, or any EXTERNAL procedure
  one of them calls has a MOVE); it pushes them, calls the procedure,
  pulls them back and returns with `RTI`. `PLM_MAIN` installs each one
  with `LDX #RT_INTn` / `LDAB #n` / `JSR PLM_SETINT`. A CALL of an
  interrupt procedure is followed by `CLI`, and `HALT` by `CLI` before
  `JMP PLM_HALT` in a module with INTERRUPT procedures; `ENABLE` and
  `DISABLE` are `CLI` and `SEI`.
* **Label names:** PL/M names can't contain `_`, so these labels never clash
  with yours:

  | Label | Meaning |
  |---|---|
  | `V_X` | variable `X` of the program |
  | `Vn_X` | variable or parameter `X` of nested scope *n* |
  | `M_X`, `Mn_X` | variable `X` declared `AT` a fixed address |
  | `P_X`, `Pn_X` | procedure `X` |
  | `G_X`, `Gn_X` | statement label `X` (in scope *n*) |
  | `Lnnn` | compiler-generated label |
  | `RT_*` | runtime routine or data |
  | `PLM_*` | entry point the hooks provide (`PLM_MAIN`: the main program) |
  | `__end` | ld01's end of the program's data: `MEMORY` |
  | `X` | `EXTERNAL` procedure `X`, or the EXTERNAL-style entry of `PUBLIC` procedure `X` |

* **PUBLIC entries:** after a PUBLIC procedure's code, plmc01 writes an
  entry under its name that takes EXTERNAL-style arguments (words on the
  stack, the last one 2 bytes above the return address). For an ordinary
  procedure it stores them in the parameters and jumps to the procedure,
  whose `RTS` returns to the caller (comments added):

  ```
  ; PUBLIC ADD3: called by its name with the EXTERNAL convention
  ADD3
          TSX
          LDAB    7,X             ; A (BYTE), the first argument
          STAB    V1_A
          LDD     4,X             ; B (ADDRESS)
          STD     V1_B
          LDAB    3,X             ; C (BYTE), the last
          STAB    V1_C
          LBRA    P_ADD3
  ```

  For a REENTRANT procedure it pushes them again in their declared widths
  (X, from one `TSX`, stays put while it pushes), calls the procedure,
  drops them and returns: see [Example (REENTRANT and
  INTERRUPT)](#example-reentrant-and-interrupt).

* **Imports and exports:** each module EXPORTs `PLM_MAIN` (main module
  only), its PUBLIC procedures and PUBLIC labels, and IMPORTs, at the end,
  every name it uses but doesn't define: EXTERNAL procedures and labels
  and runtime and hook routines under `.TEXT`, `RT_CDST` (and the
  interrupt entries' `RT_CSRC` and `RT_CEND`) under `.BSS`,
  and `__end` (MEMORY) under `.DATA`, each under the location counter
  that defines it, as ld01 wants (see [What a hooks file must define]).
  No as01 option is needed for undefined names (the tests assemble
  without `-u`).

## HD6301/6303 code

The Hitachi HD6301 (and the HD6303, the same processor without the
internal ROM) runs every MC6801 instruction, so plmc01's default output
runs on it unchanged. `--cpu 6303` (or `6301`) is an **optimization**
for programs that only run on one, such as the Psion Organiser II's
(M7): the code then uses the HD6301's own instructions where they make it
shorter or faster, and the module starts with as01's `CPU 6301`
directive, so it assembles without `as01 -c 6301`:

```
; generated by plmc01 from flags.plm (main module, for as01 and ld01)
        CPU     6301            ; the HD6301/6303's instructions too
        .TEXT
```

as01 records the processor in the object (`objdump01 -h` shows
`CPU hd6301`), and ld01 marks the executable for the HD6301 when any of
its modules is; it links such a module with the runtime and the hooks,
which are MC6801 code (the HD6301 runs them), and with modules compiled
for either processor, without a message. In sim6801, such a program needs
`-c 6303` (`-c 6301`): under the default MC6801 an HD6301 instruction is
an illegal opcode (exit status 125).

* **`XGDX`** (exchange D and X; 1 byte, 2 cycles) replaces the 6801's
  moves through the stack (X = D as `PSHB`/`PSHA`/`PULX`, D = X as
  `PSHX`/`PULA`/`PULB`: 3 bytes, 12 or 11 cycles on the HD6303) wherever
  the other register's old value isn't needed: an element's address from
  D (computed subscripts), the operands of `/` and `MOD` (X = left, D =
  right) and `MOD`'s remainder, an address in a REENTRANT frame (`.X`),
  STACKPTR, an ADDRESS DO CASE selector. Twice in a row it keeps D: X =
  S + 1 + offset for a REENTRANT variable past 255 bytes (`TSX`, `XGDX`,
  `ADDD #offset`, `XGDX`), a BASED variable's constant offset past 255
  (`LDX base`, `XGDX`, `ADDD #offset`, `XGDX`), and a frame of more than
  12 bytes made or dropped with a computed S (`TSX`, `XGDX`,
  `SUBD`/`ADDD #n`, `XGDX`, `TXS`: 7 bytes and 9 cycles, keeping the
  result in D, where the 6801 code pushes and pulls two bytes at a time
  up to 16 bytes and needs 11 to 17 bytes beyond).
* **`AIM`, `OIM`, `EIM`** (AND, OR, exclusive-OR an immediate mask into a
  byte of memory) for an assignment `V = V AND constant` (`OR`, `XOR`;
  the constant may come first), where V is the same variable, element or
  member on both sides (with no procedure call in a subscript): one
  instruction per byte that changes (an ADDRESS ANDed with `0FF00H`
  changes one), with no accumulator, where the 6801 code loads, combines
  and stores (and, for a computed subscript, computes the address twice).
  These instructions have only direct and indexed forms: a variable AT a
  page-zero address is used directly (`OIM #$10,M_PORT2`, the on-chip
  ports), any other through X, as the 6801 code reaches it (`LDX #V_X`,
  `TSX` for a REENTRANT variable, the base for a BASED one, the element's
  address). An ADDRESS variable reached by `LDX #` whose two bytes both
  change is left to the 6801 code, which is faster there.
* **`TIM`** (test the bits a mask selects) for `IF` and `WHILE` conditions
  `(V AND constant) <> 0` and `= 0` (either way round), when the
  constant's bits are in one byte of V, and `V AND constant` alone (its
  bit 0, as `IF` tests), except for a variable reached by `LDX #`, where
  `LDAB`/`ANDB`/`LSRB` is as short.

AND, OR and XOR don't change PL/M's flags (see [The flags: CARRY, ZERO,
SIGN, PARITY, SCL, SCR and DEC](#flags)), so the memory forms keep them
as the 6801 code does. `SLP` isn't used: `HALT` is the hooks' `PLM_HALT`
(see [The hooks provided]), and a hooks library for an HD6303 machine
may sleep there if that is what stopping means on it.

For this program,

```
FLAGS: DO;
DECLARE PORT2 BYTE AT (3), (MODE, I) BYTE, V(8) BYTE, W ADDRESS;
PORT2 = PORT2 OR 10H;
MODE = MODE AND 0FEH;
V(I) = V(I) XOR 80H;
IF (MODE AND 4) <> 0 THEN W = W MOD 10;
END FLAGS;
```

`plmc01 --cpu 6303` writes (statements' comments left out)

```
PLM_MAIN
        OIM     #$10,M_PORT2
        LDX     #V_MODE
        AIM     #$FE,0,X
        LDAB    V_I
        LDX     #V_V
        ABX
        EIM     #$80,0,X
        LDX     #V_MODE
        TIM     #$04,0,X
        LBEQ    L1
        LDD     V_W
        XGDX
        LDD     #$000A
        LBSR    RT_DIV16
        XGDX
        STD     V_W
L1
        RTS
```

where the default MC6801 code is 22 bytes longer (64 bytes against 42): `LDAB M_PORT2`,
`ORAB #$10`, `STAB M_PORT2` for the first line, the element's address
computed twice around a `PSHB`/`PULB` for the third, `LDAB`/`ANDB`/
`CMPB #$00` for the test, and `PSHB`/`PSHA`/`PULX` and `PSHX`/`PULA`/
`PULB` for the `XGDX`s.

**What it gains**, in bytes of the module's code (`.TEXT`, as
`objdump01 -h` gives it) and in cycles (`sim6801 --cycles`, the whole run
with the runtime and hooks): the default output on the MC6801 and on the
HD6303 (`sim6801 -c 6303`), and the `--cpu 6303` output on the HD6303:

| Program | Bytes, 6801 code | Bytes, `--cpu 6303` | Cycles, MC6801 | Cycles, 6801 code on HD6303 | Cycles, `--cpu 6303` on HD6303 |
|--------------------------|---------:|---------:|---------:|---------:|---------:|
| `reentrant` | 1223 | 1160 | 160240 | 136430 | 134312 |
| `bigframe` | 2056 | 1522 | 111112 | 101574 | 59040 |
| `muldiv` | 480 | 442 | 11272 | 10366 | 10182 |
| `arith` | 506 | 506 | 1390 | 1367 | 1367 |
| `structs` | 1453 | 1401 | 20810 | 19506 | 17586 |
| `arrays` | 1036 | 1028 | 21009 | 19725 | 19555 |
| `offsets` | 944 | 900 | 7125 | 6588 | 5978 |
| `loops` | 782 | 782 | 15599 | 15116 | 15116 |
| `bitops` | 1638 | 1201 | 6051 | 5585 | 4108 |
| fuzz, average of 200 | 3475 | 3209 | 48857 | 43388 | 39898 |
| fuzz, outer level (112) | 3127 | 3050 | 38983 | 35210 | 34711 |
| fuzz, in a frame (31) | 3260 | 3167 | 75969 | 63983 | 63419 |
| fuzz, behind `PAD` (57) | 4275 | 3545 | 53512 | 48258 | 37297 |

`reentrant` and `bigframe` are REENTRANT procedures (`bigframe`'s frames
are past 255 bytes), `muldiv` and `arith` arithmetic, `structs`,
`arrays` and `offsets` computed subscripts, `bitops` the bit operations;
the fuzz suite's programs are averaged over seeds 1–200 (those behind
`PAD` have their scalars partly or wholly past 255 bytes). Programs
without frames, `/`, `MOD` or bit operations on variables, such as
`arith` and `loops`, are the same either way: the HD6303's shorter
counts for many 6801 instructions are what they gain.

# Inspecting the compiler's view

`--tokens` prints each token with its line and column. Numbers are shown with
their value, which is useful for checking how a constant was read. Strings
are printed as `STRING 'text'`, with the value of one- and two-character
strings. `--tokens` shows the source as written; LITERALLY names are expanded
later, by the parser.

```
2:1 IDENT X
2:3 PUNCT =
2:5 NUMBER 255
2:10 PUNCT +
```

`--ast` prints the syntax tree after parsing, and after LITERALLY substitution,
with expressions written as
prefix lists. It shows exactly how precedence was applied:

```
PROGRAM SUM
  PROCEDURE PUTDEC (N) EXTERNAL
    DECLARE N ADDRESS
  DECLARE I BYTE
  DECLARE TOTAL ADDRESS
  ASSIGN TOTAL = 0
  ASSIGN I = 1
  DO WHILE (<= I 10)
    ASSIGN TOTAL = (+ TOTAL I)
    ASSIGN I = (+ I 1)
  CALL (CALL PUTDEC TOTAL)
```

A program can be followed at run time with a listing, a link map and a
trace of the simulator (`as01 -l`, `ld01 -M` and `sim6801 -t`): the
listing has each statement's source line as a comment before its code.

# Testing

`make test` runs every suite (each also has its own target, such as
`make err-test`):

| Suite | What it checks |
|---|---|
| `rt` | the runtime routines and the sim6801 hooks, called from 6801 assembly (`tests/rt/`), assembled by as01, linked by ld01 at `$0100` and run in `sim6801 --io 0xFF00` and again in `sim6801 -c 6303 --io 0xFF00`, with hand-checked results: `RT_MUL16` and `RT_DIV16` against a table of edge cases, `RT_COPY`, `RT_PARITY`, `RT_TIME`'s delay to the cycle (with the I/O block's cycle counter), the hooks used through `crtplm.o` as compiled code uses them, and `PLM_SETINT` (every interrupt number's vector, and IRQ and NMI with the simulator's interrupts); and the `runtime/example` template must assemble and link |
| `man` | the man pages `docs/man/plmc01.1`, `plmob3.1` and `plmhx20.1` format without groff warnings and name every option `plmc01 --help`, `plmob3 --help` and `plmhx20 --help` list |
| `lex`, `parse` | `--tokens` and `--ast` output for every number form, every keyword, precedence, dangling `ELSE` and nested procedures, against golden files (4 and 16 programs) |
| `err` | 207 programs that must fail, each with the expected message and position (or, for `opt_cpu_bad`, the usage error) |
| `run` | complete programs (`tests/run/`, 42) compiled, assembled by as01, linked by ld01 at `$0100` with the sim hooks (with `--vectors`, by `vectors.ld` straight to S-records) and run in `sim6801 --io 0xFF00`, with their output and exit status compared (`X.out`, `X.rc`; `X.in` is the input); a first line `/* PLMCARGS: ... */` gives compiler options, a `/* LDARGS: ... */` line ld01 options, and a `/* SIMARGS: ... */` line sim6801 options. Among them: REENTRANT procedures (recursion, indirect recursion, the manual's examples, frames past the 255-byte reach of an indexed offset in `bigframe`), INTERRUPT procedures on IRQ and NMI from the simulator's lines and timer (interrupting arithmetic, MOVE and a REENTRANT procedure the handler also uses, with the flags kept, and NMI leaving with GOTO) in `interrupt`, the on-chip interrupts 0 to 3 (which sim6801 can't raise: their vectors, and their entries run through IRQ's vector) in `intvec`, and `--vectors` with the vectors in ROM and the run started from reset in `vectors`. The output must have no HD6301 instruction (or `CPU` line) in it, which this suite, `obj`, `mc10` and `fuzz` check besides running it on the MC6801 |
| `obj` | programs of several modules (`tests/obj/NAME/`: `main.plm`, the main module, and others), each module compiled and assembled, all linked by ld01 with the sim hooks and run: PUBLIC procedures (a REENTRANT one recursing), calls back into the main module, a chain through three modules, an exit status set in another module |
| `mc10` | the MC-10 hooks in sim6801 (`--rom 0xE000`), with `tests/mc10/fakerom.s`, a stand-in for the ROM loaded after the program: the ROM routines the hooks call (writing to the I/O block, CR unchanged), its vectors through RAM at `$4200`, and a fake `EXEC` that calls the program on a BASIC-like stack and checks that it comes back with that stack, BASIC's RAM vectors put back and interrupts masked (exit status 99, 98 or 97 if not). It runs `tests/mc10/X.plm` with `X.out` (CR newlines; `X.in`, `X.rc`), linked at `$5000`: `CLS`, `PUTCH`, `PUTDEC`, `GETCH`, `HALT` deep in calls, `EXIT`, the built-ins, IRQ and NMI procedures through the RAM vectors; then the `run` programs that need no options or input (33; a `NOT-MC10:` line excludes `intvec` and `bitops`), with their newlines made CR; then `tests/mc10/obj`, two modules linked at `$6000` |
| `xroar-mc10`, `xroar-alice` | the `tests/mc10` programs that have an `X.screen` file, and `tests/mc10/obj`, as cassette files on an emulated MC-10 or Alice with its real ROM (XRoar; `$MC10_ROM`, `$ALICE_ROM`: the ROM file or MAME's zip, by default `/usr/share/mame/roms/mc10.zip` and `alice.zip`; skipped without XRoar or the ROM). XRoar's `-run` attaches each and types `CLOADM:EXEC`, then `X.keys` if there is one; when the program has returned to BASIC, XRoar takes a snapshot, and `tools/mc10_screen.py` decodes the text screen for comparison with `X.screen`. Besides the sim6801 programs' screens, `tof` (a timer overflow INTERRUPT procedure) and `time` (`TIME(100)` timed with the 6803's free-running counter) run only here |
| `psion` | the Psion hooks and plmob3's procedures in `sim6801 -c 6303 --io 0xFF00 --rom 0x8000`, with `tests/psion/fakeos.s`, a stand-in for the XP's operating system and OPL loaded after the procedure: it runs the procedure's Q code where `tests/psion/ob3tool.py srec` puts it (with its variable space zeroed after it), calling the stub as OPL does and then running the Q code after it (GET, the exit status, RETURN); DP$EMIT and KB$GETK through `SWI`; the RAM interrupt vectors; NMI every 741 instructions, which changes the scratch words, as the real clock interrupt may; and it checks that the machine code returns with the stack pointer as it was, the RAM vectors put back, interrupts enabled, carry clear and B = 1 (exit status 99, 98, 97 or 94 if not). Each program is compiled with `--cpu 6303`, linked at 0 and `$0101` with `psion.ld`, made an OB3 file and an OPK image by `plmob3 -m 256`, which `ob3tool.py check` checks against the documented formats (the header, the Q code's start and end, the relocation table against the bytes where the two links differ, the datapak's header, checksum and records), and run at `$2F01` (with plmob3's default stack of 256 bytes), and again with `-s 0` (the operating system's stack) at `$4A6E`: `tests/psion/X.plm` with `X.out` (as DP$EMIT gets it: CR LF newlines, FF for `CLS`; `X.in`, `X.rc`, and a `PLMOB3ARGS:` line for plmob3 options, which also win over the second run's `-s 0`; `run/bigframe` has one too, `-s 2560`): `hello`, `input`, `interrupt` (IRQ1 through its RAM vector, OCI left alone, an end with interrupts disabled), `wait` (`-w`), `deep` (`-s 1024 -m 64`: recursion, MEMORY, STACKPTR in its own stack); then the `run` programs that need no options or input (a `NOT-PSION:` line excludes `bitops`, `intvec` and `structs`), their newlines made CR LF; then the `obj` programs. 3 tests a program |
| `mame-psionxp` | the `tests/psion` programs that have an `X.screen` file, made with `plmob3 -w` into OPK images in slot B: of MAME's `psionxp`, with the real ROM (`$PSION_ROMS`: a directory with MAME's `psionxp.zip` and its parent `psioncm.zip`, by default `/usr/share/mame/roms`; skipped without MAME or the ROMs). `tests/psion/psionxp.lua` types keys into the operating system's keyboard buffer: C and EXE (the calculator), `X:` and EXE, then `X.keys`; it prints the display (the operating system's copy of it) once the program waits in its GET, types a space, and prints it again, with the calculator showing the procedure's result: `X.screen` has the four lines. `time` (`TIME(100)` timed with the free-running counter: 9027 cycles) runs only here |
| `hx20` | the HX-20 hooks and plmhx20's recordings: each program is compiled with `--cpu 6303`, linked with `hx20.ld` at `$0C40`, recorded by plmhx20 (file `T.BIN`), and `tests/hx20/castool.py check`, a decoder written from the documents, finds the bits in the WAV file by their rising edges and checks their timing (to a sample and a half), the bytes' stop bits, every block's preamble, identification, CRC and postamble, both copies of each, the block numbers, the gaps, the header's fields, the load module's records and checksums, and that the image and entry point are exactly the S-records' (1 test); then the program `castool.py srec` decodes from the recording runs in `sim6801 -c 6303 --io 0xFF00 --rom 0x8000` with `tests/hx20/fakerom.s`, a stand-in for the ROM loaded after it: DSPSCR (the character to the I/O block) and KEYIN (from the input; the byte 1 stands for PF1's 2-byte code; exit status 91 at its end) in the jump table, the vectors through the RAM vectors, and a fake BASIC that calls the program as `LOADM ,,R` does, with interrupts enabled and sim6801's timer raising the operating system's IRQ1 every 541 instructions (its handler changes the I/O routines' work area), and checks that it comes back with the stack pointer as it was, interrupts enabled, the RAM vectors put back, and the system buffer and BASIC's work area untouched (exit status 99, 97, 98 or 96 if not) (1 test): `tests/hx20/X.plm` with `X.out` (as DSPSCR gets it: CR LF newlines, FF for `CLS`; `X.in`, `X.rc`): `hello` (`CLS`, `PUTCH`, `PUTDEC`, lower case, `EXIT(42)`), `input` (`GETCH`, a PF key skipped), `interrupt` (NMI and ICF procedures through the RAM vectors, IRQ1's left alone while the system's IRQ1s keep coming), `deep` (recursion and STACKPTR in the program's own stack, MEMORY after it), `time` (`TIME` to the cycle: 60 a unit); then the `run` programs that need no options or input (a `NOT-HX20:` line excludes `bigframe`, which needs more than 512 bytes of stack, `bitops` and `structs`, whose page-zero variables are the HX-20's clock, and `intvec`), their newlines made CR LF; then the `obj` programs, linked at `$2000` and recorded with `-l` (long gaps). 2 tests a program |
| `hex20` | the HX-20 programs on hex20 (https://github.com/kobolt/hex20, an emulator of the whole machine, built from source; on PATH or `HEX20=`) with the real ROMs (`$HX20_ROMS`: MAME's `ehx20.zip`, the default, or a directory; `tests/hx20/hx20roms.py` picks hex20's files by their CRCs into `build/tests/hex20-roms`), skipped without either. Each program is built as for `hx20` and recorded by plmhx20; `tests/hx20/hex20.py` starts hex20 at full speed with its text console on a pseudo terminal, has it type `MEMSET` (the address plmhx20 printed) and `LOADM"CAS1:T.BIN",,R` into BASIC, plays the recording into the cassette input from hex20's debugger, and reads the RAM every half second until the program has started and BASIC's `>` is back on the cursor's line; then it prints the screen from RAM. `tests/hx20/X.plm` with `X.screen` (the LCD's four lines; `X.keys`, typed once the program runs, a newline for RETURN, `{F1}` for PF1), on each ROM version found (1.1 and 1.0): `hello`, `input`, `deep` and, only here, `tof` (20 timer overflows counted by an INTERRUPT 1 procedure); then, on 1.1, the `hx20` suite's `run` programs, but those whose code has an instruction hex20 lacks (DAA, SWI, WAI: `flags`, with `DEC`), with `WIDTH 40,64` first, the 40 × 64 virtual screen after LOADM's `Found:` line compared with `X.out` and the prompt; then the `obj` programs, at `$2000`. Four run at a time (`HEX20_JOBS=`); 40 tests, about two minutes |
| `fuzz` | 200 random programs (`make fuzz-test N=...` for another number) from `tests/gen/exprgen.c`, which writes expressions over BYTE and ADDRESS variables, arrays, structures and BASED variables, conversions, the built-ins and the flags, iterative DO and DO CASE, and computes the expected output with its own C model of PL/M-80's rules; half of them run inside a REENTRANT procedure, with the scalars on the stack, and two out of three of those behind a 236- or 300-byte array, so that the scalars are partly or wholly out of an indexed offset's reach |
| `run6303`, `obj6303`, `fuzz6303` | the `run`, `obj` and `fuzz` programs compiled with `--cpu 6303` and run in `sim6801 -c 6303 --io 0xFF00`, with the same expected output (`make fuzz6303-test N=...`); a `NOT-6303:` line leaves a run program out (none has one), and an `HD6301-USES:` line lists instructions its code must contain (`bitops`: `XGDX AIM OIM EIM TIM`) |

Any as01 or ld01 message (a warning) fails a test. `rt`, `run`, `obj`,
`mc10`, `psion`, `hx20`, `fuzz` and the three 6303 suites need
mc6801-tools (as01, ld01, objcopy01) and sim6801, from PATH or `AS01=`,
`LD01=`, `OBJCOPY01=` and `SIM6801=`; `xroar-mc10` and `xroar-alice`
also XRoar and the ROMs, `mame-psionxp` MAME and the Psion's ROMs,
`hex20` the hex20 emulator and the HX-20's ROMs; the others need only
plmc01, plmob3, plmhx20, python3 and groff:

```
$ make test
...
rt: 9 passed, 0 failed
man: 3 passed, 0 failed
lex: 4 passed, 0 failed
parse: 16 passed, 0 failed
err: 207 passed, 0 failed
run: 42 passed, 0 failed
obj: 2 passed, 0 failed
mc10: 39 passed, 0 failed
xroar-mc10: 7 passed, 0 failed
xroar-alice: 7 passed, 0 failed
psion: 117 passed, 0 failed
mame-psionxp: 4 passed, 0 failed
hx20: 76 passed, 0 failed
hex20: 40 passed, 0 failed
fuzz: 200 passed, 0 failed
run6303: 42 passed, 0 failed
obj6303: 2 passed, 0 failed
fuzz6303: 200 passed, 0 failed
```

Without XRoar or MAME, or without a ROM, those suites say so and pass,
as in CI:

```
xroar-mc10: no ROM at /usr/share/mame/roms/mc10.zip (set MC10_ROM; skipped)
mame-psionxp: no psionxp ROM set in /usr/share/mame/roms (set PSION_ROMS; skipped)
hex20: hex20 not found (https://github.com/kobolt/hex20; set HEX20; skipped)
```

On a mismatch the runner prints a diff and leaves the outputs, and every
intermediate file (`.s`, `.o`, `.lst`, `.aout`, `.s19`), in
`build/tests/` (the 6303 suites' under their own names, such as
`build/tests/run6303-X.s`); a failing fuzz
program is kept as `build/tests/fuzz-fail-SEED.plm` (`fuzz6303-fail-SEED.plm`).

# Source code

| File | Contents |
|---|---|
| `src/main.c` | command line, file handling |
| `src/lexer.c` | tokens, numbers, strings, comments, `$INCLUDE` |
| `src/parser.c`, `ast.c` | recursive-descent parser, syntax tree, `--ast` |
| `src/symtab.c`, `sema.c` | scopes, name resolution, types, call checks, recursion detection |
| `src/codegen.c` | assembly output: MC6801 code for as01 (M3; REENTRANT, INTERRUPT and `--vectors` in M4; the HD6301's instructions with `--cpu 6303` in M6) |
| `runtime/crt0.s`, `runtime/*.s` | start-up code and runtime routines for as01: `crtplm.o` and `libplm.a` (built by `make`) |
| `runtime/sim/hooks.s` | the sim6801 hooks (`libhooks.a`, built by `make`) |
| `runtime/mc10/hooks.s` | the MC-10 and Alice hooks (`libhooks.a`, built by `make`) |
| `runtime/psion/hooks.s`, `psion.ld` | the Psion Organiser II XP hooks (`libhooks.a`, built by `make`) and their ld01 script |
| `tools/plmob3.c` | plmob3, which makes OB3 files and OPK images of Psion programs |
| `runtime/hx20/hooks.s`, `hx20.ld` | the Epson HX-20 hooks (`libhooks.a`, built by `make`) and their ld01 script |
| `tools/plmhx20.c` | plmhx20, which makes cassette recordings (WAV files) of HX-20 programs |
| `runtime/example/hooks.s` | the template for real hardware (the 6801's serial interface) |
| `runtime/vectors.ld` | the ld01 script for `--vectors` programs (installed with the runtime) |
| `tests/` | the test suites (`tests/run_tests.sh`; `tests/gen/exprgen.c`, the fuzz suite's generator; `tests/mc10/fakerom.s`, the stand-in ROM; `tests/psion/fakeos.s`, the stand-in operating system, `ob3tool.py`, the OB3 and OPK checker and loader, and `psionxp.lua`, MAME's script; `tests/hx20/fakerom.s`, the HX-20's stand-in ROM, `castool.py`, the recordings' decoder, `hex20.py`, which runs them on hex20, and `hx20roms.py`, which finds hex20's ROM files) |
| `tools/mc10_screen.py` | decodes the MC-10's text screen from an XRoar snapshot (the `xroar-mc10` and `xroar-alice` suites) |
| `contrib/` | example programs, with Makefiles for an installed plm01 |
