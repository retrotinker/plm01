# plm01: a PL/M-80 compiler for the Motorola 6801 and Hitachi 6301

`plmc01` compiles a subset of PL/M-80 for the Motorola MC6801/6803 and the
Hitachi HD6301/6303. plm01 is a fork of
[plm09](https://github.com/retrotinker/plm09), a PL/M-80 compiler for the
6809, made from plm09 0.7.0-3 (commit `c0b93fad8905`), and it is **in
development**: version 0.8.1 is milestone M8, the Epson HX-20.

- **Done:** the front end, carried over from plm09: lexer (with
  `$INCLUDE`), parser (with LITERALLY substitution) and semantic checks.
  plmc01 accepts the whole language described below and reports every
  error; `--tokens` and `--ast` show how a program was read. The runtime
  for the 6801: start-up code, runtime routines (16-bit multiply and
  divide, copy, TIME's delay, PARITY) and hooks for the sim6801 simulator.
  And the 6801 code generator: plmc01 writes MC6801 assembly for as01 for
  every expression and statement, for ordinary, EXTERNAL and PUBLIC
  procedures, REENTRANT procedures (frames on the 6801's stack), INTERRUPT
  procedures on the 6801's interrupts and vectors, `--vectors` (with an
  ld01 script that places the vector table) and programs of several
  modules; the test programs run in sim6801. The first machines: the
  Tandy MC-10 with its 16K RAM pack and the Matra & Hachette Alice, under
  Micro Color BASIC, with cassette files written by objcopy01. And
  `--cpu 6303`: code for the Hitachi HD6301/6303 that uses its own
  instructions (`XGDX`, `AIM`, `OIM`, `EIM`, `TIM`). And the Psion
  Organiser II XP: plmob3 makes a program an OPL procedure, an OB3 file
  that the Comms Link loads. And the Epson HX-20: plmhx20 makes a
  program a cassette recording (a WAV file) that its BASIC's `LOADM`
  loads.
- **Not yet:** code generation "B" (an optimization); the HX-20 target
  is tested only against a stand-in ROM (no emulator here loads its
  cassettes).

Programs are assembled and linked with
[mc6801-tools](https://github.com/retrotinker/mc6801-tools) (as01, ld01,
ar01, objcopy01; 2.3.0 or later) and run in the tests by
[sim6801](https://github.com/retrotinker/mc6801-tools/tree/master/sim6801) (1.0.0 or later; part of mc6801-tools since
2.5.0). As in
plm09, all I/O goes through a small hooks library chosen at link time.

Full manual: [docs/plmc01.pdf](docs/plmc01.pdf) (Markdown source next to it).
The Fedora RPM puts it in the noarch subpackage plm01-doc
(`/usr/share/doc/plm01-doc/plmc01.pdf`).

## Milestones

| Milestone | Contents |
|---|---|
| M1 (done) | the skeleton: the fork, renamed plmc01/plm01; the 6809-only parts removed; build, tests, CI, RPM and documentation for plm01 |
| M2 (done) | the runtime (start-up code, 16-bit multiply and divide, copy, TIME, PARITY) rewritten for the 6801, the sim6801 hooks, and the `rt` suite on sim6801 |
| M3 (done) | expressions and statements on the 6801 (code generation "A": the hardware stack, with its depth tracked at compile time and data reached through `TSX`), and the `run` (without REENTRANT) and `fuzz` suites |
| M4 (done) | procedures, REENTRANT frames, programs of several modules (`obj` suite), INTERRUPT procedures with the 6801's vector table and `--vectors` |
| M5 (done) | the TRS-80 MC-10 (with the 16K RAM pack) and the Matra Alice: hooks on the ROM's routines and RAM vectors, `.c10` cassette files written by objcopy01, a stand-in ROM in sim6801, screen tests under XRoar |
| M6 (done) | `--cpu 6303`: code for the HD6301/6303, with `XGDX`, `AIM`, `OIM`, `EIM` and `TIM`, and the `run6303`, `obj6303` and `fuzz6303` suites in `sim6801 -c 6303` |
| M7 (done) | the Psion Organiser II XP: hooks on the operating system's services, plmob3 (OB3 files and OPK datapak images: an OPL procedure that relocates and runs the program), a stand-in operating system in sim6801, tests on the real ROM under MAME |
| M8 (done) | the Epson HX-20: hooks on the operating system's jump table and RAM vectors, a stack of the program's own, plmhx20 (cassette recordings, WAV files, as the monitor's W command records them, for BASIC's `LOADM`), a stand-in ROM in sim6801 and an independent decoder of the recordings |
| later | code generation "B": a pool of temporaries, as an optimization |

**Removed from plm09:** `--os9` and `--memory`, the OS-9 start-up code and
hooks (the 6801 has no OS-9, and none of the 6809's position-independent
addressing); the CoCo, FLEX, Simon6809, 6809 Microprocessor Kit and Grant
Searle SBC targets with their test suites and tools (6809 machines); and
the suites that need them (coco, xroar, os9, nitros9, flex, dragonflex,
simon6809, kswichit, searle6809). The sim and example hooks were
rewritten for the 6801 in M2 (the example now on the 6801's own serial
interface), the code generator in M3, and plm09's ld09 script
`vectors.ld` became an ld01 script in M4.

## Building

Requires gcc (or clang), make, and mc6801-tools 2.3.0 or later (as01 and
ar01 build the runtime libraries); `make test` also needs ld01, objcopy01,
sim6801 1.0.0 or later, python3 and groff (and, for the `xroar-mc10` and
`xroar-alice` suites, which otherwise skip themselves, XRoar and the
machines' ROMs; for `mame-psionxp`, MAME and the Psion's ROMs; for
`hex20`, the hex20 emulator, https://github.com/kobolt/hex20, built from
source, and the HX-20's ROMs). The tools are found on PATH, or given as `AS01=`,
`AR01=`, `LD01=`, `OBJCOPY01=` and `SIM6801=`.

```
make            # build/plmc01, build/plmob3, build/plmhx20 and the runtime
                # libraries (in place)
make test       # every suite: rt, man, lex, parse, err, run, obj, mc10,
                # xroar-mc10, xroar-alice, psion, mame-psionxp, hx20,
                # hex20, fuzz, run6303, obj6303 and fuzz6303
make install    # copy plmc01, plmob3 and plmhx20 to BINDIR (default /usr/local/bin),
                # their man pages to MANDIR/man1 (default /usr/local/share/man) and
                # the runtime to DATADIR/plm01/runtime (default
                # /usr/local/share/plm01/runtime)
```

`make install BINDIR=~/bin` installs elsewhere; `PREFIX` (BINDIR is
`$(PREFIX)/bin`, MANDIR `$(PREFIX)/share/man`, DATADIR `$(PREFIX)/share`)
and `DESTDIR` (for staged installs) work as usual. `plmc01 --version`
prints its version (0.8.1), and `man plmc01` gives a summary of its
options (`man plmob3` of plmob3's, `man plmhx20` of plmhx20's).

**Fedora RPM:** `make rpm` builds `plm01.spec` into `build/rpm` from the
release tag `v$(VERSION)` (HEAD while the version isn't tagged yet, and
never uncommitted changes), running the suites that need nothing beyond
mc6801-tools, sim6801, python3 and groff; `make srpm` makes just the
source RPM (for `mock`). It installs plmc01, plmob3 and plmhx20 in `/usr/bin`, their man pages,
and the runtime in `/usr/share/plm01/runtime`, and its documentation is
patched to use that directory in its commands.

plm01 is under the MIT license (see `LICENSE`).

## Quick start

```
/* hello.plm */
HELLO: DO;
PUTCH: PROCEDURE (C) EXTERNAL; DECLARE C BYTE; END PUTCH;
PUTDEC: PROCEDURE (N) EXTERNAL; DECLARE N ADDRESS; END PUTDEC;
DECLARE I BYTE;
I = 1;
DO WHILE I <= 5;
    CALL PUTDEC(I * I);
    I = I + 1;
END;
CALL PUTCH('!');
END HELLO;
```

<!-- installed-paths
```
plmc01 -o hello.s hello.plm         # 6801 assembly for as01
as01 -o hello.o hello.s             # an object for ld01
ld01 -T0x0100 -L@RUNTIME@ -L@RUNTIME@/sim -o hello.aout -Cplm hello.o -lhooks -lplm
objcopy01 -O srec hello.aout hello.s19
sim6801 --io 0xFF00 hello.s19       # prints 1 4 9 16 25 and !
```
-->
<!-- source-paths -->
```
build/plmc01 -o hello.s hello.plm   # 6801 assembly for as01
as01 -o hello.o hello.s             # an object for ld01
ld01 -T0x0100 -Lruntime -Lruntime/sim -o hello.aout -Cplm hello.o -lhooks -lplm
objcopy01 -O srec hello.aout hello.s19
sim6801 --io 0xFF00 hello.s19       # prints 1 4 9 16 25 and !
```
`make run F=hello.plm` does the same in the source tree.
<!-- /source-paths -->

`contrib/` has examples with Makefiles for an installed plm01 (`make -C
contrib`, `make -C contrib TARGET=mc10` for MC-10 cassette files, `make -C
contrib TARGET=psion` for Psion OB3 files, `make -C contrib TARGET=hx20`
for HX-20 cassette recordings, `make -C contrib/obj` for a
program of two modules). `plmc01 --ast hello.plm` shows
how a program was read.

### The MC-10 and the Alice

The same program runs on a Tandy MC-10 with the 16K RAM pack, or a Matra
& Hachette Alice, linked at `$5000` with the `mc10` hooks and written as
a cassette file:

<!-- installed-paths
```
plmc01 -o hello.s hello.plm
as01 -o hello.o hello.s
ld01 -T0x5000 -L@RUNTIME@ -L@RUNTIME@/mc10 -o hello.aout -Cplm hello.o -lhooks -lplm
objcopy01 -O c10 -n HELLO hello.aout hello.c10    # -O wav: audio for a real machine
```
-->
<!-- source-paths -->
```
build/plmc01 -o hello.s hello.plm
as01 -o hello.o hello.s
ld01 -T0x5000 -Lruntime -Lruntime/mc10 -o hello.aout -Cplm hello.o -lhooks -lplm
objcopy01 -O c10 -n HELLO hello.aout hello.c10    # -O wav: audio for a real machine
```
<!-- /source-paths -->

then `CLEAR 100,20480`, `CLOADM` and `EXEC` in BASIC (or `xroar -machine
mc10 -run hello.c10`, or `-machine alice`). Output goes through the ROM to
the screen (LF is sent as CR, the MC-10's newline), `GETCH` reads the
keyboard, `CLS` clears the screen, INTERRUPT procedures (the 6803's timer
interrupts, say) go through BASIC's RAM vectors, and the program returns
to BASIC when it ends. The manual's chapter "Running on an MC-10 or
Alice" has the details.

### The Psion Organiser II XP

On a Psion Organiser II XP (an HD6303X) a program runs as an OPL
procedure. Compile it for the HD6303, link it twice with the `psion`
hooks and the ld01 script `psion.ld`, at 0 and at `$0101`, and plmob3
makes an OB3 file of it (and, with `--opk`, a datapak image for an
emulator):

<!-- installed-paths
```
plmc01 --cpu 6303 -o hello.s hello.plm
as01 -o hello.o hello.s
ld01 -T0 -S@RUNTIME@/psion/psion.ld -L@RUNTIME@ -L@RUNTIME@/psion -o hello.lo -Cplm hello.o -lhooks -lplm
ld01 -T0x0101 -S@RUNTIME@/psion/psion.ld -L@RUNTIME@ -L@RUNTIME@/psion -o hello.hi -Cplm hello.o -lhooks -lplm
plmob3 -w -o HELLO.OB3 --opk HELLO.OPK hello.lo hello.hi
```
-->
<!-- source-paths -->
```
build/plmc01 --cpu 6303 -o hello.s hello.plm
as01 -o hello.o hello.s
ld01 -T0 -Sruntime/psion/psion.ld -Lruntime -Lruntime/psion -o hello.lo -Cplm hello.o -lhooks -lplm
ld01 -T0x0101 -Sruntime/psion/psion.ld -Lruntime -Lruntime/psion -o hello.hi -Cplm hello.o -lhooks -lplm
build/plmob3 -w -o HELLO.OB3 --opk HELLO.OPK hello.lo hello.hi
```
<!-- /source-paths -->

The bytes where the two links differ are the program's addresses: the
procedure's machine code relocates the program wherever OPL has loaded
it, runs it, and returns its exit status as the procedure's value (`-w`
waits for a key first, so the output stays on the display). The Comms
Link's `XTRECV:("HELLO","A:HELLO",3)`, with its `CL` running on the PC,
loads the file; then PROG, RUN, `HELLO` runs it, or `HELLO:` in the
calculator (or `mame psionxp -dpak1 HELLO.OPK` and RUN `B:HELLO`). Output
goes to the 16×2 display through the operating system (LF is sent as CR
LF), `GETCH` reads the keyboard, and the program runs on a stack of its
own (256 bytes; `plmob3 -s` sets the size, `-s 0` keeps the system's,
about 200 bytes free, and `-m` gives room for MEMORY). The manual's chapter "Running on a Psion Organiser II
XP" and `plmob3(1)` have the details.

### The Epson HX-20

On an Epson HX-20 (its main HD6301) a program is loaded from the
external cassette interface. Compile it for the HD6303, link it at
`$0C40` with the `hx20` hooks and the ld01 script `hx20.ld`, and plmhx20
makes a cassette recording of it, a WAV file:

<!-- installed-paths
```
plmc01 --cpu 6303 -o hello.s hello.plm
as01 -o hello.o hello.s
ld01 -T0x0C40 -S@RUNTIME@/hx20/hx20.ld -L@RUNTIME@ -L@RUNTIME@/hx20 -o hello.s19 -Cplm hello.o -lhooks -lplm
plmhx20 -o hello.wav hello.s19     # prints: HELLO.BIN: $0C40-$0D96, entry $0C40; MEMSET &H0D97 or above
```
-->
<!-- source-paths -->
```
build/plmc01 --cpu 6303 -o hello.s hello.plm
as01 -o hello.o hello.s
ld01 -T0x0C40 -Sruntime/hx20/hx20.ld -Lruntime -Lruntime/hx20 -o hello.s19 -Cplm hello.o -lhooks -lplm
build/plmhx20 -o hello.wav hello.s19     # prints: HELLO.BIN: $0C40-$0D96, entry $0C40; MEMSET &H0D97 or above
```
<!-- /source-paths -->

Then, in the HX-20's BASIC, `MEMSET &H0D97` (the address plmhx20
printed) and `LOADM "CAS1:HELLO.BIN",,R` while the recording plays into
the EAR socket (the monitor's A, R and G commands load and run it too).
The recording is the file the monitor's W command would record: a
header, the program in the binary load module format, an EOF block,
each block twice. Output goes to BASIC's screen (the LCD's 20×4 window)
through the operating system (LF is sent as CR LF), `GETCH` reads the
keyboard, the program runs on a stack of its own (512 bytes at
`$0A40`, below the program), and it returns to BASIC when it ends. The
manual's chapter "Running on an Epson HX-20" and `plmhx20(1)` have the
details. It hasn't been run on a real machine, but the `hex20` suite
loads and runs the recordings with `LOADM` on the hex20 emulator, with
the real ROMs (MAME's `ehx20` doesn't boot and doesn't connect the
cassette). Mind the two commas: `LOADM "CAS1:HELLO.BIN",R` reads `R`
as an offset and only loads the program.

### The HD6301/6303

The HD6301/6303 runs the default MC6801 code. For a program that only
runs on one, `plmc01 --cpu 6303 -o hello.s hello.plm` uses its own
instructions too: `XGDX` where a value moves between D and X, `AIM`,
`OIM` and `EIM` for `V = V AND/OR/XOR constant`, and `TIM` for
`IF (V AND constant) <> 0` and the like. The output starts with as01's
`CPU 6301` directive, so it assembles, links (with the same runtime and
hooks) and converts as above; run it with `sim6801 -c 6303 --io 0xFF00
hello.s19`. The manual's section "HD6301/6303 code" has the details and
what it gains (the fuzz programs, for instance, are 8% smaller and 8%
faster on the HD6303 on average, and the `bigframe` test, REENTRANT
procedures with frames past 255 bytes, 26% smaller and 42% faster).

### The runtime

The runtime is in `runtime/`: `crtplm.o` (start-up code, linked first by
`ld01 -Cplm`), `libplm.a` (`RT_MUL16`, `RT_DIV16`, `RT_COPY`, `RT_TIME`,
`RT_PARITY`; ld01 links only those a program uses) and the hooks:
`runtime/sim/libhooks.a` for `sim6801 --io 0xFF00` (`PUTCH`, `PUTDEC`,
`GETCH`, `EXIT`, interrupt vectors in RAM), `runtime/mc10/libhooks.a` for
the MC-10 and the Alice (the same, plus `CLS`, through the ROM),
`runtime/psion/libhooks.a` for the Psion Organiser II XP (through its
operating system, with its ld01 script `psion.ld`),
`runtime/hx20/libhooks.a` for the Epson HX-20 (through its operating
system's jump table, with its ld01 script `hx20.ld`), and
`runtime/example/hooks.s`,
a template for real hardware on the 6801's serial interface. Compiled
programs call the hooks with plm09's convention (each argument pushed as a
word, the last one also in D), and so can modules written in 6801
assembly, which may even be the main program (exporting `PLM_MAIN`):

<!-- installed-paths
```
as01 -o prog.o prog.s
ld01 -T0x0100 -L@RUNTIME@ -L@RUNTIME@/sim -o prog.aout -Cplm prog.o -lhooks -lplm
objcopy01 -O srec prog.aout prog.s19
sim6801 --io 0xFF00 prog.s19
```
-->
<!-- source-paths -->
```
as01 -o prog.o prog.s
ld01 -T0x0100 -Lruntime -Lruntime/sim -o prog.aout -Cplm prog.o -lhooks -lplm
objcopy01 -O srec prog.aout prog.s19
sim6801 --io 0xFF00 prog.s19
```
(with an installed runtime, `-L/usr/local/share/plm01/runtime` and so on)
<!-- /source-paths -->

The manual's chapter "Hooks, runtime and modules" describes the routines'
interfaces, the hook ABI on the 6801 and how to write hooks for a board.

### plmc01 options

| Option | Meaning |
|---|---|
| `-o FILE` | output file (default: stdout): MC6801 assembly for as01, an object module for ld01 |
| `-I DIR` | also look for `$INCLUDE` files in DIR (after the including file's directory) |
| `--cpu CPU` | the processor: `6801` or `6803` (the default), or `6301` or `6303` for code that uses the HD6301/6303's own instructions too, and so runs only on those |
| `--vectors` | also emit the vector table at `$FFF0`: the reset vector and the vectors of INTERRUPT procedures; link with `-Sruntime/vectors.ld` (main module only) |
| `--tokens` | print the tokens and stop |
| `--ast` | print the syntax tree and stop |

## Language

A program is a labeled block:

```
NAME: DO;
    declarations
    statements
END NAME;
```

The source is case-insensitive. `$` is ignored inside names and numbers
(`1$000`), and comments are written `/* */`.

**Supported**
- **Types:** `BYTE` (8-bit unsigned) and `ADDRESS` (16-bit unsigned) scalars and arrays.
  - `DECLARE X BYTE;`
  - `DECLARE (A, B) ADDRESS;`
  - `DECLARE X BYTE, Y ADDRESS;`
- **Constants:**
  - decimal numbers, or with a base suffix: `0FFH` (hex), `1010B` (binary), `17O`/`17Q` (octal), `12D` (decimal)
  - one- and two-character strings: `'A'` is a BYTE, `'AB'` is an ADDRESS
- **Operators**, from highest to lowest precedence:
  1. unary `-`
  2. `* / MOD`
  3. `+ -`
  4. `= <> < > <= >=`
  5. `NOT`
  6. `AND`
  7. `OR XOR`
- **Macros:** `DECLARE TRUE LITERALLY '0FFH';` and the like.
  - The text, up to 255 characters, is substituted for the name before parsing, so `DCL LITERALLY 'DECLARE'` works too.
  - Literals follow block scope, and inner declarations can hide them.
  - `--ast` shows the result of the substitution.
- **Initialized data:**
  - `DECLARE GREETING (*) BYTE INITIAL ('HELLO', 0);` and `DECLARE DAYS (*) BYTE DATA (31, 28, ...);`.
  - Values fill scalars in storage order. Strings of any length up to 255 characters supply one character per BYTE and two per ADDRESS.
  - Initial values can also be location references (`.BUF + 2`), and `(*)` sizes an array from its list.
  - INITIAL is for the main program's outer level. DATA is stored with the code, can be used anywhere, and can't be assigned.
- **Structures:**
  - `DECLARE AIRPLANE (20) STRUCTURE (SPEED BYTE, ALTITUDE ADDRESS);`, with members referenced as `AIRPLANE(I).SPEED`; members may be arrays (`X(i).M(j)`).
  - Structures can be factored and BASED. Whole structures are used only with `.` and `LENGTH`/`LAST`/`SIZE`.
- **Pointers:**
  - `DECLARE ITEM BASED PTR BYTE;` makes `ITEM` mean whatever `PTR` points at; BASED arrays work too.
  - `.X`, `.A(i)` and `.P` give the address of a variable, an element or an outer-level procedure.
  - `.('TEXT', 0)` gives the address of constant bytes stored with the program.
  - `DECLARE (LO, HI) BYTE AT (.WORD);` makes aliases that share another variable's storage, and `DECLARE PORT BYTE AT (0FF00H);` puts a variable at a fixed address (for I/O registers). The 6801 is big-endian, so a BYTE AT an ADDRESS is its high-order byte.
- **Arrays:**
  - `DECLARE BUF(80) BYTE;` declares `BUF(0)` to `BUF(79)`.
  - Elements can be used anywhere a variable can, including as assignment targets.
  - Subscripts are any expression and aren't range-checked, as in PL/M-80.
  - A plain `BUF` means `BUF(0)`.
  - `LENGTH(BUF)` and `LAST(BUF)` give the number of elements and the highest subscript (BYTE if 255 or less, as in PL/M-80), and `SIZE(X)` the number of bytes.
- **Built-ins:** all of PL/M-80's except `INPUT` and `OUTPUT`, as built-ins only where the name isn't declared:
  - `HIGH(W)`, `LOW(W)` and `DOUBLE(B)` convert between BYTE and ADDRESS; `SHL(P, N)`/`SHR(P, N)` shift a BYTE or ADDRESS, and `ROL(P, N)`/`ROR(P, N)` rotate a BYTE.
  - `CARRY`, `ZERO`, `SIGN` and `PARITY` read the flags of the last `+ - PLUS MINUS SCL SCR DEC` executed; `SCL`/`SCR` rotate through the carry, and `DEC(A + B)` adjusts a BCD addition. Unlike on the 8080, these flags are exact: plmc01 keeps them in memory.
  - `CALL MOVE(count, from, to)` copies bytes; `CALL TIME(n)` waits n × 100 µs, timed by the hooks' `RT_CYCLES100`.
  - `MEMORY` is the memory after the program, and `STACKPTR` is the stack pointer.
  - Arrays can't be parameters.
- **Statements:**
  - assignment, including several targets (`A, B = 0;`)
  - `IF ... THEN ... [ELSE ...]`
  - `DO; ... END;` blocks, which may have their own declarations
  - `DO WHILE ...; ... END;`
  - `DO I = start TO limit [BY step]; ... END;`, with PL/M-80's rules: the limit and step are re-evaluated on each pass, and the loop ends when the index wraps around, so `DO I = 0 TO 255` with a BYTE `I` ends
  - `DO CASE expr; case-0; case-1; ... END;`; an out-of-range selector runs no case
  - `CALL`, `RETURN [expr]`, `HALT`, and the empty statement `;`
- **Procedures:**
  - `P: PROCEDURE (A, B) [BYTE|ADDRESS] [EXTERNAL|PUBLIC] [REENTRANT] [INTERRUPT n]; ... END P;`
  - `PUBLIC` (at a module's outer level) makes the procedure callable from other modules, which declare it `EXTERNAL`, and from assembly code, by its own name with the EXTERNAL calling convention.
  - `INTERRUPT n`: the procedure runs when interrupt n occurs and returns with `RTI`; it must acknowledge the device itself. n is the 6801's vector, at `$FFF0` + 2n: 0 SCI, 1 timer overflow, 2 output compare, 3 input capture, 4 IRQ, 6 NMI (not 5, SWI). **plm09's numbers differ** (0 IRQ, 1 FIRQ, 2 NMI): a plm09 program's `INTERRUPT 0` is `INTERRUPT 4` here, and its `INTERRUPT 2` is `INTERRUPT 6`. `ENABLE;` and `DISABLE;` unmask and mask interrupts (`CLI`, `SEI`). The entry code keeps the interrupted code's flags and, if the procedure may MOVE, the copy routine's pointers.
  - `REENTRANT` procedures keep their parameters and locals in a frame on the stack, reached with `TSX`; frames of any size (up to 32767 bytes of variables) work, those within 255 bytes of the stack pointer in one instruction.
  - Each parameter must be declared in the procedure body.
  - Procedures may be nested, and a nested procedure can see the variables of the procedures around it.
  - A typed procedure with no parameters is called just by naming it in an expression.
- **Labels and GOTO:**
  - Any statement may be labeled (`L1: L2: stmt`), and `GOTO L` / `GO TO L` jumps to a label in the same block or an enclosing one (never into a block).
  - A GOTO out of a procedure may only go to the outer level of the main program; the stack is reset.
  - `END name` after a DO is checked against its labels.
  - `DECLARE (L1, L2) LABEL;` declares labels at the start of a block; they must label statements at the outer level of that block. `LABEL PUBLIC` also exports the label to assembly code under its own name, and `LABEL EXTERNAL` names an assembly-language label (in the hooks, say) that GOTO can jump to.

**Semantics** (following PL/M-80)
- **Unsigned:** all arithmetic and comparisons are unsigned.
- **Result types:**
  - `+ - MOD AND OR XOR` give BYTE when both operands are BYTE, and ADDRESS otherwise. BYTE results wrap at 8 bits: with BYTE `B = 200`, `B + 100` is 44, even when it is assigned to an ADDRESS.
  - `*` and `/` always give an ADDRESS.
  - `PLUS` and `MINUS` add and subtract with the carry (borrow) of the last `+`, `-`, `PLUS`, `MINUS`, `SCL`, `SCR` or `DEC` executed, for numbers wider than 16 bits: `SL = AL + BL; SH = AH PLUS BH;`. Unlike the 8080 compiler's flag, this carry is well defined (nothing else changes it).
  - Relational operators give a BYTE: `0FFH` for true and `0` for false.
  - Unary `-` and `NOT` keep the type of their operand.
  - A constant is a BYTE if it is 255 or less.
- **Conditions:** `IF` and `WHILE` test only bit 0 of the condition, so `IF 2` is false and `IF 3` is true. `AND` and `OR` always evaluate both sides.
- **Conversions:** assigning an ADDRESS to a BYTE keeps the low byte, and a BYTE is zero-extended when it becomes an ADDRESS. Arguments and `RETURN` values are converted to the declared parameter or result type in the same way.
- **Division by zero** gives a quotient of `0FFFFH` and a remainder equal to the dividend. Programs should not rely on this.
- **Declaration order:** a name must be declared before it is used.
- **Recursion needs REENTRANT:** as in classic PL/M, an ordinary procedure's parameters and locals are stored in fixed RAM locations, and the compiler reports direct and indirect recursion through such a procedure as an error. A `REENTRANT` procedure keeps them on the stack and may be recursive; inside a REENTRANT procedure, REENTRANT procedures may be called before they are declared.
- **INCLUDE:** a line `$INCLUDE(FILE.PLM)` (or `$IC(...)`), with `$` in column 1, compiles that file's text in its place. The file is looked for in the including file's directory and then in the `-I` directories, as written and in lower case; an ISIS drive prefix such as `:F1:` is dropped. Errors in an included file name that file. Other compiler controls (`$NOLIST`, `$TITLE(...)`, ...) are ignored with a warning.
- **Undefined values:** variables start with whatever is in memory.

**Not supported yet:**
- `PUBLIC` and `EXTERNAL` variables (PUBLIC and EXTERNAL procedures work)
- embedded assignment `:=`

**Not supported:** `INPUT(n)` and `OUTPUT(n)`, the 8080's port I/O. The 6801
has no I/O instructions, only memory-mapped devices (its own on-chip ports
included): declare their registers AT their addresses instead, as in
`DECLARE IO(16) BYTE AT (0FF00H);` for the simulator's I/O block. `INPUT`
and `OUTPUT` are then ordinary names a program may declare.

The compiler reports these with an error ("... is not supported") rather than
misreading them.

## Programs of several modules

A program can be split into modules, each compiled on its own and all
linked together. The **main module** is the one with statements; the
others hold declarations and procedures. Modules call each other's
`PUBLIC` procedures through `EXTERNAL` declarations. Only the main module
may have INTERRUPT procedures, `--vectors` or `INITIAL ... AT` a fixed
address, and the PLUS/CARRY flags are kept per module. Each module is an
object, and ld01 links them all with the runtime and the hooks
(`contrib/obj` is an example; the `obj` suite tests such programs).

## Tests

`make test` runs every suite (each also has its own target, such as
`make err-test`); `rt`, `run`, `obj`, `mc10`, `psion`, `hx20`, `fuzz` and the 6303
suites need mc6801-tools and sim6801, `xroar-mc10` and `xroar-alice` also
XRoar and the ROMs (`$MC10_ROM`, `$ALICE_ROM`, by default MAME's zips),
`mame-psionxp` MAME and the Psion's ROMs (`$PSION_ROMS`, by default
`/usr/share/mame/roms`), `hex20` the hex20 emulator (on PATH or
`HEX20=`) and the HX-20's ROMs (`$HX20_ROMS`, by default MAME's
`ehx20.zip`), and they skip themselves without; the others
need only plmc01, plmob3, plmhx20, python3 and groff:

| Suite | What it checks |
|---|---|
| `rt` | the runtime routines and the sim6801 hooks, called from 6801 assembly and run in sim6801, with hand-checked results (`RT_TIME` to the cycle); the example hooks must assemble and link |
| `man` | the plmc01, plmob3 and plmhx20 man pages format without groff warnings and name every `--help` option |
| `lex`, `parse` | `--tokens` and `--ast` output against golden files |
| `err` | each program must fail to compile with the expected message |
| `run` | complete programs compiled, assembled, linked and run in sim6801, with their output and exit status compared (REENTRANT and INTERRUPT procedures, `--vectors` included) |
| `obj` | programs of several modules, linked together and run in sim6801 |
| `mc10` | the MC-10 hooks in sim6801 against a stand-in for the ROM, which checks how the program returns to BASIC: target programs and the `run` programs |
| `xroar-mc10`, `xroar-alice` | the MC-10 programs as cassette files on emulated machines with the real ROMs (XRoar), their screens compared |
| `psion` | the Psion hooks and plmob3's procedures in sim6801 against a stand-in for the operating system and OPL, which runs the procedure as OPL does, at two addresses (relocation), and checks how it returns; plmob3's OB3 and OPK files checked against the documented formats; target programs, the `run` programs and the `obj` programs |
| `mame-psionxp` | the Psion programs as datapak images on MAME's Organiser II XP with the real ROM, run from the calculator: the display and the procedure's result compared |
| `hx20` | the HX-20 hooks and plmhx20's recordings: each recording decoded and checked against the documented cassette format (bit timing, blocks, CRCs, the header, the load module, the program against its S-records) by an independent decoder, then the decoded program run in sim6801 against a stand-in for the ROM, which calls it as BASIC's `LOADM` does and checks how it returns and that it kept to its own stack; target programs, the `run` programs and the `obj` programs |
| `hex20` | the HX-20 programs' recordings on the hex20 emulator with the real ROMs: `MEMSET` and `LOADM "CAS1:T.BIN",,R` typed into BASIC, the recording played into the cassette input, the screen compared when the program has returned to BASIC; target programs (with keys typed, and a timer interrupt), the `run` programs and the `obj` programs |
| `fuzz` | 200 random expression programs (`N=` for more) checked against an independent C model of PL/M-80's rules, half of them inside a REENTRANT procedure |
| `run6303`, `obj6303`, `fuzz6303` | the `run`, `obj` and `fuzz` programs compiled with `--cpu 6303` and run in `sim6801 -c 6303` |

Any as01 or ld01 warning fails a test. CI (GitHub Actions) runs
`make test` with gcc and clang in Fedora 44, with mc6801-tools and sim6801
built from their masters.
