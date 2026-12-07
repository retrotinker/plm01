# plm01: a PL/M-80 compiler for the Motorola 6801 and Hitachi 6301

This is the design document. plm01 is a fork of plm09, a PL/M-80 compiler
for the 6809, and is being turned into a compiler for the MC6801/6803 and
HD6301/6303 in the [milestones](#milestones) below. Sections describe what
is built at the current milestone (M8), what is still to be done for the
6801, and the plan for the rest. The user manual is `plmc01.md` (PDF
alongside).

## Context
`plmc01` is a Linux compiler, written in C11, for a "tiny core" subset of PL/M-80 (in fact most of it; see [Language subset](#language-subset-tiny-core)), for the Motorola MC6801/6803 and the Hitachi HD6301/6303. Its output is assembly for as01, linked by ld01 with plm01's runtime libraries, from [mc6801-tools](https://github.com/retrotinker/mc6801-tools) (2.3.0 or later: as01's `-c 6301` and its long branches `LBRA`/`LBSR`/`LBcc`, which it relaxes to short branches when the target is in reach). Everything machine-specific lives in a hooks library chosen at link time. The tests run programs in [sim6801](https://github.com/retrotinker/mc6801-tools/tree/master/sim6801) (1.0.0 or later; part of mc6801-tools since 2.5.0), whose `--io BASE` gives sim6809's I/O block and exit statuses, so plm09's test programs and expected outputs carry over.

**The fork.** plm01 was cloned from plm09 at 0.7.0-3 (commit `c0b93fad8905`), with plm09's history; its `origin` remote and tags were removed, and the version starts again at 0.1.0. The front end (lexer, parser, sema, symtab, util) carries over unchanged in substance. The code generator's emit layer gets a near rewrite for the 6801, keeping its structure (one `gen_*` per construct, the names in the output, the layout of the file).

**Status: M1 to M8 are done** (version 0.8.1). plmc01 builds (`build/plmc01`), the front end is complete and tested (man, lex, parse and err suites), and the 6809-only parts are gone (M1). The runtime is the 6801's (M2): start-up code, runtime routines and the sim and example hooks, assembled with as01 and archived with ar01 by `make`, installed by `make install`, and tested by the rt suite in sim6801 ([Runtime libraries and targets](#runtime-libraries-and-targets)). The code generator is the 6801's (M3, [Codegen](#codegen-srccodegenc)): every expression and statement, and ordinary, EXTERNAL and PUBLIC procedures, compile to as01 objects that run in sim6801 (the run and fuzz suites). M4 added REENTRANT procedures (frames on the hardware stack, reached through `TSX` and the compile-time stack depth), INTERRUPT procedures numbered by the 6801's vectors, `--vectors` with an ld01 script, and the obj suite for programs of several modules. **M5 (the MC-10 and Alice targets) is done** (version 0.5.0): `runtime/mc10`, hooks on Micro Color BASIC's routines and RAM vectors for both machines, cassette files by objcopy01, the mc10 suite against a stand-in ROM in sim6801, and the xroar-mc10 and xroar-alice suites on the real ROMs under XRoar ([The MC-10 and Alice target](#the-mc-10-and-alice-target-m5)). **M6** (`--cpu 6303`), **M7** (the Psion Organiser II XP, [The Psion Organiser II XP target](#the-psion-organiser-ii-xp-target-m7)) and **M8** (the Epson HX-20, [The Epson HX-20 target](#the-epson-hx-20-target-m8)) are done too (version 0.8.0; 0.8.1 corrected the HX-20 documentation's `LOADM` and added the hex20 suite).

**Removed at M1, with why:**
- `--os9`, `--memory` and everything only they used: codegen's position-independent mode (`pic`: `var_ref`'s `,U`/`,PCR`, `LBSR`/`LBRA` in `emit_call`/`emit_jump`, `emit_data_area`, `emit_code_aliases`, the OS-9 module layout), `sema_pic` and its errors, `runtime/crt0os9.s`, `runtime/os9/`, the os9 and nitros9 suites, their err tests, contrib's OS-9 target. The 6801 has no OS-9, and no `,PCR` addressing, long relative calls or second index register for a data pointer. INITIAL AT a number keeps its start-up template (`needs_template()`).
- The messages for options plm09 0.7.0 had removed (`--org`, `--obj`, `--name`, `--stack`): plm01 never had them, so they are unknown options.
- The 6809 targets coco, flex, simon6809, kswichit and searle6809 (`runtime/TARGET/`, their test directories and fixtures), their suites (coco, xroar, flex, dragonflex, simon6809, kswichit, searle6809) and the tools only they used (`tools/coco_screen.py`, `tools/flexdisk.py`).
- The runtime's build and installation rules, the RPM's documentation patch (`tools/rpmdocs.py`) and the RPM's dependencies on bcc09 and sim6809: M2 brought them back for the 6801 (mc6801-tools and sim6801).

## The 6801 and the code generation plan

The 6801 has accumulators A and B (D together), one index register X and
the stack pointer S, with no Y, U or DP register (direct addressing is
always page zero). Indexed addressing is only `n,X`
with an unsigned 8-bit `n` (0–255); there is no `,S` addressing, no
auto-increment and no PC-relative addressing, and `PSHX`/`PULX`, `ABX`,
`TSX`/`TXS` (X = S+1), `MUL` (A×B) and 16-bit `LDD`/`STD`/`ADDD`/`SUBD`/
`LSRD`/`ASLD` are the main help; there is no `CMPD` (only `SUBD` and
`CPX`) and no `SEX`. The HD6301 adds `XGDX` (exchange D and X), `AIM`/`OIM`/
`EIM`/`TIM` and `SLP`, which `--cpu 6303` uses since M6 (all but `SLP`:
see [HD6301/6303 code](#hd63016303-code-m6)).

**Code generation "A" (M3, M4, as built):** keep plm09's evaluation order and
register use (BYTE in B, ADDRESS in D, right operand first), with
intermediate values on the hardware stack. Since nothing can address
`n,S`, the code generator tracks the stack depth at compile time and
reaches stacked values (and REENTRANT frames) by `TSX` and `n,X`, with
offsets known statically; a binary operator combines with its stacked
right operand at `0,X` after `TSX`, then drops it with `INS`/`PULX`
(M3 as built: see [Codegen](#codegen-srccodegenc)). Variables use extended
(or direct, for page zero) addressing. **Code generation "B" (later):** a
pool of temporaries in memory (page zero) in place of most stack traffic,
as an optimization once A works and is tested.

## Repository
The repository is `/home/linville/claude/plm01/`, a git repository with plm09's history up to the fork, and one or more commits per milestone after it. All paths below are relative to it.

## Layout
```
Makefile  README.md  CLAUDE.md  TODO (plans)  LICENSE (MIT)  plm01.spec (Fedora RPM)  plm01.rpmlintrc  .gitignore
src/      main.c util.[ch] lexer.[ch] ast.[ch] parser.[ch] symtab.[ch] sema.[ch] codegen.[ch]
runtime/  the 6801 runtime for as01/ld01 (M2), built in place by make:
          crt0.s (-> crtplm.o)  mul16.s div16.s copy.s time.s parity.s (-> libplm.a)
          sim/hooks.s (-> sim/libhooks.a: sim6801 --io 0xFF00)
          mc10/hooks.s (-> mc10/libhooks.a: the MC-10 and the Alice under Micro Color BASIC; M5)
          psion/hooks.s (-> psion/libhooks.a: the Psion Organiser II XP), psion/psion.ld (its ld01 script; M7)
          hx20/hooks.s (-> hx20/libhooks.a: the Epson HX-20), hx20/hx20.ld (its ld01 script; M8)
          example/hooks.s (template: the 6801's on-chip SCI)
          vectors.ld (the ld01 script for --vectors programs: the vector table at $FFF0; M4)
tests/    run_tests.sh
          lex/*.plm+.tok  parse/*.plm+.ast  err/*.plm+.err (+ err/include/)
          rt/*.s+.out, rt/harness.s (M2)
          run/*.plm+.out[+.rc][+.in] (+ run/include/) (M3, M4; also run6303, M6)
          gen/exprgen.c (fuzz, M3; -n: no REENTRANT)
          obj/NAME/main.plm + other modules + main.out[+.rc][+.in] (M4; also obj6303, M6)
          mc10/*.plm [+.out[+.in][+.rc]] [+.screen[+.keys]], mc10/obj/ (main.plm util.plm main.out main.screen),
          mc10/fakerom.s + fakerom.ld (the stand-in ROM) (M5)
          psion/*.plm [+.out[+.in][+.rc]] [+.screen[+.keys]], psion/fakeos.s + fakeos.ld (the stand-in
          operating system), psion/ob3tool.py (OB3/OPK checker, loader), psion/psionxp.lua (MAME) (M7)
          hx20/*.plm [+.out[+.in][+.rc]] [+.screen[+.keys]], hx20/fakerom.s + fakerom.ld (the stand-in ROM),
          hx20/castool.py (the recordings' decoder and checker, loader) (M8), hx20/hex20.py (drives
          hex20), hx20/hx20roms.py (the ROM files hex20 wants, by CRC) (the hex20 suite)
tools/    rpmdocs.py (the RPM's documentation patch: runtime paths to the installed runtime)
          mc10_screen.py (the MC-10's text screen from an XRoar snapshot; M5)
          plmob3.c (plmob3: Psion OB3 files and OPK images of programs, built and installed; M7)
          plmhx20.c (plmhx20: HX-20 cassette recordings of programs, built and installed; M8)
contrib/  Makefile hello.plm sum.plm keys.plm, obj/ (examples built with an installed plm01: as01, ld01, sim6801;
          TARGET=mc10: .c10 cassette files; TARGET=psion: OB3 files and OPK images; TARGET=hx20: WAV files)
docs/     DESIGN.md  plmc01.md/.pdf  tex/footnotehyper.sty  man/plmc01.1 man/plmob3.1 man/plmhx20.1
.github/workflows/ci.yml
```

**Makefile targets**

| Target | Effect |
|---|---|
| `all` | builds `build/plmc01` with `-std=c11 -Wall -Wextra $(WERROR) $(CPPFLAGS) $(CFLAGS)` and `$(LDFLAGS)`; `CFLAGS` (default `-O2 -g`) and `LDFLAGS` can be replaced, as rpmbuild does, and `WERROR` (default `-Werror`) is emptied by the spec; `VERSION` (0.8.1) becomes `PLM01_VERSION`, printed by `--version`; `build/plmob3` from `tools/plmob3.c` and `build/plmhx20` from `tools/plmhx20.c` with the same flags. Also `runtime`: `runtime/crtplm.o`, `runtime/libplm.a` (`RT_MODULES`) and `runtime/sim/libhooks.a`, `runtime/mc10/libhooks.a`, `runtime/psion/libhooks.a` and `runtime/hx20/libhooks.a` (`HOOK_TARGETS`), in place, with `$(AS01)` and `$(AR01)` (default `as01`, `ar01`) |
| `install` | copies `plmc01`, `plmob3` and `plmhx20` to `$(DESTDIR)$(BINDIR)`, their man pages to `$(DESTDIR)$(MANDIR)/man1`, and the runtime (`runtime/*.s`, `crtplm.o`, `libplm.a`, `vectors.ld`, and `sim/`, `mc10/`, `psion/` (with `psion.ld`), `hx20/` (with `hx20.ld`) and `example/` with their sources and libraries) to `$(DESTDIR)$(DATADIR)/plm01/runtime`; `BINDIR` defaults to `$(PREFIX)/bin`, `MANDIR` to `$(PREFIX)/share/man`, `DATADIR` to `$(PREFIX)/share`, `PREFIX` to `/usr/local` |
| `rpm`, `srpm` | `git archive` of the tag `v$(VERSION)` (HEAD if there is none yet; the same files as GitHub's release archive, the spec's `Source0`) to `build/rpm/SOURCES/plm01-$(VERSION).tar.gz`, and the documentation patch `plm01-$(VERSION)-datadir.patch`: `tools/rpmdocs.py` run on the files of `RPMDOCS` (README.md, docs/plmc01.md, docs/man/plmc01.1, docs/man/plmob3.1, docs/man/plmhx20.1) in an unpacked copy of the tarball, which rewrites every `-Lruntime`, `-Sruntime/...`, `-I runtime` and `runtime/...` path to `$(rpm --eval %{_datadir})/plm01/runtime`, and swaps each `<!-- source-paths -->` block (`.\" source-paths` in the man page) for the `installed-paths` block before it, with `@RUNTIME@` filled in (it fails if a file doesn't change). Then (for `rpm`, after removing earlier builds' `RPMS` and `SRPMS`) `rpmbuild -ba`/`-bs plm01.spec` with `_topdir` `build/rpm`. The spec applies the patch, builds plmc01 and the runtime, rebuilds the PDF from the patched Markdown into the noarch `plm01-doc`, installs the runtime in `%{_datadir}/plm01/runtime`, and `%check` runs the suites that need nothing beyond mc6801-tools, sim6801, python3 and groff (all but xroar-mc10, xroar-alice and mame-psionxp) |
| `test` | runs the suites rt, man, lex, parse, err, run, obj, mc10, xroar-mc10, xroar-alice, psion, mame-psionxp, hx20, hex20, fuzz, run6303, obj6303, fuzz6303 (the xroar ones skip themselves without XRoar or the ROMs, mame-psionxp without MAME or the ROMs, hex20 without hex20 or the ROMs) |
| `rt-test`, `man-test`, `lex-test`, `parse-test`, `err-test`, `run-test`, `obj-test`, `mc10-test`, `xroar-mc10-test`, `xroar-alice-test`, `psion-test`, `mame-psionxp-test`, `hx20-test`, `hex20-test`, `run6303-test`, `obj6303-test` | one suite each |
| `fuzz-test N=200`, `fuzz6303-test N=200` | the fuzz suite with N seeds (the generator is built with `$(CC)`, which the Makefile exports); `fuzz6303` with `--cpu 6303` |
| `run F=x.plm` | compiles, assembles, links and runs one program (`tests/run_tests.sh one`), then prints its output and `rc=N` |
| `docs` | build `docs/*.pdf` from the Markdown (pandoc + xelatex) |
| `clean` | remove `build/` |

**CI.** `.github/workflows/ci.yml`: `make test` with gcc and clang in a `fedora:44` container (make, the compiler, python3, groff and diffutils), with mc6801-tools' `as`, `ar` and `ld` directories (as01, ar01, ld01, objcopy01) and sim6801 built from their masters and put on PATH, so a change there that breaks plm01 shows; the xroar-mc10, xroar-alice, mame-psionxp and hex20 suites skip themselves there (no XRoar, no MAME, no hex20, no ROMs). Failing runs upload `build/tests/`.

**Test runner.** `tests/run_tests.sh SUITE` runs one suite; man, lex, parse and err need only plmc01, python3 and groff. rt, run, obj, mc10, xroar-mc10, xroar-alice, psion, mame-psionxp, hx20, hex20, fuzz and `one` look up as01, ld01, objcopy01 and sim6801 through `need_tools()` only when such a suite runs: from PATH, or `AS01=`, `LD01=`, `OBJCOPY01=`, `SIM6801=` (the Makefile exports them), failing with exit status 2 and the project's URL if one is missing; programs run in `sim6801 --io 0xFF00` (`SIMIO`). M6: `run6303`, `obj6303` and `fuzz6303` call `cpu_6303()` (`CPUARGS=(--cpu 6303)` for plmc01, `SIMCPU=(-c 6303)` in `SIMIO`) and then the run, obj and fuzz suites, whose test names and `build/tests` files use `$SUITE`; with `CPUARGS` empty, `compile_plm` fails on any HD6301 line (`HD6301_OPS`) in the output. `fuzz N FIRST` (and `fuzz6303`) runs seeds FIRST to FIRST + N − 1. `compile_plm` and `link_prog` fail a test on any as01 or ld01 output. A run test's first lines may give options: `/* PLMCARGS: ... */` (line 1) to plmc01, `/* LDARGS: ... */` (lines 1-2) to ld01, `/* SIMARGS: ... */` (lines 1-3, M4) to sim6801; with `--vectors` among the compiler options the program is linked with `-Sruntime/vectors.ld` straight to S-records. (M3's `/* M4: ... */` skip lines and the obj suite's "not yet" went in M4.) M7: `psion` and `mame-psionxp` call `cpu_6303()` too; a `tests/psion` program's `/* PLMOB3ARGS: ... */` line (lines 1-3) gives plmob3 options; `psion_link` links at 0 and `$0101` with `psion.ld`, `psion_ob3` runs plmob3 and `ob3tool.py check`, `psion_run` loads the procedure (`ob3tool.py srec`) and the stand-in operating system linked for its address. M8: `hx20` calls `cpu_6303()`; `hx20_test` links with `hx20.ld`, runs plmhx20 and `castool.py check`, then `castool.py srec` and the stand-in ROM linked for the program's address. The hex20 suite (after M8) calls `cpu_6303()`; `hex20_build` links with `hx20.ld` and runs plmhx20, keeping the MEMSET address it prints, and `hex20_run` starts `tests/hx20/hex20.py` in the background, `HEX20_JOBS` (4) at a time; the results are checked in order at the end.

## Language subset (tiny core)
**Source**
- Input is case-insensitive.
- `$` is ignored inside identifiers and numbers.
- Comments are `/* */`.
- Identifiers start with a letter. `_` is not allowed, which keeps generated labels collision-free.
- Numbers take an optional base suffix `H B O Q D`. A hex number must start with a digit. Values must fit in 16 bits.
- Constants of one or two characters (`'A'`, `'AB'`) are numeric values, and `''` is a quote character. Longer strings are rejected.
- All PL/M reserved words are reserved, including ones for features that aren't implemented.

**Program structure**
- A program is `NAME: DO; decls stmts END [NAME];`, optionally followed by `EOF`.
- Declarations: `DECLARE X BYTE`, `DECLARE (A,B) ADDRESS`, `DECLARE A(10) BYTE`, `DECLARE (A,B)(5) ADDRESS`, `DECLARE X LITERALLY 'text'`, or a comma-separated list. They must precede the statements of their block.
- Labels and GOTO (manual 5.3, 9.1–9.3):
  - Any executable statement may carry labels (`A: B: stmt`).
  - A label is implicitly declared in the smallest enclosing block. Every DO block, of any kind, and every procedure is a block; an IF isn't.
  - Labels may be used before their definition.
  - A label on a DO statement belongs to the enclosing block.
  - A GOTO may target any visible label, so not one inside a nested block. Leaving a procedure is allowed only to a label at the outer level of the main program.
- BASED variables (manual 3.6.3):
  - `X BASED P` must come right after the name, and the base must be an already declared ADDRESS scalar that isn't BASED.
  - A BASED variable has no storage; every reference uses P's value at that moment.
  - BASED arrays are allowed. Parameters and iterative DO indexes can't be BASED.
- The dot operator (manual 4.1.3) gives an ADDRESS:
  - `.X`, `.A(i)`, and `.A` (element 0)
  - for a BASED variable, the base's value (plus the element offset)
  - `.P` for an outer-level procedure written without arguments
  - `.(constant list)` for numbers 0–255 and strings, stored with the code
- LITERALLY (PL/M-80 manual 6.4) is a parameterless macro whose text, up to 255 characters, is substituted as tokens:
  - Literals are block-scoped, and an inner declaration of any kind hides an outer literal.
  - A name can't be declared twice in one block if either declaration is a literal.
  - A LITERALLY can't be factored or dimensioned.
  - A literal that expands more than 32 levels deep is reported as recursive.
- Arrays:
  - The dimension is a numeric constant, 1–65535, and the array must fit in 64 KB.
  - `A(i)` is an element, usable in expressions and as an assignment target. Subscripts are any expression, zero-extended, and not range-checked.
  - An unsubscripted `A` means `A(0)`.
  - Arrays can't be parameters.
  - `LENGTH(A)`/`LAST(A)` are folded to constants, BYTE if 255 or less and ADDRESS otherwise (manual 11.1.2), unless the name is declared by the user. `SIZE(X)` is folded to an ADDRESS constant. 
  - `HIGH`, `LOW`, `DOUBLE`, `SHL`, `SHR`, `ROL`, `ROR` (manual 11.1.3–11.1.4), also only where the name isn't declared, become `E_BUILTIN` (`check_value_builtin`) and are compiled inline by `gen_builtin`, so no hooks or runtime routines are involved. A count of 0 (undefined in PL/M-80) leaves the pattern unchanged.
- INITIAL and DATA (manual 6.2.9):
  - Value lists (numbers, strings of any length, location reference ± numbers) fill a declaration's scalars in storage order, across factored names. They may be shorter than the declaration but not longer.
  - `(*)` takes the dimension from the list.
  - INITIAL is allowed only at the outer level of the main program; DATA anywhere, and it can't be assigned.
  - BASED variables and parameters can't be initialized.
- Structures (manual 3.5, 6.2.7):
  - `STRUCTURE (m [(dim)] BYTE|ADDRESS, ...)` is a type, usable with dimensions, factoring and BASED.
  - Members can't be factored, BASED or structures, and are laid out contiguously in order.
  - References are `X.M`, `X(i).M`, `X.M(j)` and `X(i).M(j)`.
  - Whole structures, or elements of structure arrays, can be used only as operands of `.` and the built-ins, which also allow the `LIST.M` shorthand.
  - Structures can't be parameters or iterative DO indexes.
- Names must be declared before use. Inner declarations hide outer ones.
- Procedures:
  - `P: PROCEDURE (a,b) [BYTE|ADDRESS] [EXTERNAL]; ... END [P];`
  - Parameters must be declared in the procedure body.
  - Procedures may be nested.
  - A typed procedure with no parameters is called by naming it in an expression.
  - The body of an EXTERNAL procedure may only declare its parameters.

**Statements**
- assignment, including multiple targets `A,B(i) = e` (evaluated once)
- `IF/THEN/ELSE`; ELSE binds to the nearest IF
- `[L:] DO; ... END [L];` (may declare variables), and `[L:] DO WHILE e;`, `[L:] DO I = a TO b [BY c];` and `[L:] DO CASE e;`, which may not
- iterative DO follows PL/M-80 manual 5.1.4:
  - the start value is evaluated once
  - the limit is re-evaluated before each pass, and the loop exits when the index is greater than it
  - the step is re-evaluated after each pass, and the loop exits when adding it wraps around
  - all three are converted to the index's type
  - the index must be a scalar variable
- DO CASE: cases count from 0, and null statements are cases. The manual leaves an out-of-range selector undefined; plmc01 range-checks it and runs no case.
- `CALL`, `RETURN [e]`, `HALT`, and the empty statement

**Operator precedence**, highest first:
1. unary `-` and `+`
2. `* / MOD`
3. `+ -`
4. relationals
5. `NOT`
6. `AND`
7. `OR XOR`

Operators group left to right.

**Semantics** (PL/M-80)
- BYTE is 8-bit unsigned and ADDRESS is 16-bit unsigned. All comparisons are unsigned.
- Constants of 255 or less are BYTE.
- `+ - MOD AND OR XOR`: BYTE op BYTE gives BYTE (wrapping at 8 bits for `+ -`). If either side is ADDRESS, the result is ADDRESS.
- `*` and `/` always give an ADDRESS result. `MOD` follows the `+ -` rule (BYTE MOD BYTE is BYTE). This was verified against the z80pack PL/M-80 language summary; the primary source is Intel's PL/M-80 Programming Manual (9800268B). The plan originally had MOD always giving ADDRESS, and was corrected before M8.
- One-character string constants are BYTE and two-character ones ADDRESS.
- Unary `-` and `NOT` keep their operand's type.
- Relationals give 0FFH or 0.
- IF and WHILE test only bit 0 of the condition.
- AND and OR are evaluated in full, without short-circuiting.
- `PLUS`/`MINUS` follow the `+ -` typing and add/subtract the carry (borrow); `SCL`/`SCR` rotate through it, `DEC` uses it and the half carry, and `CARRY`/`ZERO`/`SIGN`/`PARITY` read the flags. The 8080 compiler uses the CPU flags, which the manual calls unpredictable; plmc01 defines them as those of the last `+ - PLUS MINUS SCL SCR DEC` executed and keeps them in memory, as far as the program needs them: the carry (and, for BYTE operations when DEC is used, the half carry) in `RT_CC`, by `ROL` (or `TPA`/`STAA`); the result in `RT_RES`. PLUS, MINUS, SCL and SCR get the carry back with `LSR`; DEC puts carry and half carry into CC (leaving I) before `DAA`. Interrupt entry code (`RT_INTn`) saves and restores them.
- **No I/O ports:** PL/M-80's `INPUT(n)`/`OUTPUT(n)` (the 8080's `IN`/`OUT`) have no 6801 counterpart (its on-chip ports, like any device, are memory-mapped), so they are not provided: sema (`lookup()`) reports an undeclared `INPUT` or `OUTPUT` as not supported, pointing to a BYTE variable AT the device's address, and a program may declare the names for itself.
- **TIME** is `RT_TIME`, a loop of 5 × `RT_TIMEK` + 15 cycles per 100 µs (the same on the MC6801 and the HD6303), from the hooks' `RT_CYCLES100`. **MOVE** uses `RT_COPY`. **MEMORY** is the linker's end of the program's data (sema's predeclared name, ld01's `__end`; `sema_uses_memory` makes codegen import it in `.DATA`). **STACKPTR** reads and sets S (`TSX`/`DEX`, `INX`/`TXS`: see [Codegen](#codegen-srccodegenc)).
- Assigning ADDRESS to BYTE keeps the low byte. BYTE to ADDRESS zero-extends. Arguments and RETURN values are converted to the declared type.
- Division by zero gives a quotient of 0FFFFH and a remainder equal to the dividend. This is documented as something not to rely on.
- The order in which operands are evaluated is unspecified. The code generator evaluates the right operand first, except when it can be used directly as an instruction operand.

**Procedures** use static storage, as in classic PL/M, unless they are REENTRANT:
- Parameters and locals get fixed RAM slots, so every access is a plain extended-address access.
- Nested procedures can reach outer variables directly.
- Sema rejects recursion through procedures that aren't REENTRANT: for each one, `check_recursion` searches the call graph for a path back to it and reports the cycle.
- A typed procedure whose last statement can fall through (not RETURN, HALT, GOTO, or an IF/ELSE or DO block ending in them) gets a warning.
- **REENTRANT** procedures (outer level only, no nested procedures, not EXTERNAL) keep parameters and locals in a frame on the hardware stack, with no frame pointer (M4; see [REENTRANT frames](#reentrant-frames-m4) under Codegen). On the 6809 (plm09) the frame was addressed through Y (`PSHS Y`, `LEAS -n,S`, `TFR S,Y`; EXTERNAL calls saved Y); the 6801 has no register to spare.
  - Sema's `layout_frame()` assigns the offsets after the body is checked, from S + 1 between statements (the X that `TSX` gives there): variables from 0 in declaration order (`frame_size` bytes), then the return address (2 bytes), then the arguments, the last one nearest (`arg_size` bytes; plm09 had 4 bytes of saved Y and return address). Codegen emits the offsets as `EQU`s before the procedure and adds the stack depth at each access.
  - `check_block` predeclares the main program's REENTRANT procedures (`Symbol.pending`) so REENTRANT procedures can call them before their declaration, as the manual allows.
- `Symbol.dim` holds array sizes. `Symbol.storage` is `ST_FRAME` for the variables of REENTRANT procedures (`frame_off`, from S + 1 between statements; codegen's `in_frame()` leaves out BASED variables, which have no storage).
- **INTERRUPT n** is the 6801's vector at `$FFF0 + 2n` (M4, the maintainer's choice: the order of the vector table): 0 SCI, 1 timer overflow, 2 output compare, 3 input capture, 4 IRQ, 6 NMI; sema rejects 5 (SWI) and anything above 6 (`INTERRUPTS` = 7, `INT_SWI`), with `INTERRUPT n: the 6801's interrupts are 0 (SCI), 1 (timer overflow), 2 (output compare), 3 (input capture), 4 (IRQ) and 6 (NMI)`. plm09's numbers were 0 IRQ, 1 FIRQ, 2 NMI, so a plm09 program's INTERRUPT 0 and 2 compile here with another meaning (documented in the manual). Sema also records, per procedure, whether it has a MOVE (`Proc.moves`) or calls an EXTERNAL procedure (`Proc.calls_external`), for the interrupt entries.

**LITERALLY in the parser.** Substitution happens in the parser's token buffer, so sema and codegen never see literals.
- **Lexer:** strings are `T_STRING` tokens. The parser turns one- and two-character strings into constants, and `lex_tokens()` tokenizes a literal's text, located at the place it is used.
- **PUBLIC procedures:** sema checks them (outer level, not EXTERNAL, not a name as01 reserves) and lists them in `sema_public_procs`. Codegen's `emit_public_entry()` writes, after the procedure, an entry under its own name for EXTERNAL-convention callers: after `TSX` it copies the stacked words (argument i of n at `2+2*(n-1-i),X`) into the parameter slots and jumps to `P_X`; for a REENTRANT procedure it pushes them again in their declared widths (from the same X), calls `P_X`, drops them and returns (M4).
- **Modules:** every output is an object; `sema_main` (the outer block has statements) makes it the main module, which exports `PLM_MAIN`. Only the main module may have INTERRUPT procedures, `--vectors`, or INITIAL AT a number (its `PLM_MAIN` stores the values). `RT_CC`/`RT_RES` stay per module.
- **INCLUDE:** `skip_space()` treats a `$` in column 1 as a control line (`control_line()`); `$INCLUDE(file)`/`$IC(file)` pushes the reading position on a 16-deep stack and switches to the file (found by `find_include()`: the including file's directory, then the `-I` directories, as written and in lower case, ISIS `:Fn:` dropped), and the end of that file pops back to the end of the control line. The parser never sees file boundaries. `Loc.file` indexes `src_files` (util.c), so `error_at()`, the `--tokens` dump, codegen's source comments (`src_line(loc)`) and "already declared at FILE:N" name included files; LITERALLY bodies (`in_body`) neither see control lines nor end files. Other controls are skipped, with any parenthesized argument (which may hold quoted strings), and give a warning.
- **Scopes:** the parser keeps its own scope stack (`LitScope`) of declared names, pushed for the program, procedures and simple DO blocks.
- **Lazy expansion:** `peek_at(k)` expands positions 0..k, replacing a visible literal name by its tokens, which may expand in turn. Expansion depth is counted per token.
- **Raw names:** names being defined (DECLARE items, procedure and parameter names, labels, the program name, END labels) are read raw, by `next_raw_ident()` / `raw_type()`, and never expanded. This is what lets `DCL TWO BYTE` in an inner block hide an outer literal `TWO`.
- **Mixed lookahead:** `NAME: PROC` works with `PROC LITERALLY 'PROCEDURE'`, because the name and ':' are checked raw and only the third token is expanded.

**Rejected features.** Every unimplemented PL/M feature produces "... is not supported" rather than being misparsed:
- PUBLIC and EXTERNAL on variables
- `:=`

The full list of messages is in `plmc01.md`.

**Diagnostics** take the form `file:line:col: error: ...`. Compilation stops at the first error (codegen reports a few too, about INITIAL AT, and then removes the partly written output file). The exit status is 0 on success, 1 on an error, and 2 on bad usage.

## Codegen (src/codegen.c)

**M3 rewrote the code generator for the 6801** with code generation "A"
(see [The 6801 and the code generation plan](#the-6801-and-the-code-generation-plan)).
It keeps plm09's structure: one `gen_*` per construct, the evaluation
order (which the fuzz model mirrors), the names in the output and the
layout of the file; the emit layer is new. M4 added REENTRANT frames,
INTERRUPT entries and `--vectors` ([REENTRANT frames](#reentrant-frames-m4),
[Interrupts and the vector table](#interrupts-and-the-vector-table-m4)).

**Registers and evaluation**
- A BYTE result goes in B (A undefined) and an ADDRESS result in D. `CLRA` widens B to D, and is emitted only where a 16-bit value is needed (`gen_as`; a constant is loaded with `LDD #` at once). In BYTE code A is free (MUL, ROL/ROR, `TPA`, DEC use it).
- X is scratch: no value lives in X from one operand to the next, so every use of X loads it itself (`TSX`, `LDX base`, `LDX #V`, X = D) right before the instruction that needs it. That is what lets a stacked operand be reached by a `TSX` at the point of use.
- For a binary operator: evaluate the right operand and push it (`push()`: `PSHB`, or `PSHB`/`PSHA`, so the word is big-endian at `0,X`/`1,X`), evaluate the left, then combine through `opnd_begin()` (`TSX`) / `op 0,X` (or `1,X` for a low byte) / `opnd_end()` (`drop_bytes()`: `INS` for a byte, `PULX` per word; both leave A, B and CC alone, so a compare's flags and the carry survive). When the right operand is a constant, or a variable of the operation's width at a fixed location, it is used directly as the instruction operand (`simple_operand`, `OPND_IMM`/`OPND_MEM`).
- **Stack depth:** `depth` counts the bytes the current statement's code has pushed at the point being emitted; `push`, `pull`, `drop_bytes` and the few direct `PSHA`/`PULX` keep it. `gen_stmt` checks it is 0 before and after every statement (an internal error otherwise, so a broken balance shows at compile time). A stacked operand is on top (`0,X`), and a REENTRANT frame's variable at `TSX` / `op frame_offset+depth,X` (M4).
- X = D is `PSHB`/`PSHA`/`PULX` (`d_to_x`) and D = X `PSHX`/`PULA`/`PULB` (`x_to_d`): no `TFR`/`XGDX` on the 6801, and the stack rather than a scratch word keeps them safe from interrupts (and reentrant). Where the other register's old value is dead, the code calls `d_to_x_lose`/`x_to_d_lose`, which are `XGDX` with `--cpu 6303` (M6).
- 16-bit AND/OR/XOR are done as an A part and a B part (`ANDA`/`ANDB`, `ORAA`/`ORAB`, `EORA`/`EORB`).
- Each statement is preceded by its source line as a comment.

**Relationals**
- BYTE: `CMPB`; ADDRESS: `SUBD` (no `CMPD`; D isn't needed after a compare: a relational value reloads B, a condition branches). Then unsigned branches only (BLO/BHS/BHI/BLS/BEQ/BNE).
- To produce a value: `Bcc Lt; CLRB; BRA Le; Lt LDAB #$FF`. Don't load B before the branch, because that changes the flags.
- A comparison is 16-bit if either operand is ADDRESS.

**Conditions in IF and WHILE**
- If the condition's root is a relational, emit the compare followed by a long branch on the inverse condition.
- Otherwise use `LSRB` + `LBCC`.
- Statement control flow uses as01's long branches (`LBxx`/`LBRA`), which it relaxes to short ones in reach; calls are `LBSR` (`emit_call`), jumps `LBRA` (`emit_jump`), never `JSR`/`JMP` to a label, which as01 would warn about (`short branch would do`) when in reach.

**Labels and GOTO:**
- **Parser:** a statement's labels are read raw into `Stmt.labels` (each an `E_NAME`). Any of a DO's labels can close it with `END`. Literal scopes are pushed for every DO block.
- **Sema:**
  - Every DO body gets its own `Scope`.
  - `check_block()` first runs `collect_labels()` over the block's statements, descending into IF branches but not into nested blocks, so labels exist before the block's procedure bodies and statements are checked.
  - Labels are `SYM_LABEL` symbols with `owner` = the enclosing procedure; their assembler names are `G_X` / `Gn_X`.
  - `check_goto()` resolves the target through normal scope lookup, so labels in nested blocks are invisible. If the label's owner differs from the current procedure, it must be in scope 0 (the main program's outer level). Such a jump sets `Stmt.goto_out` and `sema_goto_out`.
  - A label/declaration clash is reported at the label.
  - LABEL declarations are entered first (`declare_label`, `Symbol.label_declared`); `collect_labels()` binds a definition at the outer level of the same block to the declared symbol instead of defining a new one. After the block is checked, a declared label that is used (or PUBLIC) but undefined is an error, and an unused one a warning.
  - `LABEL EXTERNAL` symbols take their exact name as assembler name and are never defined; GOTO treats them as main-program outer-level labels. `LABEL PUBLIC` symbols go in `sema_public_labels`, and codegen emits `NAME EQU G_NAME` for them.
  - Exact names in the assembly (EXTERNAL and PUBLIC procedures and labels) must not be names as01 reserves: `as01_reserved()` checks the registers `A B D X` and as01's instructions and directives that a PL/M name can spell (from as01's `keywords.c`, HD6301 instructions included).
- **Codegen:** labels are emitted before their statement's code, and a GOTO is `LBRA`. With `sema_goto_out`, `PLM_MAIN` starts with `STS RT_MAINS`, and a `goto_out` GOTO does `LDS RT_MAINS` first (STS/LDS store and load S itself on the 6801 as on the 6809, so the pair is consistent).

**INITIAL and DATA:**
- The parser attaches one `InitList` (items, plus a cursor) to all names of a declaration.
- Sema's `take_values()` walks each variable's scalars in storage order and builds `Symbol.init_vals`: numbers, or an `E_ADDR` plus an addend. A string supplies one character per BYTE and two per ADDRESS; `restricted()` checks the manual's restricted expressions. Leftover items are an error after the last name of the list.
- Codegen: INITIAL becomes `FCB`/`FDB` among the variables in `.DATA` and DATA the same among the code, with addresses as label expressions (`addr_text`). INITIAL AT a number gets a template in the code (`needs_template()`), which `PLM_MAIN`'s prologue copies there: `LDD #M_X` / `STD RT_CDST` (RT_COPY's destination word, imported under `.BSS`) / `LDX #template` / `LDD #n` / `LBSR RT_COPY`; then it computes each initial address with `gen_addr` and stores it.
- Constant lists are emitted last, because initial values can register them.

**AT:**
- The parser attaches one `AtSpec` to all names of a declaration; sema's `place_at()` evaluates it once with `restricted()` and gives each name the next offset (`Symbol.at_off`), after INITIAL so that `(*)` dimensions are known.
- A number makes the variable `absolute` (labels `M_X`); a location makes an alias, which inherits the target's `absolute` and `in_code`.
- Codegen emits an `EQU` instead of storage, after all the variables' storage (`emit_variables()`), so that no `EQU` refers forward. as01 picks direct addressing by itself for an absolute address in page zero (the 6801's internal registers and RAM).
- All variables are in one section (`.DATA`), in declaration order, so an alias may span several of them (the run test `initat`'s `BOTH`, over one variable with INITIAL and one without). ld01's `.BSS` (counter 4) is `NOLOAD` and not cleared, so it would also make variables without INITIAL start undefined where plm09's (and plmc01's) start as 0: `.DATA`'s `RMB` is stored as zeros. The flags and `RT_MAINS` are in `.DATA` too (5 bytes), so a non-main module's flags start as 0 as well. Putting a trailing run of uninitialized variables in `.BSS` would shrink the image (worth it for the ROM targets of M5), but it changes what such variables start as.
- INITIAL AT an alias needs no `ORG` (which as01 allows only with `-b`): `build_images()` follows the chain of aliases to the variable with storage (`at_root()`) and writes the values into a per-byte image (`Cell`) of the variables they land in, laid out in order in two regions (the data section, and DATA among the code). `emit_image()` then emits those variables as `FCB`/`FDB`/`RMB`. Values may run on into the next variables; a later alias replaces earlier values, and a word partly replaced becomes two bytes. Codegen reports values outside the region and initial addresses split or partly replaced (`error_at()`, which then removes the output file through `output_path`). INITIAL AT a number is copied there at start-up from a template (main module only).

**Structures:**
- The parser builds `StructType`/`Member` (`parse_members`); `member_suffix()` turns `NAME[(i)].M[(j)]` into `E_MEMBER`.
- Sema lays out the members (`declare_var`) and checks references (`check_member`).
- The flags `whole_ok` (operand of `.` or a built-in) and `shorthand_ok` (built-ins only) control where whole structures and `LIST.M` are allowed. `check_sub()` clears them for subscripts.
- In codegen, `const_offset()` folds constant references into a byte offset, so `fixed_location`/`based_location` work as for arrays. `gen_elem_offset()` sums the computed parts in D (`gen_scaled()`: a BYTE subscript times a size up to 255 that isn't a power of two with `LDAA #size` / `MUL`; otherwise the subscript widened and `scale_d()`: `ASLD` per bit for a power of two, `LDX #size` / `RT_MUL16` otherwise; two computed subscripts added through `TSX` / `ADDD 0,X`) and returns the constant part (member offset, constant subscripts), which `gen_elem_addr()` folds into the address (`ADDD #V_X+c`, or `ADDD #c` / `ADDD V_P` for a BASED structure).

**Array elements and BASED variables** (indexed addressing is only `n,X`, 0 ≤ n ≤ 255; no `D,X`, no `LEAX`)
- The parser can't tell `A(i)` from a call, so it builds an `E_CALL`. Sema turns it into `E_INDEX` (with `lhs` = subscript) when `A` is an array. Assignment targets are parsed as `E_INDEX` directly.
- **Constant subscript:** `fixed_location()` gives a variable plus a byte offset, used as an ordinary operand (`V_A+k`, extended or direct). This includes the shortcut that uses a simple right operand directly.
- **BASED, constant offset** (`based_location()`): `based_x()` loads X with the base (`LDX V_P`) and returns the offset for `k,X`; X doesn't disturb D, so a store needs no push. An offset over 255 is added in D (`LDD V_P` / `ADDD #k`, X = D), with D saved around it for a store (`keep_d`).
- **Computed subscript** (`gen_elem_x()`, X = the element's address):
  - a BYTE subscript of an array with elements of 1 to 4 bytes: the subscript in B, `LDX #V_A` (or `LDX V_P`), then `ABX` once per byte of an element (`ABX` adds B unsigned);
  - otherwise `gen_elem_addr()`: the offset in D, plus the address (`ADDD #V_A+c` or `ADDD V_P`), and X = D.
  - loads are then `LDAB 0,X` / `LDD 0,X`; stores push the value first, form X, pull the value (pulls leave X alone) and `STAB`/`STD 0,X`.
- **`gen_addr()`** builds an address in D: `LDD #V+k`; a BASED variable's base plus k; a computed element's `gen_elem_addr()`; `LDD #P` for a procedure; `LDD #Ln` for a constant list (`Pool`, emitted after everything that may register one).

**Iterative DO** (`gen_iter`):
1. store the start value in the index
2. top: compare the index with the limit and exit when it is greater (`LDx index` / `CMPB` or `SUBD limit` / `LBHI` when the limit is a simple operand; otherwise the limit is evaluated and compared with `CMPB`/`SUBD index` / `LBLO`)
3. the body
4. load the index, add the step (or `#1`), store the result, and `LBCC` back to the top. The carry flag is the wrap test, and `STAB`/`STD` leave C alone.

**DO CASE** (`gen_case`): a table of absolute addresses (`FDB Lcase`, relocated by ld01; the 6801 has no PC-relative addressing, so plm09's offset table would cost more):
- BYTE selector: `CMPB #n` / `LBHS end` (omitted when n > 255, as every value is then in range), `LDX #tab` / `ABX` / `ABX`;
- ADDRESS selector: `SUBD #n` / `LBHS end` (D − n borrows exactly when the selector is in range), `ASLD`, `ADDD #tab+2n` (2(sel − n) + tab + 2n = tab + 2·sel, mod 2^16), X = D;
- then `LDX 0,X` / `JMP 0,X`; every case but the last ends with `LBRA end`.

**Multiply and divide**
- BYTE*BYTE: `TBA` and the right operand in B, then `MUL` (A × B → D).
- Other products: `RT_MUL16` (X × D → D, X kept) with the left operand in D and the right in X (`LDX` of a simple operand, or the pushed one with a single `PULX`); the product doesn't care which is which.
- Division and MOD: `RT_DIV16` with X = left, D = right (`gen_x_d`: the left operand moved to X through the stack, the right pulled into D); quotient in D, remainder in X, which MOD moves to D.

**Built-ins and the flags**
- `save_flags()`: `ROL RT_CC` (carry into bit 0), or `TPA` / `STAA RT_CC` for a BYTE operation when DEC needs the half carry (the 6801's CC has H in bit 5 and C in bit 0, as the 6809's); `STAB RT_RES` twice / `STD RT_RES` for the result. `load_carry()` is `LSR RT_CC`. All are extended addressing (no direct mode for RMW instructions, and `RT_CC` is relocatable anyway).
- PLUS/MINUS: `load_carry`, `ADCB`/`SBCB`, plus `ADCA`/`SBCA` for ADDRESS (low byte first: `1,X` then `0,X` for a stacked operand).
- SCL/SCR: a computed count is counted down on the stack with `INC 0,X` first, then `DEC 0,X` / `BEQ` at the top of the loop: the 6801's `TST` clears C (the 6809's doesn't), but `INC` and `DEC` leave it alone (and 255 + 1 wraps to 0, which still makes 255 passes).
- SHL/SHR/ROL/ROR: `ASLB`/`ASLD`, `LSRB`/`LSRD`, rotates through A (`TBA` / `ASLA` / `ROLB`); a computed count with `TSX` / `TST 0,X` / `DEC 0,X`.
- DEC: the kept C and H ORed into CC with I unchanged (`LDAA RT_CC` / `ANDA #$21` / `PSHA` / `TPA` / `ANDA #$DE` / `TSX` / `ORAA 0,X` / `INS` / `TAP`), then `TBA` / `DAA` / `TAB` (`TAB` leaves C and H alone).
- CARRY: `LDAB RT_CC` / `ANDB #1` / `NEGB`. ZERO: `LDD RT_RES` / `SUBD #1` / `LDAB #0` / `SBCB #0` (`LDAB` leaves C alone). SIGN: `LDAB RT_RES` / `ASLB` / `LDAB #0` / `SBCB #0` (no `SEX`). PARITY: `LDAB RT_RES+1` / `RT_PARITY`.
- STACKPTR: the value of S, as `STS` stores and `LDS` loads it (the first free byte, one below the last byte pushed; the 6809's S points at the last byte pushed). Read: `TSX` / `DEX` / D = X; assigned: X = D / `INX` / `TXS`. Stack-only, so no scratch word.
- MOVE: count, source, destination evaluated in that order (count and source pushed), `STD RT_CDST`, `PULX` (source), pull D (count), `LBSR RT_COPY` (a count of 0 copies nothing, so no test).
- TIME: the count in B, `LBSR RT_TIME`. HIGH: `TAB`. DOUBLE: `CLRA`.
- MEMORY: `__end`, which ld01 defines after all data (`.BSS` included), imported under `.DATA` (no warning; an `EQU` can't name an import).

**Calls**
- *Internal procedures:*
  - If no argument contains a call, each argument is evaluated and stored straight into the callee's static parameter slot.
  - Otherwise every argument is evaluated and pushed first (in its declared width), then pulled into the slots in reverse order. This makes `F(1,F(2,3))` and `F(F(1,2),F(3,4))` work.
  - Then `LBSR P_X`. Results come back in B or D. A procedure ends with `RTS`, unless its last statement is a `RETURN`.
- *EXTERNAL procedures (the hook ABI):*
  - Each argument is pushed as a 16-bit word (`PSHB`/`PSHA`), left to right, and the last argument is also left in D.
  - `LBSR NAME` (imported: a `JSR`), then one `PULX` per argument (which leaves the result in D).
  - Hooks may change A, B, X and CC.
- *REENTRANT procedures* (M4): the arguments pushed in their declared widths, `LBSR P_X`, then `stack_up(arg_size)` (keeps D).
- *PUBLIC entries* (`emit_public_entry`): `TSX`, then each argument copied from `2+2*(n-1-i),X` (`+1` for a BYTE) to its slot, and `LBRA P_X` (n ≤ 126 keeps the offsets in range); for a REENTRANT procedure (M4) each is loaded the same way and pushed (`PSHB`, or `PSHB`/`PSHA`; X doesn't move), then `LBSR P_X`, `stack_up(arg_size)`, `RTS`.

### REENTRANT frames (M4)

Design "A" without a frame pointer: the 6801 has no Y or U, and keeping a
frame pointer in memory would make it a shared static (unsafe under
interrupts) or cost a register-to-memory dance at every access. The
frame is addressed from S, which the code generator knows exactly
because it tracks `depth`.
- **Layout** (sema's `layout_frame()`): offsets from S + 1 between
  statements: variables 0..`frame_size`−1 in declaration order (aliases
  inherit their target's place: `frame_offset()` follows `at_root()`),
  the return address, the arguments last to first. `emit_frame()` writes
  `Vn_X EQU off` (an alias `EQU` its target's name plus offset) before
  the procedure, so operands read `V2_N+2,X`.
- **Prologue/epilogue:** `stack_down(frame_size)`: `PSHX` per two bytes
  and `DES` for an odd one (contents undefined, as plm09's `LEAS`) up to
  16 bytes; otherwise `TSX`, D = X, `SUBD #n`, X = D, `TXS` (S = X − 1).
  `gen_epilogue()` (RETURN, or falling off the end):
  `stack_up(frame_size)`, `RTS`. `stack_up(n)` keeps D (the result): `PULX`
  per two bytes and `INS` up to 16; otherwise D is pushed, X = S0 + n − 1
  computed (S0 = S before the push), D pulled and stored at `0,X` (the top
  two bytes being dropped), `TXS`, and D pulled from there. Everything
  stays above S at every instant, so an interrupt can come anywhere;
  `depth` isn't involved (the frame is below every statement's pushes).
- **Access:** every variable reference goes through `var_op()` (or
  `opnd_begin()` for a right operand, `gen_elem_x()` and `gen_addr()`):
  for a frame variable, `frame_x(v, off, span, keep)` emits `TSX` and makes
  `xop(k)` give `Vn_X+off+depth+k,X` when `frame_offset + off + depth +
  span` ≤ 255; past that it computes X = S + 1 + offset + depth (`TSX`, D =
  X, `ADDD #Vn_X+off+depth`, X = D) and `xop(k)` gives `k,X`, saving D
  first when `keep` has `KEEP_D` (an instruction that uses D: stores,
  compares, adds) and CC too with `KEEP_CC` (the iterative DO's store,
  whose carry `LBCC` tests: `TPA`/`PSHA` ... `PULA`/`TAP`). `TSX` changes no
  flag, so the short form needs no saving. `simple_operand()` accepts
  frame variables (`OPND_MEM` with `in_frame(sym)`); `opnd_begin(o, w)`
  points X at them with `KEEP_D` (the left operand is in D); the places
  that used a simple operand without `opnd_begin` (BYTE and 16-bit `*`,
  `gen_x_d`, `gen_iter`) now call it, and `gen_x_d` pushes the left
  operand while X is busy with the frame. Elements with a BYTE subscript
  and 1–4-byte elements: `TSX`, `ABX`×size, `Vn_A+depth,X` (if within
  reach; otherwise the address is computed). Computed element addresses
  add S + 1 + offset + depth to D (`push`, `TSX`, D = X, `ADDD 0,X`,
  `ADDD #Vn_A+c+depth`, `PULX`); `.X` of a frame variable is `TSX`, D = X,
  `ADDD #Vn_X+off+depth`.
- **Calls:** arguments pushed in declared widths (counted in `depth`, so
  the next argument's frame accesses are right), `LBSR P_X`,
  `stack_up(arg_size)`, `depth -= arg_size`. EXTERNAL calls from frame
  code need nothing (plm09 saved Y): the hook's words are pushed and
  counted like any others.
- **GOTO out** of a REENTRANT procedure or an interrupt handler: `LDS
  RT_MAINS` discards the frames with everything else; `depth` is 0 at
  every statement, so a GOTO within a procedure stays `LBRA`.
- **Cost:** the fuzz suite pads half its REENTRANT programs' frames with
  a 236- or 300-byte array (by seed) so the long form is exercised, and
  `run/bigframe` covers every access form past 255. Declaration order is
  kept (an alias may span several variables), so scalars after a big
  array are far; reordering scalars first is a possible optimization.
  `run/reentrant` is 1223 bytes of code on the 6801 against 1395 on the
  6809 (`size01`/`size09` of the objects).

### Interrupts and the vector table (M4)

- **Entries** (`emit_interrupt_entries()`, after the procedures): `RT_INTn`
  per INTERRUPT procedure. The 6801 stacks CC, B, A, X and PC on every
  interrupt (7 bytes; no FIRQ-style partial frame), so no register is
  saved; the entry pushes what the interrupted code keeps in memory:
  `RT_CC` (`LDAA`/`PSHA`) if `sema_carry || sema_half`, `RT_RES`
  (`LDX`/`PSHX`) if `sema_result`, and `RT_CDST`, `RT_CSRC`, `RT_CEND`
  (`LDX`/`PSHX` each, imported under `.BSS`) if `may_copy(p)`: the
  procedure or any procedure it reaches through `Proc.callees` has a MOVE
  or calls an EXTERNAL procedure (which might be another module's MOVE;
  the hooks count too, which is conservative). Then `LBSR P_X`, the
  words pulled back in reverse, `RTI`. No DP to set (plm09 cleared DP).
  The words are saved rather than RT_COPY made reentrant: a stack-based
  RT_COPY was rejected in M2 (X can't reach a stack slot other than the
  top without `TSX`, which loses it).
- **Installation:** `PLM_MAIN` (after the INITIAL templates) does `LDX
  #RT_INTn` / `LDAB #n` / `LBSR PLM_SETINT` per procedure.
- **`--vectors`:** location counter 15 with eight `FDB`s, `$FFF0`–`$FFFF`
  (SCI, TOF, OCF, ICF, IRQ, SWI, NMI, reset): `RT_INTn` where there is a
  procedure, `RT_START` (imported) for reset, 0 otherwise (SWI too).
  Main module only (`fatal`). `runtime/vectors.ld` places it.
- **Tests:** `run/interrupt` (plm09's, adapted: see [Test
  suites](#test-suites)), `run/intvec` (interrupts 0–3, which sim6801
  can't raise: `PLM_SETINT`'s stores read back, each entry run by copying
  it into IRQ's vector and raising IRQ), `run/vectors` (`--vectors` with
  `sim6801 --rom 0xFFF0 --reset`, so only the table fills the vectors and
  the run starts from reset; the entries' order checked), `run/org`
  (`--vectors` at `-T0x2000`), `rt/setint`.

### HD6301/6303 code (M6)

`--cpu 6301` or `6303` sets `CodegenOptions.hd6301` (codegen's `hd6301`);
`6801`/`6803`, the default, leave the output exactly as before: the
generated `.s` of every run, obj, mc10 and fuzz (seeds 1–500) program was
compared byte for byte before and after M6.

- **How as01 learns it:** the module starts with as01's `CPU 6301`
  directive (before `.TEXT`; it must come before the first instruction),
  so an HD6303 `.s` assembles with plain `as01`, as everything else in
  the suites does, and can't be assembled for the 6801 by mistake. as01
  writes revision byte 2 (`CPU hd6301` in `objdump01 -h`) in the object;
  ld01 marks the executable for the HD6301 if any module is, and links
  it with the MC6801 runtime and hooks (revision 0) and with 6801-only
  modules without any message (checked: the run6303/obj6303 suites fail
  on any ld01 output). So there is one runtime for both: it is MC6801
  code, which the HD6301 runs.
- **`XGDX`** (1 byte, 2 cycles on the HD6303, against 3 bytes and 11–12
  cycles for `PSHB`/`PSHA`/`PULX` or `PSHX`/`PULA`/`PULB`): `d_to_x_lose()`
  and `x_to_d_lose()` where the old value is dead (`gen_elem_x`'s computed
  address, `gen_x_d`'s X = left for `/` and `MOD`, `MOD`'s remainder, `.X`
  of a frame variable, a STACKPTR read, an ADDRESS DO CASE selector, the
  6801 path of `frame_x` when CC must be kept); twice in a row it keeps D,
  which the 6801 sequences had to push and pull: `frame_x()`'s long form
  (`TSX`, `XGDX`, `ADDD #off`, `XGDX`, so `KEEP_D` costs nothing;
  `KEEP_CC` still pushes D and CC, since `ADDD` changes CC and `TPA`
  changes A), `based_x()` past 255 (`LDX base`, `XGDX`, `ADDD #off`,
  `XGDX`), `stack_down()`/`stack_up()` for frames and argument lists of
  more than `HD6301_STACK_LOOP` (12) bytes (`TSX`, `XGDX`, `SUBD`/`ADDD
  #n`, `XGDX`, `TXS`: 7 bytes, 9 cycles, D kept; 12 bytes of `PULX` are 6
  bytes and 24 cycles, 13 or more are at least as long), `gen_elem_addr()`
  in a frame (`TSX`, `XGDX`, `TSX` for D = S + 1). Setting STACKPTR with
  more targets after it gets D back with `DEX`, `XGDX`.
- **`AIM`/`OIM`/`EIM`** (`gen_bit_assign()`, before `gen_expr` in
  `S_ASSIGN`): a single target V and an expression `V op c` or `c op V`
  (AND, OR, XOR, same type), V the same reference on both sides
  (`same_expr()`: names, subscripts and members compared structurally, no
  procedure call), not MEMORY or STACKPTR. One instruction per byte
  whose mask isn't the identity (`$FF` for AND, 0 for OR and XOR); none
  changing leaves it to the 6801 code. They have only direct and indexed
  forms, and plm01's variables are relocatable `.DATA` (not `DPAGE`), so
  `bit_reach()` finds: direct for a variable AT a number whose bytes are
  in `$00`–`$FF` (`abs_address()` follows aliases; the forward `EQU` of
  `M_X` is fine for as01), otherwise X as the 6801 code reaches V
  (`frame_x`, `based_x` up to 255, `gen_elem_x`) or `LDX #V_X+off`
  (`bit_setup()`, `bit_at(k)`). With `LDX #`, a BYTE is 6 bytes and 10
  cycles against `LDAB`/`ANDB`/`STAB`'s 8 and 10, but an ADDRESS with
  both bytes changing would be 9 bytes and 17 cycles against
  `LDD`/`ANDA`/`ANDB`/`STD`'s 10 and 14, so that case is left alone. In a
  frame (`TSX`, `AIM #m,off,X`: 4 bytes, 8 cycles, against 7 and 11), a
  base, or a computed element (whose address the 6801 code computes
  twice, around a push of the value) they always gain.
- **`TIM`** (`gen_bit_test()`, first in `gen_cond_false`): `(V AND c) = 0`
  or `<> 0` (0 on either side, c on either side of AND; `LBNE`/`LBEQ` to
  the false label), when c's bits are in one byte of V (an ADDRESS mask
  in one byte tests that byte), and `V AND c` alone, which tests bit 0
  (`TIM #(c AND 1)`; a mask of 0 is always false, as the 6801 code
  finds). The 6801 code is `LDAB`/`ANDB`/`CMPB #0` (or `LSRB`); for a
  bare `V AND c` reached by `LDX #`, `LDX`/`TIM` would be as long, so
  that case is left alone. `IF V THEN` alone (bit 0 of V) isn't changed:
  `TIM` is no shorter than `LDAB`/`LSRB` anywhere.
- **Flags:** AND, OR and XOR don't set PL/M's flags (only `+ - PLUS
  MINUS SCL SCR DEC` call `save_flags()`), so the memory forms, which
  change only N, Z and V, are safe; `RT_CC`/`RT_RES` are untouched as
  before.
- **`SLP` isn't used.** The compiler never waits for an interrupt: `HALT`
  is `LBRA PLM_HALT` (after `CLI` when the module has INTERRUPT
  procedures), and the hooks decide what halting means (the sim, mc10
  and example hooks exit, none uses `WAI`). `SLP` stops the clock until
  an interrupt, also a masked IRQ (sim6801 then goes on after the `SLP`),
  where `WAI` stacks the registers and takes the interrupt; so a hooks
  library for an HD6303 machine may use `SLP` in its `PLM_HALT` (a
  low-power wait for interrupts in a loop), but the compiler has nothing
  to replace.
- **The runtime stays MC6801 code.** Its routines would gain little from
  `XGDX` (`RT_DIV16` and `RT_MUL16` keep their operands on the stack; see
  TODO), and a second library would need a `-L` per CPU. `RT_TIME`'s
  loop takes the same cycles on both processors (after M6: see the
  runtime section), so the same hooks are right for both, and `run/time`
  and the rt suite (run on both) check it.
- **Tests:** `run6303`, `obj6303` and `fuzz6303` compile the run, obj and
  fuzz programs with `--cpu 6303` and run them in `sim6801 -c 6303`, with
  the same expected output; the default suites (run, obj, mc10, fuzz,
  xroar) run on the MC6801, where an HD6301 opcode stops sim6801 with
  status 125, and `compile_plm` also fails any default `.s` with a `CPU`,
  `XGDX`, `SLP`, `AIM`, `OIM`, `EIM` or `TIM` line, as plm09's os9 suite
  greps for `JSR`. `run/bitops` has every form (page zero through an
  alias, extended, near and far frames, bases, computed elements and
  members, one and two bytes, each `TIM` case, `WHILE`, a 13-byte frame,
  STACKPTR among other targets, an ADDRESS DO CASE), with the same output
  on both processors; its `HD6301-USES:` line makes run6303 check that the
  code has `XGDX`, `AIM`, `OIM`, `EIM` and `TIM`. 3000 fuzz seeds passed
  on the MC6801 and 6000 with `--cpu 6303`.

**Measurements** (bytes of the module's `.TEXT`, from `objdump01 -h`;
cycles of the whole run, runtime and hooks included, from `sim6801
--cycles`; the fuzz programs averaged over seeds 1–200, by kind):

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

The HD6303's shorter counts for many MC6801 instructions (`TSX`, `INX`,
`ABX`, `ASLD`, `ADDD`, ... one cycle less or more) give the 6801 code
2–15% on it; `--cpu 6303` adds 8% on average for the fuzz programs (size
8%), 42% (size 26%) for `bigframe`, whose frames are past 255 bytes, 10%
for `structs`, 26% for `bitops`, and nothing for programs without
frames, element addresses, `/`, `MOD` or bit operations on variables
(`arith`, `loops`). Pushing a word with `XGDX`/`PSHX` (5 + 2 cycles
against `PSHB`/`PSHA`'s 8) would save one cycle per stacked operand and
wasn't done.

**Names in the output**
- global variables `V_X`
- variables and parameters of nested scope n: `Vn_X`
- variables AT a fixed address: `M_X` / `Mn_X`
- procedures `P_X` / `Pn_X`
- statement labels `G_X` / `Gn_X`
- compiler labels `Lnnn`
- runtime routines and data `RT_*`
- fixed hook entry points `PLM_*`
- externals keep their exact name (not a name as01 reserves)

These can't clash with user names because PL/M identifiers have no `_`.

**Output file shape** (as01; `codegen()`)
1. `.TEXT`, `EXPORT PLM_MAIN` in the main module, and an `EXPORT` for each PUBLIC procedure and PUBLIC label (no `SETDP`: the direct page is always page zero)
2. `PLM_MAIN` (main module only: it saves S for GOTOs out of procedures, clears the flags, copies the INITIAL AT a number templates in, calls `PLM_SETINT` for each INTERRUPT procedure), then each non-EXTERNAL procedure (a REENTRANT one after its frame's `EQU`s, `emit_frame()`), PUBLIC entries, `NAME EQU G_NAME` for PUBLIC labels, the interrupt entries `RT_INTn` (`emit_interrupt_entries()`), DATA and templates (`emit_code_data()`)
3. `.DATA` (`emit_variables()`): `RT_MAINS`, `RT_CC`, `RT_RES` as needed, every variable in declaration order (`RMB`, or `FCB`/`FDB` for INITIAL and INITIAL AT values, `emit_image()`), then every AT alias's `EQU`; `IMPORT __end` if MEMORY is used
4. `.TEXT` again: the constant lists (after anything that may use one); with `--vectors`, `LOC 15` and the vector table, then `.TEXT`
5. an `IMPORT` for each name `need()` collected (runtime and hook routines through `call_rt()`, EXTERNAL procedures and labels through `ext()`), then `.BSS` and `IMPORT RT_CDST` if MOVE or a template uses it, and `RT_CDST`, `RT_CSRC`, `RT_CEND` if an interrupt entry saves them (`bss_imports`: ld01 warns about an import under another counter than its definition), then `END`

crtplm.o's `RT_START` saves the caller's S in `RT_ENTRYS`, loads S from `RT_STACKTOP` unless that is 0 (keeping the caller's stack), then `JSR PLM_MAIN`, `CLRB`, `JMP PLM_EXIT` (see [Runtime libraries and targets](#runtime-libraries-and-targets)).

**The hooks contract** (the 6801's since M2, with `RT_TIMEK` a byte holding (`RT_CYCLES100` − 13) / 5 for `RT_TIME`, the same on the MC6801 and the HD6303 (M2–M6: an `EQU` (`RT_CYCLES100` − 7) / 6); plm09's was (`RT_CYCLES100` − 4) / 8). A hooks module (`hooks.s`, as01 source) must define and export:
- `RT_STACKTOP`
- `PLM_EXIT` (exit status in B; must not return)
- `PLM_HALT`
- `PLM_SETINT` (B = interrupt number 0–4 or 6, X = entry routine), only for programs with INTERRUPT procedures
- `RT_CYCLES100` (cycles in 100 µs) and `RT_TIMEK` (a byte, `FCB (RT_CYCLES100-13)/5`), only for programs using TIME
- one label per EXTERNAL procedure the program uses

Other details:
- Mnemonics are always emitted with a leading tab; only as01's own directives are used (`FCB`, `FDB`, `RMB`, `EQU`, `.TEXT`/`.DATA`/`.BSS`, `EXPORT`/`IMPORT`, `END`).
- `HALT` becomes `LBRA PLM_HALT`, after `CLI` in a module with INTERRUPT procedures. ENABLE/DISABLE are `CLI`/`SEI`; a CALL of an INTERRUPT procedure is followed by `CLI`.

**Size.** Correctness came first (code generation "B", a pool of temporaries, is the later optimization). Even so the 6801 output of the run tests is 3–14% smaller than plm09's 6809 output for the same programs (`size01` and `size09` of the objects: arith 506 bytes against 522, arrays 1036/1129, structs 1453/1669, case 1162/1252, builtins 590/677), mostly because as01 relaxes long branches and calls (`LBcc`/`LBSR` 2 bytes when in reach; as09 keeps them long) and the 6801's register transfers are one byte; what costs more is a stacked operand (`TSX` / `op 0,X` / `PULX` against `op ,S++`) and element addresses (X = D through the stack).

**Driver options**
- `-o FILE`
- `-I DIR`
- `--cpu 6801|6803|6301|6303` (M6; `CodegenOptions.hd6301`; an unknown processor is a usage error, exit status 2)
- `--vectors` (main module only; M4)
- `--tokens`, `--ast` (debug dumps, used by the golden tests)
- `-h`

## Runtime libraries and targets

M2 rewrote plm09's runtime for the 6801, keeping its names, its link
scheme and the hook ABI. All of it is as01 source, assembled in place by
`make` (so `-Lruntime -Lruntime/TARGET` finds it in the source tree as in
the installed one, `DATADIR/plm01/runtime`):

- `crt0.s` → `crtplm.o` (`ld01 -Cplm`, linked first, `ENTRY RT_START`): saves the caller's S in `RT_ENTRYS` (`.BSS`), `LDX #RT_STACKTOP` / `BEQ` / `TXS` unless that is 0, `JSR PLM_MAIN`, then `CLRB` and `JMP PLM_EXIT`. No DP to set. `TXS` gives S = X − 1, and the 6801 stores a pushed byte at S before decrementing it, so `RT_STACKTOP` keeps plm09's meaning: the stack is the memory below it. `RT_STACKTOP` = 0 keeps the caller's stack, for hooks that return through `LDS RT_ENTRYS` / `RTS`.
- `libplm.a` (ar01), one module per routine so ld01 links only those a program imports:

| Routine | In | Out | Changes |
|---|---|---|---|
| `RT_MUL16` | X = left, D = right | D = low 16 bits of X × D | A, B, CC; X restored (left) |
| `RT_DIV16` | X = dividend, D = divisor | D = quotient, X = remainder; ÷0 gives `$FFFF` and the dividend | A, B, X, CC |
| `RT_COPY` | X = source, D = count, `RT_CDST` = destination | copies upwards; X = source + count, `RT_CDST` = destination + count | A, B, X, CC |
| `RT_TIME` | B = n | waits n × 100 µs | B, X, CC |
| `RT_PARITY` | B | B = `$FF` if even parity, else 0 | A, B, CC; X kept |

  - **No `,S` addressing:** `RT_MUL16` and `RT_DIV16` push their operands and reach them with `TSX` / `n,X` (re-done after each push, since X doesn't follow S); `RT_MUL16` ends with three `PULX`, the last of which gives back the left operand (cheaper than six `INS`, and it makes X preserved). Both are reentrant, as in plm09. `RT_DIV16` has no `CMPD`: it subtracts the divisor and adds it back when that borrows. The remainder never needs a 17th bit (it is at most the dividend's prefix).
  - **`RT_COPY` (no Y):** plm09 copied D bytes from X to Y. The 6801 has one index register, so only one pointer can live in a register: the source stays in X, and the caller stores the destination in the word `RT_CDST` (in `.BSS`, exported by `copy.o`; codegen `IMPORT`s `RT_CDST` under `.BSS` and `RT_COPY` under `.TEXT`). The loop swaps X between the source and the destination through `RT_CSRC`, and ends when X reaches `RT_CEND` = source + count (`CPX`; 46 cycles a byte), so a count of 0 copies nothing (plm09 required D > 0) and the pointers may wrap past `$FFFF`. A stack-based alternative was rejected: moving X into a stack slot other than the top needs `TSX`, which loses X. So `RT_COPY` isn't reentrant; M4's interrupt entries save the three words (`copy.o` exports `RT_CSRC` and `RT_CEND` too) when the INTERRUPT procedure may MOVE (see [Interrupts and the vector table](#interrupts-and-the-vector-table-m4)).
  - **`RT_TIME`'s arithmetic (CPU-neutral since after M6):** per unit `LDAA RT_TIMEK` (extended, 4) + `RT_TIMEK` × (`SUBA #1` 2 + `BNE` 3) + `BRN` (3) + `BRN` (3) + `SUBB #1` (2) + `BNE` (3) = 5 × `RT_TIMEK` + 15 cycles. Every one of these takes the same cycles on the MC6801 and the HD6301/6303 (both data sheets, as sim6801 counts them), unlike M2's loop (`LDX #`, `DEX`, `NOP`, `DECB`: 6 × `RT_TIMEK` + 10 on the 6801, 4 × `RT_TIMEK` + 8 on the 6303), so one hooks formula serves both. The two `BRN`s make a unit exactly 100 cycles at 1 MHz with `RT_TIMEK` = 17. `RT_TIMEK` is a byte in the hooks, `FCB (RT_CYCLES100-13)/5`, the nearest whole number to (`RT_CYCLES100` − 15) / 5, so a unit is within 2 cycles of `RT_CYCLES100` (exact when it is a multiple of 5); it must be 1 to 255 (`RT_CYCLES100` 18 to 1290). It is a byte, not an `EQU`, because the counter is A (no CPU-neutral 16-bit decrement exists: `DEX` and `SUBD` differ) and as01 needs an absolute value for an 8-bit immediate operand. TIME(0) costs `CMPB #0` + `BEQ` + `RTS` = 10 cycles after the `JSR`, TIME(n) 10 + n units. The rt suite measures TIME(1), TIME(3) and TIME(255) minus TIME(0) with sim6801's cycle counter: 100, 300 and 25500 exactly, under both `sim6801` and `sim6801 -c 6303` (the rt suite runs every program on both). (plm09's 6809 loop gave 104 a unit.)
- `TARGET/hooks.s` → `TARGET/libhooks.a`, chosen by `-Lruntime/TARGET -lhooks`. Hooks export `RT_STACKTOP`, `RT_CYCLES100`, `RT_TIMEK` (a byte the hooks compute: as01 can't compute with an import), `PLM_EXIT`, `PLM_HALT`, `PLM_SETINT` and their procedures (`PUTCH`, `PUTDEC`, `GETCH`, `EXIT`).
  - **The hook ABI** (plm09's): each argument pushed as a word, low byte first (`PSHB`, `PSHA`), left to right; the last also in D; the caller pops (plmc01's code: one `PULX` per argument, which keeps D); after `TSX` the return address is at `0,X` and the last argument at `2,X`, plm09's `2,S` offsets. Hooks may change A, B, X, CC.
  - **`sim`** (`sim6801 --io 0xFF00`, sim6809's address, clear of the vectors at `$FFF0`): `RT_STACKTOP` `$FF00` (stack from `$FEFF` down, just below the I/O block); `RT_CYCLES100` 100 (sim6801 counts data-sheet cycles; 100 per 100 µs is a 1 MHz E clock, as plm09 chose for sim6809); `PLM_EXIT` writes B to +2 (and loops, though sim6801 stops after that instruction); `PUTCH` +0, `GETCH` +1 (0 at end of input), `PUTDEC` `STD` +4/+5. `PLM_SETINT` (M4) stores X at `$FFF0 + 2B` for B = 0–4 or 6 (RAM in sim6801 without `--rom`; `PSHX`, `LDX #$FFF0`, `ASLB`, `ABX`, then the handler pulled into D and `STD 0,X`), and does nothing for 5 (SWI) or above 6. Only IRQ and NMI can happen in sim6801 (no on-chip peripherals). (M2 had kept plm09's 0 IRQ / 2 NMI as an interim.)
  - **`example`**: a template linked as an object in place of `-lhooks`, on the 6801's on-chip SCI (RMCR `$10`, TRCSR `$11`, RDR `$12`, TDR `$13`): every MC6801/6803 and HD6301/6303 has it, where plm09's MC6850 ACIA needs a board built around one. There is no hook called at start-up, so `PUTCH` and `GETCH` set the SCI up on first use (RMCR `$05`: internal clock, E/128, 9600 baud with a 4.9152 MHz crystal; TRCSR TE+RE), unless it is already enabled (by a monitor), whose settings are then kept. `RT_CYCLES100` 123 (E = 1.2288 MHz), `RT_STACKTOP` `$8000`, `PUTDEC` through `RT_DIV16` with a 0 byte on the stack below the digits, `PLM_SETINT` empty (use `--vectors`). sim6801 has no on-chip peripherals, so the rt suite only assembles it and links it with `hooks.s`' `PLM_MAIN`.

**ld01, unlike ld09:** `.BSS` is location counter 4, a real `NOLOAD` section after the data (not in the file, not zeroed), so the runtime keeps only scratch words there that it writes before reading (`RT_ENTRYS`, `RT_CDST`, `RT_CSRC`, `RT_CEND`). An import under another location counter than its definition gets a warning (`... is imported under LOC0 in t.o, but defined in LOC4 in ...`), which the suites treat as a failure, so `RT_ENTRYS` and `RT_CDST` (and the interrupt entries' `RT_CSRC`, `RT_CEND`) are imported under `.BSS`. **ld01 scripts:** `runtime/vectors.ld` (M4) is `ld01 -P -T0x0100`'s default script with `OUTPUT_FORMAT(srec)` and location counter 15 moved out of `.data` into `.vectors 0xFFF0 : { KEEP(*(LOC15)) }` (with an `ASSERT` that it is 16 bytes); `-T` still moves `.text` (ld01 lets `-T`/`-D` override a script's `.text`/`.data` address), and `__end` (MEMORY) stays after `.bss`. ld01 reads every object and library before resolving, so the order of `-lhooks -lplm` doesn't matter (ld09 needed hooks before libplm). `ld01 -T` takes C numbers or `$hex` (`-T0x0100`, not ld09's `-T0100`). as01 warns `short branch would do` for a `JSR`/`JMP` that a `BSR`/`BRA` reaches; `LBSR`/`LBRA` pick the short form themselves.

as01 facts to keep in mind (from mc6801-tools' notes): location counters 0–1 text, `.DATA` 3, `.BSS` 4; `ORG` only with `-b`; `ENTRY` is a directive; `DPAGE n` makes a counter page-zero data, range-checked by ld01; long branches are relaxed to short ones when in reach (no `LBRN`); `-c 6301` or a `CPU` directive enables the HD6301's instructions, recorded in the object.

**Targets** (each a `runtime/TARGET/hooks.s`):

| Target | Milestone | Notes |
|---|---|---|
| `sim` | M2 (done) | sim6801 with `--io 0xFF00`: sim6809's I/O block (put/get character, exit status, print decimal, interrupt lines, timer, cycle counter) |
| `example` | M2 (done) | a template on the 6801's on-chip SCI, copied and edited for other boards |
| `mc10` | M5 (done) | the TRS-80 MC-10 with the 16K RAM pack, and the Matra Alice: ROM calls and RAM vectors, `.c10` cassette files by objcopy01, a stand-in ROM in sim6801, screen tests under XRoar (below) |
| `psion` | M7 (done) | the Psion Organiser II XP (HD6303X): the operating system's services and RAM vectors, programs as OPL procedures made by plmob3 (OB3 files for the Comms Link, OPK images), a stand-in operating system in sim6801, tests under MAME (below) |
| `hx20` | M8 | the Epson HX-20 (two HD6301s) |

### The MC-10 and Alice target (M5)

`runtime/mc10/hooks.s` runs programs under Micro Color BASIC on the Tandy
MC-10 with the 16K RAM pack and on the Matra & Hachette Alice, modelled on
plm09's CoCo hooks: ROM calls for the I/O, BASIC's stack kept
(`RT_STACKTOP` = 0) and the return to BASIC through `LDS RT_ENTRYS` /
`RTS`, CR newlines, and the interrupt vectors that the ROM sends through
RAM.

**The ROMs.** Studied in a scratch directory from MAME's `mc10.zip`
(`mc10.rom`, 8K at `$E000`) and `alice.zip` (`alice.rom`, 8K), never
copied into the repository: disassembled by wrapping each image in `FCB`s
for as01, linking it at `$E000` with ld01 and running `objdump01 -d`
(from any address, to resynchronize after tables). The two images differ
in 316 bytes, all within `$F85F`--`$F9C5`: the keyboard routine (AZERTY,
and the Alice's `POLCAT` has no `JSR $42A9` RAM hook at its entry) and
its tables. Everything else, every entry point and vector included, is
identical, so **one hooks library serves both**; separate `runtime/alice`
hooks would be a copy. What plm01 relies on, and how it was found:

| Address | What | How it was found |
|---|---|---|
| `$FFF0`--`$FFFF` | vectors: SCI `$4200`, TOF `$4203`, OCF `$4206`, ICF `$4209`, IRQ `$420C`, SWI `$420F`, NMI `$4212`, reset `$F72E` | the images' last 16 bytes |
| `$4200`--`$4214` | the RAM vectors: interrupt *n* at `$4200` + 3*n*; the reset code copies an `RTI` and two zeros into each (from `$F7DF`), and BASIC never changes them: it uses no interrupts | reset code at `$F77D` (`LDX #$F7DE`, `LDD #$4200`, the copy loop at `$F7AD`: a count byte, then the bytes) |
| `$FFDC`, `$FFDE` | the ROM's vectors (as Color BASIC's at `$A000`): `POLCAT` `$F883`, `CHROUT` `$F9C6`; then `$FFE0`.. further routines, not used | the table before the vectors |
| `$F883` `POLCAT` | scans the keyboard (columns on port 1 `$02`, rows at `$BFFF`); A = the key or 0 with Z set (`CLRA`/`TSTA`); B and X pushed and pulled | disassembly of both ROMs; under XRoar, keys typed with `-type` reach a program's `GETCH` on both machines |
| `$F9C6` `CHROUT` | `JSR $4288` (a RAM hook, an `RTS`), keeps A, B, X; device `$E8` (0 screen, else the printer, bit-banged on port 2); on the screen: cursor at `$4280`, BS (8) and CR (13) acted on, other codes below `$20` (LF too) ignored, `$20`--`$3F` stored with bit 6 set, `$60`--`$7F` as inverse letters (`AND #$DF`, `EOR #$40`), scrolls at `$4200` | disassembly |
| `$FBD4` | `LDAB #$60` then `$FBD6`: `LDX #$4000`, `STX $4280`, fills `$4000`--`$41FF` with B: BASIC's `CLS` (the command table at `$E148` gives `CLS` = `$FBBF`, which comes here) | disassembly; `$FBD3` hides it in a `CPX #$C660` |
| `$FC04` `EXEC` | `STX $421F` if an argument, then `LDX $421F`, `JMP 0,X`: the program returns to the interpreter with `RTS`; `CLOADM` (`$FE06`) stores the file's entry point (+ offset) in `$421F` | the command table (`EXEC` is the 32nd command) and disassembly |
| `$F72E` reset | finds the top of RAM by writing from `$4200` up (`$4250` = the last RAM address − 1: `$8FFE` with 20K), puts the string space (100 bytes) at the top and S below it (`$9B`), the program text from `$4346` (`$93`), clears `$0080`--`$00FF` and runs with interrupts masked (the 6801's reset sets I, and the disassembly has no `CLI`) | disassembly; under XRoar, a program's `TPA` gave CC = `$D4` (I set) on both machines |
| `$E5B8` `CLEAR n,m` | top of BASIC (`$A1`) = m − 1, string space n bytes below, S under it: `CLEAR 100,20480` leaves `$5000` up free | disassembly; under XRoar `$A1` = `$4FFF`, `$9B` = `$4F9B`, `EXEC` enters with S = `$4F98` (without `CLEAR`: S = `$8F97`) |

**Memory map (16K pack: 20K of RAM).** `$0000`--`$001F` the 6803's
registers, `$0080`--`$00FF` its RAM (all BASIC's), `$4000`--`$41FF` the
screen, `$4200`--`$4345` BASIC's vectors and variables, `$4346`.. the
BASIC program, its variables after it; strings and stack at the top of
RAM, `$8FFF` (with `CLEAR 100,20480`, under `$5000`); `$BFFF` the
keyboard rows and VDG latch; ROM `$E000`--`$FFFF`. **Load address `$5000`**,
the start of the RAM pack: the program, its variables and `MEMORY`
(`__end` up) get `$5000`--`$8FFF` after `CLEAR 100,20480`, which is what
the manual tells users to type; `-run` in XRoar types no `CLEAR`, and
BASIC's stack at `$8F97` and strings at `$8F9B`--`$8FFE` then sit above
any test program. (The internal 4K alone would leave too little room
beside BASIC: the maintainer's decision was to assume the pack.)

**The hooks.** `PUTCH` sends LF as CR (the ROM ignores LF) and jumps
through `$FFDE`; `GETCH` loops on `JSR` through `$FFDC` until a key;
`PUTDEC` is the example hooks' (digits through `RT_DIV16` on the stack
above a 0 byte), ending with CR; `CLS` is `LDAB #$60` / `JMP $FBD4`.
`PLM_SETINT` (B = 0–4 or 6) saves the RAM vector's 3 bytes once (a
4-byte slot per vector in `.DATA`: the old bytes and a flag), with `SEI`
around the change and the caller's I restored, and writes `JMP handler`
(`$7E`) at `$4200` + 3B; `PLM_EXIT` (`SEI`; B kept for the fake ROM's
check) copies back every saved vector, then `LDS RT_ENTRYS` / `RTS` to
`EXEC`'s caller, leaving interrupts masked as BASIC runs (a program that
ended with them enabled, and a timer interrupt still enabled in TCSR,
would otherwise keep taking it in BASIC, through the `RTI` without
clearing the flag). `MOVE3` (3 bytes from X to the address in a
`.DATA` word) does both copies, since the 6801 has one index register.
`RT_CYCLES100` 89: E = 3.579545 MHz / 4 = 0.894886 MHz (the MC-10's
NTSC colour-burst crystal divided by 4), so `RT_TIMEK` 15, units of 90 cycles (100.6
µs); the Alice is taken to run at the same clock (XRoar models it as an
MC-10 with a PAL display; neither clock was checked against hardware or
documents here: the emulator gives no wall-clock reference to a program). The `time` test
measured `TIME(100)` with the free-running counter under XRoar: 9027
cycles between readings (8827 with M5's loop of 6 × `RT_TIMEK` + 10), exactly the MC6801 data sheet's counts (`JSR`
extended is 6 on the 6801, 9 on the 6800).

**INTERRUPT on these machines.** The numbers keep the 6801's meaning
(vector `$FFF0` + 2*n*, through `$4200` + 3*n*): the timer's overflow (1),
output compare (2) and input capture (3) are the machine's own (timer
overflow tested under XRoar: `tof`); BASIC leaves TCSR's enables off
(TCSR read `$60` at start: the TOF and OCF flags set, no enables). IRQ (4)
and NMI (6) depend on the expansion port. SWI (5) is refused by plmc01.

**Cassette files.** `objcopy01 -O c10` (mc6801-tools 2.3.0; `cas` is the
same bytes, `wav` the audio) writes the name block (`-n`, 8 characters)
and the data blocks with load address `__btext` and the entry point from
the a.out header (`RT_START`); ld01's `.BSS` (`RT_ENTRYS`, `RT_COPY`'s
words) is NOLOAD after the data and isn't in the file. **Loading under
XRoar:** the MC-10 and Alice have no cassette motor control, so XRoar's
tape stays paused unless started from its tape dialog: a typed `CLOADM`
with `-load-tape` (a `.c10` or a `.wav`) never finds the file (it waits in
`$FE37`'s header search). `-run X.c10` starts the tape and types
`CLOADM:EXEC` (the crunched line, `$97` `M` `:` `$9F`, is in BASIC's
buffer), so the suites use it; `-type` text comes after that line, and
reaches the program's `GETCH` through the ROM's keyboard routine.

**Stand-in ROM** (`tests/mc10/fakerom.s`, placed by `fakerom.ld` and
written as S-records by ld01; `-A PROG=0x5000` or `0x6000`): `POLCAT`
reads the I/O block's input (0 at its end, so a `GETCH` waits: programs
with `.in` files must end before the input does), `CHROUT` writes A
unchanged (CR stays CR, and a stray LF would show), `$FBD4` prints `[C]`
(`[?]` if B isn't `$60`), the vectors at `$FFF0` point at `$4200` + 3*n*,
and the reset entry is a fake `EXEC`: `RTI`s in the RAM vectors, `SEI`,
`LDS #$4F9A`, `JSR PROG` (so the program is entered with S = `$4F98`, as
after `CLEAR 100,20480`), then exit status 99 if S didn't come back, 97
if interrupts aren't masked, 98 if a RAM vector isn't BASIC's `RTI`
again, or else the hooks' B. Loaded after the program, so its S9 entry
wins; sim6801 runs with `--rom 0xE000` (the I/O block at `$FF00` still
works there).

### The Psion Organiser II XP target (M7)

`runtime/psion/hooks.s`, `runtime/psion/psion.ld` and `tools/plmob3.c`
run programs on the **Psion Organiser II XP** (the maintainer's choice:
the XP only), delivered as **OB3 files that the Comms Link loads**. The
compiler's output stays target-independent: the target is the hooks, a
link script and a post-processing tool.

**Sources** (Jaap Scherphuis's copies of Psion's documentation, at
https://www.jaapsch.net/psion/; no copy is in the repository):

| Document | What it gave |
|---|---|
| Technical Reference Manual (`tech.htm`), ch. 2.3.2, 2.4.4 | the memory map: RAM `$2000`--`$5FFF` on the XP, ROM `$8000`--`$FFFF`, I/O `$0100`--`$03FF`; the HD6303X at 3.6864 MHz / 4 = 0.9216 MHz (ch. 2.2; 5.5.2 confirms 921600 Hz) |
| ch. 5.1 | services: `SWI` and the service's number in the next byte; A, B, X trashed unless stated; errors as carry and B; the scratch words UTW_S0--S5 (`$41`--`$4C`) trashed by any service |
| ch. 5.1.8 | the services' numbers: DP$EMIT 16, KB$GETK 72 (and the rest) |
| ch. 5.2.2 | the XP's model byte (`$FFE8` = 1) |
| ch. 5.5, 5.6.1 | the interrupts: NMI (the clock, once a second), OCI (the keyboard, every 50 ms) used by the system, SWI's dispatcher, TRAP; all go through RAM vectors (BTA_2IQ .. BTA_NMI, `$2042`--`$2055`) |
| ch. 6.2--6.5 | the memory map in detail: page zero `$40`--`$DF` the system's, `$E0`--`$FF` transient; the processor stack is the top `$100` of RAM (`$5F00`--`$5FFF`), the language stack below it from BTA_SBAS; RTA_SP, RTA_PC (`$A5`, `$A9`); the system's variables (BTA_VECT, the vectors, DPT_TLIN/BLIN, KBT_BUFF ...); 256 bytes kept free |
| ch. 7.3.4, 7.6.3 | the keyboard buffer (KBT_BUFF, KBB_BACK, KBB_NKYS) and KB$GETK (keeps A and X) |
| ch. 8.3.4 | DP$EMIT and its control characters |
| ch. 17.2, 17.7.32, 17.21 | procedures on the language stack: the header, the variables, the Q code; QCO_RUN_ASSEM (`$89`) "runs the code immediately after the operator", returning B and carry; QCO_RETURN, QI_INT_CON, QCO_INT_TO_NUM, RTF_GET, QCO_DROP_WORD |
| ch. 11.1.2, and `fileform.htm` 1.7 | the system's own relocatable object format (code linked at 0 and a fix-up list, for device code loaded by DV$LOAD) |
| `qcodes.htm` | the procedure file's object code: VVVV (variable space, including the 2-byte global name table length), QQQQ, the tables, the Q code; a procedure is copied onto the language stack each time it runs, even from A:; the variable space is right after the Q code; the LZ's "stop sign" (`59 B2`), not used on the XP; an OB3 file next to an LNO file |
| `fileform.htm` | OB3 (`ORG`, the data block's length, type `$83`, the data block: the object code and the source, each after its length), OPK (`OPK`, a 3-byte length, the pack image), the pack header (flags, size, checksum), short and long records, block files |
| `mcstore.htm` | where machine code can live: in a variable, inside a procedure's object code (relocatable), above the language stack, ... |
| `mancomms.htm` (the Comms Link manual), ch. 7.5 | `XTRECV:(remote$,local$,type%)`: type 3 copies a procedure file (`.OB3`) as it is; the menu's RECEIVE takes only source |
| `manxp.htm` (the XP's manual) | running procedures (PROG, RUN), USR |

**Delivery and running: QCO_RUN_ASSEM.** The program becomes an OPL
procedure whose Q code is QCO_RUN_ASSEM followed by machine code. The
manual's alternatives were worse here: machine code poked into a
variable (slow, size-limited), or kept above the language stack (a
permanent reservation, set up by a separate procedure). The machine code
travels inside the procedure, in its Q code: a stub, then the Q code
that returns, then the relocation table and the program. OPL copies a
procedure onto its language stack each time it runs, so the program is
relocated afresh at each run, wherever the stack is. Under MAME, the XP's
ROM calls the code after the operator with `JSR` after loading X from
RTA_PC (which points at the operator), and then adds **1** to RTA_PC
whatever B is (the manual says B is the distance; ROMs 2.4, 2.6 and 3.1
behave the same), and ignores carry. So the stub sets RTA_PC itself, to
the byte before the next Q code, and returns with B = 1 and carry clear,
which is right under either reading.

**Relocation.** plmc01's code is absolute (extended addresses, `LDX #`,
`JSR`, DO CASE tables, data pointers). ld01 writes no relocations, so
plmob3 takes the program linked twice, at 0 and at `$0101`, both as
S-records: the bytes that differ are the 16-bit addresses (both bytes of
a relocated word differ by `$0101`'s parts, with any carry, so pairing
the differing bytes is unambiguous); anything else that differs is
refused (as01 never makes an 8-bit relocation: an 8-bit operand must be
absolute). The table is a byte per address, its distance from the
previous one (the first from the byte before the image), 0 meaning 255
further on with nothing there: about one byte per address, where the
system's own fix-up list takes two. `psion.ld` is ld01's default script
with `.bss` loaded (written as zeros), so that the S-records hold the
whole program, `.BSS` included (`RT_ENTRYS`, `RT_COPY`'s words, the
hooks' data), and plmob3 needs nothing but the two files.

**The stub** (120 bytes, 109 with `-s 0`; HD6303, using `XGDX`) finds its
address with `BSR`/`PULX`, saves S inside itself, keeps its variables
(the table pointer, the address, DELTA, the count) on the stack, adds
DELTA = load address − link address to each listed word, sets S to its
own stack (unless `-s 0`), calls the entry point (`crtplm.o`'s `RT_START`),
then finds itself again, restores S, writes the exit status (B from
`PLM_EXIT`) into the QI_INT_CON after it, sets RTA_PC, and returns. A
first version kept its variables in UTW_S0--S2: the keyboard interrupt
changed them during the relocation and the program crashed (the
`psion` suite's stand-in operating system now changes `$41`--`$4C` on
every NMI and service, so this can't come back unnoticed). The
relocation takes about 75 cycles an address.

**The procedure.** Header: VVVV = `-m` + `-s` + 2 (the global name
table's length word, 0, at the top of the variable space), QQQQ, no
parameters, empty tables. Q code: `89`, the stub, (`91 83`: GET and
DROP_WORD, with `-w`), `22 hh ll` (QI_INT_CON, the exit status), `86`
(QCO_INT_TO_NUM), `79` (QCO_RETURN), the table, the image. The procedure
is a floating-point one (its name has no `%`, which the Comms Link's PC
program would turn into `_` in a file name), so it returns the exit
status converted (`HELLO:` in the calculator shows `=42` for `EXIT(42)`).
OPL zeroes the variable space, which is right after the Q code, so
**MEMORY** (`__end`, the image's end) is the start of the variable space:
`-m` reserves its bytes, and `-s` a stack after them. The OB3 file is
`ORG`, the data block's length, `$83`, and the data block: the object
code's length, the object code, a source length of 0. The OPK image (for
MAME) is an 8K (or larger) datapak: the pack header (`$7A`, or `$7E`
when paged above 16K; the size in 8K blocks; the checksum of its first
four words), the MAIN file's header (`09 81 "MAIN    " 90`, as sizing a
pack writes it), the procedure's name record (`09 83` and the name),
a long record (`02 80`, the length, the data block), then `$FFFF`.
plmob3 is C (built and installed with plmc01, so the RPM stays
arch-specific with no new run-time dependency), like the rest of what
users run.

**The stack.** `RT_STACKTOP` is 0 (as the maintainer asked): the hooks
keep whatever stack the stub runs the program on. plmob3 gives the
program a stack of its own in the procedure's variable space, 256 bytes
by default (the maintainer's choice, after M7's first version: 256 bytes
of RAM for safety against a TRAP), or `-s BYTES` (the stub switches to
it and back; interrupts and services then run on it too). With `-s 0`
the program runs on the processor stack, `$5F00`--`$5FFF`: run from the
PROG menu, STACKPTR reads `$5FE1`, and the system's interrupts and
services need some of the rest (the OS's `SWI` dispatcher alone pushes
7 bytes and a return address), so about 200 bytes are free. Below
`$5F00` is the language stack: overflowing into it crashes the machine
(TRAP; under MAME the `deep` test, 100 REENTRANT calls, does exactly
that with `-s 0`). A program that overflows its own stack overwrites
MEMORY's bytes and then its own code instead.

**The hooks.** `PUTCH` sends LF as CR LF through DP$EMIT, so that the
simulator's line structure carries over (DP$EMIT's LF alone moves down a
line; on the bottom line it scrolls the display up); `PUTDEC` ends with
the same; `CLS` is DP$EMIT 12; `GETCH` is KB$GETK. `PLM_EXIT` puts back
the RAM vectors `PLM_SETINT` changed and returns with `LDS RT_ENTRYS` /
`RTS` (to the stub) and interrupts enabled: OPL runs with them enabled,
and a program may have disabled them or end in an interrupt procedure.
`RT_CYCLES100` 92 (0.9216 MHz), `RT_TIMEK` 15: a unit of 90 cycles,
97.7 µs. The hooks keep to the MC6801 instructions, as all of plm01's
runtime does.

**INTERRUPT on the XP.** The HD6303X's vectors at `$FFEA`--`$FFFF` are
in ROM and jump through the RAM vectors, so `PLM_SETINT` writes the
entry into BTA_SIO (0), BTA_TOI (1), BTA_ICI (3) or BTA_1IQ (4), saving
the old value for `PLM_EXIT`; OCI (2) and NMI (6) are the system's
keyboard and clock interrupts, which a program must leave alone, so
their procedures are never installed (as SWI, 5, and the numbers above
6, which plmc01 refuses anyway). The keyboard interrupt resets the
free-running counter every 50 ms, so TOI never comes; ICI and IRQ1
depend on what is in the top slot. The XP's extra vectors (IRQ2, CMI,
TRAP) have no INTERRUPT number.

**Memory limits.** Measured under MAME on an XP with nothing stored
(ALA_FREE `$2483`, RTA_SP `$5F00` at the menu): a procedure on a datapak
of 12.5K ran, one of 15K gave `OUT OF MEMORY IN B:BIG`; in A: a
procedure takes its size twice (stored, and loaded), so about 7K.

**Stand-in operating system** (`tests/psion/fakeos.s`, placed by
`fakeos.ld` at `$8000` with the vectors at `$FFEA`; `-A PROC=0x...`):
sets S to `$5FE8`, the RAM vectors to `RTI`s (NMI's to a routine that
changes `$41`--`$4C`), sim6801's timer to raise NMI every 741
instructions, RTA_PC to PROC; checks for QCO_RUN_ASSEM, enables
interrupts and calls the stub with `JSR 1,X` as the ROM does; then
checks carry clear and B = 1 (94), S (99), the I mask clear (97) and the
RAM vectors (98), steps RTA_PC by one and interprets GET, DROP_WORD,
INT_TO_NUM, QI_INT_CON and RETURN (92 for anything else), whose integer
is the exit status. `SWI` goes straight to its dispatcher: DP$EMIT
writes A to the I/O block and changes A, B and X; KB$GETK reads B from
it, keeping A and X, and ends the run with 91 at the end of the input
(where a real XP would wait forever); both change `$41`--`$4C`; another
service ends the run with 96. `tests/psion/ob3tool.py srec` loads the
procedure: its Q code at the address, then its variable space as zeros.
`ob3tool.py check` checks plmob3's output independently of plmob3: the
OB3 file's framing and header, the Q code's `$89` start and fixed tail,
the image at its end, the relocation table recomputed from the two
links, and the OPK image's header, checksum, records and terminator.

**Under MAME** (`mame psionxp`, 0.289 here): `-dpak1 X.OPK` puts the
datapak in slot B: (MAME's datapack device reads the OPK format: the
pack's first two bytes give its ID and size). The keys go into the
system's keyboard buffer from the Lua script (KBT_BUFF/KBB_BACK/KBB_NKYS,
as the manual's ch. 7.3.4 shows a program inserting keys), one at a time
when it is empty: MAME's psion2 keyboard has no `PORT_CHAR`s, so
`natkeyboard` can't type. The display is read from DPT_TLIN/DPT_BLIN,
the system's copy of it. The suite runs procedures from the calculator
(`C`, EXE, `X:`, EXE: the calculator finds the procedure on B: and shows
its result), which gives both the program's display (while its `-w` GET
waits) and its exit status. MAME facts relied on: the warning about the
LCD controller's ROM ("NEEDS REDUMP") waits for a key unless the UI
option `skip_warnings` is set (an `ui.ini` in `-inipath`; MAME remembers
a dismissed warning in its cfg, which hid this at first); with
`-nothrottle -video none -sound none` a run of 600 emulated seconds ends
as soon as the script calls `manager.machine:exit()` (each test takes
well under a second); the machine goes from empty NVRAM to the main
menu by a cold start (Psion's copyright first), with no ON key needed,
and keys typed from the 100th frame on reach the menu; the default BIOS is
ROM 3.1 (`31-xp.rom`, in MAME's parent set `psioncm.zip`), and 2.4 and
2.6 (`-bios v24`, `v26`) run the procedures the same.

### The Epson HX-20 target (M8)

`runtime/hx20/hooks.s`, `runtime/hx20/hx20.ld` and `tools/plmhx20.c`
run programs on the **Epson HX-20**, delivered as **recordings for its
external audio cassette interface** (the maintainer's choice), WAV files
that BASIC's `LOADM` (or the monitor's R) loads. As for the other
targets, the compiler's output is unchanged: the target is the hooks, a
link script and a post-processing tool.

**Sources** (none copied into the repository; the ROM facts were read
from MAME's ROM set `ehx20.zip`, versions 1.0 and 1.1, by disassembling
with MAME's debugger, and are only described here):

| Document | What it gave |
|---|---|
| Epson, *HX-20 Technical Manual* (https://www.cryptomuseum.com/pc/epson/hx20/files/HX20_tech.pdf), 3.2.1--3.2.2 (pp. 3-16, 3-17) | two 6301s, the main one running the system from external ROM (its mask ROM unused), the slave one with its 4K mask ROM driving the audio cassette, printer, RS-232, serial and cartridge, linked to the main one at 38400 bps; the clock: an external oscillator divided by 4, a cycle of "approx. 1.63 µs" (the text says 2.4516 MHz; MAME and the slave ROM's timing say 2.4576 MHz, a standard crystal: 614.4 kHz) |
| ditto, 3.2.6 (p. 3-24) | the ROM sockets: `$E000`--`$FFFF` (I/O routines and monitor), `$C000`, `$A000`, `$8000`, `$6000` (option) |
| Epson, *HX-20 Operation Manual* (https://museo.inf.uva.es/img/Computadores/HX-20/Mas/OperationsManual_HX20.pdf), ch. 9 (pp. 9-1--9-13) | the monitor: its commands S, D, G (with a breakpoint), X, R (`Rd,fn.ft[,R]`, d = C for the external cassette; loads within the A command's T--L range and adds O; `,R` runs it), W, V, A (T, L, O, E), K, B (back to the menu or BASIC); the return codes (8C: data outside T--L) |
| ditto, appendix A (pp. A-1, A-2) | the memory map: I/O `$0000`--`$004D`, `$004E`--`$007F` the I/O routines' flags, `$0080`--`$00FF` BASIC's, `$0100`--`$04AF` the I/O routines' work areas and buffer, `$04B0`--`$0A3F` BASIC's work area, `$0A40`--`$3FFF` RAM, `$4000`--`$5FFF` unused; the ROM's pointers at `$FFD0`--`$FFE3` |
| Epson, *HX-20 Software Reference Manual*, the 2021 remaster by José M. Tévar (https://www.electrickery.hosting.philpem.me.uk/comp/hx20/doc/Epson_HX_20_Software_Reference_Manual.pdf), ch. 6 (pp. 147--183) | the cassette format: a bit is a pulse, '0' 250 + 250 µs, '1' 500 + 500 µs, told apart by the interval between rising edges (more than about 750 µs: '1'); a byte is 8 bits, bit 0 first, and a '1' stop bit; synchronization on FF AA after 40 or more '0' bits; a block: 80 '0' bits, FF AA, the 4-byte identification (H/D/E, the block number, the copy number), the data (80 bytes for H and E, the header's block length for D), the BCC (CRC-CCITT, x^16 + x^12 + x^5 + 1, the CRC over the block and the BCC being 0), AA 00; the file: the header, 256-byte data blocks, the EOF block, each written twice; gaps: 5 s of FF at the file's start and end, short (about 10 bytes) or long (about 100) between blocks, chosen in the header; the header's fields (HDR1, name, type, record type 2, the gap, the block length, date, time, "HX-20"); the jump table entries of the cassette routines |
| ditto, ch. 9 (pp. 227--237) | the binary load module (what SAVEM and the monitor's W write): records of a length (0--255), an address (high byte first), the data and a checksum making the sum 0; a last record of length 0 with the entry point |
| ditto, ch. 14 (pp. 361--382) | the memory map; the jump table at `$FED1`--`$FFCF` (`JMP`s: DSPSCR `$FF4F`, `JMP $DFF1`, a character to the virtual screen; KEYIN `$FF9A`, a key; KEYSTS `$FF9D`; the menu `$FF25`, the monitor `$FF10`); the ROM's vectors at `$FFEE` pointing into RAM, a `JMP` each at `$0106` + 3n (trap, SCI, TOF, OCF, ICF, IRQ1, SWI, NMI); the I/O routines' RAM areas (`$0380`--`$047C` the system buffer) |
| ditto, ch. 2.12, 15.4, 16, 17, 18.4 | KEYIN (A = the key, `$FE` and B for 2-byte codes; keeps X; the CPU sleeps while it waits); the virtual screen's control codes (8, 9, 10 LF, 11 home, 12 clear, 13 CR, ...); the menu's RAM application header and link table at `$013C` (not used); the monitor's entries `$DFF7`, `$DFFA`; BASIC's RAM management (application files at the top of RAM; the lowest address BASIC uses is the MEMSET address) |
| Epson, *HX-20 user manual* (https://files.support.epson.com/pdf/hx20__/hx20__u1.pdf), ch. 4, 6 | the menu (1 MONITOR, 2 BASIC), connecting a cassette recorder (the cable's white plug to EAR) |
| Eric Balkan, *Using and Programming the Epson HX-20 Portable Computer* (1985; https://electrickery.hosting.philpem.me.uk/comp/hx20/doc/), ch. 2, 3, 5 | the machine-language area runs from the bottom of user memory to the MEMSET address; `LOADM "dev:NAME.EXT"[,R]`, `EXEC &Haddr`, `MEMSET`, `CAS0:` (microcassette) and `CAS1:` (external cassette); the monitor's registers on entry (S = `$04AF`) |
| MAME's driver `src/mame/epson/hx20.cpp` (0.289 and master) | the main CPU an HD6303R, the slave an HD6301V1, both on a 2.4576 MHz crystal; the memory map; the slave CPU's port 3: bit 2 the cassette's input, bit 3 its output, bit 0 the REM relay |

**What was found in the ROM** (version 1.1, and the same addresses in
1.0), where the documents stop short:

- **The writer** (the slave ROM, `$F637`--`$F765`): each half bit is
  timed with the output compare register, from RAM words the reset code
  copies from ROM: 313 E cycles for a '1' half, 156 for a '0' half
  (509.4 and 253.9 µs at 614.4 kHz); the line goes low after the first
  half and high after the second, so a bit is a rising edge, high, then
  low. A gap is bytes of eight '1' bits with no stop bit: 625 bytes
  (5.09 s, the file's), the long gap from RAM (125 bytes by default,
  slave command 21 changes it) or 15 bytes (short). A block: a gap, 72
  '0' bits, then 00 FF AA with stop bits (so 80 '0' bits, the 00's
  stop bit, FF, AA), the identification and data with stop bits, the
  CRC kept bit by bit from bit 0 of each byte, `$8408` (x^16 + x^12 +
  x^5 + 1 reflected) from 0, written low byte then high byte (writing
  the low byte through the CRC leaves the high byte in it, and the
  CRC over everything 0), then AA 00, a gap, and the line low.
- **The master's side** (`$E6A5` OPNWCS, `$E777` the block write,
  `$E86C` CLSCS, `$ED37` BIDUMP): the header's buffer is 64 spaces,
  "HDR1", the name and type (8 bytes each), record type '2', 'S' in
  column 21 for short gaps (else a space), "  256" in columns 22--26,
  the date and time from the clock as MMDDYYhhmmss in 32--43, "HX-20" in
  52--59; the EOF block is the header's buffer with "EOF " over "HDR1".
  The gaps around the two copies of each block are: the header 5 s before,
  short between the copies, long after; a data block the header's gap
  before and after, short between; the EOF block long before, 5 s after.
  Block numbers: the header 0, the data blocks 1 up, the EOF block the
  next. The monitor's W writes records of up to 64 bytes, short gaps,
  and the type's bytes 3--7 as 02 00 00 2A 20; BASIC's `LOADM` checks
  the type's byte 3 for 02 (a machine-language file), loads only within
  `$0A40` to MEMSET − 1 (its T and L; outside them it stops with `BD
  Error`), and with `,,R` calls the entry point with `JSR`. The syntax
  is `LOADM "file"[,[offset][,R]]` (`$AD01`--`$AD83` in 1.1: after the
  first comma an expression, the offset, unless another comma follows,
  then `$A6F3` takes `,R` and sets the run flag `$0696`), so
  `LOADM "CAS1:NAME.BIN",R` reads `R` as the offset (the variable R,
  0): it loads the program but doesn't run it (M8's documents had that
  form, from Balkan's book; hex20 showed it, the ROM explains it). The
  monitor's R with `,R` jumps to it (`JMP 0,X`,
  no return), and G pushes the address `$D7AF`, which holds `$00`, an
  illegal opcode at the monitor's default breakpoint, so a program
  started by G that returns traps back into the monitor, which shows
  `Break` and the registers.
- An independent recording confirms the format: Kjetil Erga's CHIP-8
  interpreter for the HX-20 (https://kobolt.github.io/article-267.html,
  https://github.com/kobolt/chip8-hx20) is distributed as WAV files
  made by his own converter and loaded on a real HX-20 through the
  monitor; `castool.py`'s decoder reads them, and their header (down to
  the type's 02 00 00 2A and the "  256"), the CRCs, the copies and the
  gaps (5000, 240 and 1120 bits) are exactly plmhx20's.

**Delivery and loading.** The program is a file in the cassette format
the monitor's W command writes, so that the ROM's own loaders read it:
BASIC's `LOADM "CAS1:NAME.BIN",,R` after `MEMSET` (the documented way to
run machine code from BASIC, and the one that keeps BASIC away from the
program), or the monitor's A, R and G. The menu could list a program in
RAM (a header and the link table at `$013C`), but that needs the link
table written, which a load module record could do only by overwriting
another program's link: not used. plmhx20 replays what the ROM records,
bit for bit in timing (in E cycles, converted to 44100 Hz samples):
the gaps, the double copies and the header as the monitor writes them,
`-l` the long gaps a recorder under remote control may need. The WAV
file is 8-bit mono PCM at 44100 Hz, the only form the hex20 emulator
reads, with the levels `$E0`/`$20`; half a second of low level before
and after.

**Memory and the stack.** The operating system's stack is `$04AF` down
(the menu and the reset code load S with `$04AF`), with its 260-byte
system buffer ending at `$047C`: 51 bytes, of which its routines and
interrupts need some. So the hooks give the program a stack of its own,
the bottom 512 bytes of the machine-language area, `$0A40`--`$0C3F`
(`RT_STACKTOP` = `$0C40`, an absolute address, so that crt0 still
switches to it with `LDX #`/`TXS` and `PLM_EXIT` returns with `LDS
RT_ENTRYS`), and the program is linked at `$0C40`. `hx20.ld` (ld01's
default script with `.bss` loaded) makes the S-records cover the
program up to MEMORY, so plmhx20 can print the MEMSET address and
`LOADM` refuses a program that doesn't fit below it.

**The hooks.** On the documented jump table only: DSPSCR (`$FF4F`) for
output (the virtual screen, BASIC's screen, which the monitor also puts
back before G), KEYIN (`$FF9A`) for input; `PLM_SETINT` writes `JMP`s
into the RAM vectors of SCI, TOF, ICF and NMI (0, 1, 3, 6), saving the
old ones for `PLM_EXIT`; OCF (the keyboard scan, `OCFINT`) and IRQ1 (the
clock, the keyboard and the power switch, `IRQINT`) are the system's.
`PLM_EXIT` puts the vectors back, restores S and returns with
interrupts enabled. `RT_CYCLES100` 61 and `RT_TIMEK` 9: `TIME`'s unit is
60 cycles, 97.7 µs.

**The stand-in ROM** (`tests/hx20/fakerom.s`, `fakerom.ld`): the code at
`$E000`, `JMP`s at `$FF4F` (DSPSCR: A to the output) and `$FF9A` (KEYIN:
a key from the input, 1 standing for PF1's `$FE $31`, exit status 91
at the end), the vectors at `$FFEE` into RAM, and a fake BASIC (the reset
entry): RAM vectors with `JMP`s to an `RTI` (IRQ1's to a handler that
releases sim6801's IRQ and trashes `$50`--`$5F`), patterns over the
system buffer (`$0380`--`$0477`, 40 bytes kept for interrupts below S)
and BASIC's work area, S = `$04A0`, interrupts enabled, the timer
raising IRQ1 every 541 instructions, `JSR PROG` (`ld01 -A`), then the
checks (99 S, 97 I, 98 the vectors, 96 the patterns). With
`RT_STACKTOP` 0 (the system's stack), `deep` fails its STACKPTR check,
and `run/reentrant` and `obj/calls` fail with 96.

**The decoder** (`tests/hx20/castool.py`), written from the documents
and the ROM's timing, shares no code with plmhx20: it finds rising
edges, takes bits by the interval (750 µs), and checks every bit's
period and high half against the ROM's to 1.5 samples, then parses as
the ROM's reader does (the '1' after 80 '0' bits, then framed bytes).

**Emulators.** MAME's `ehx20` (0.289, the packaged version; driver
status "not working") doesn't reach the menu: the main CPU's IRQ1
(from the keyboard request) is taken again as soon as the handler
enables interrupts, the stack runs down over the RAM vectors at `$0115`
and the CPU runs wild in RAM. MAME's master has since changed the
keyboard interrupt ("epson/hx20: Fix keyboard", September 2026), but in
0.289 and master alike the slave CPU's port 3 reads 0 and nothing writes
the cassette device: the driver can't load a cassette at all. So there
is no mame-ehx20 suite.

**hex20** (https://github.com/kobolt/hex20, MIT; built here from commit
`a9520363fb7a`, not packaged), a terminal emulator of the whole HX-20,
both CPUs and the external cassette, runs the recordings: the `hex20`
suite (after M8, with plm01 0.8.0) loads them with BASIC's `LOADM` from
the real ROMs, versions 1.0 and 1.1, and reads the screen.
`tests/hx20/hex20.py` drives it on a pseudo terminal, with python3's
standard library only:

- `hex20 -m 2 -w -a -r DIR FILE`: the 20 × 4 ASCII console (on the
  pseudo terminal; mode 1, no console, has no keyboard at all), warp
  (full speed), no audio, the ROM files from DIR (`basic1.rom`,
  `basic2.rom`, `utility.rom`, `monitor.rom`, `slave.rom`, checked by
  CRC-32: MAME's `ehx20.zip` has them under other names, picked by
  `tests/hx20/hx20roms.py`), and FILE typed by its automatic key input
  (through the ROM's key input stack `$016F`, after a 2 that selects
  BASIC on the menu), then `RUN` and RETURN, which can't be turned off:
  so FILE ends with `LOADM"CAS1:T.BIN",,R:REM ` and they end up in the
  REM. BASIC prints no prompt while the key input types, and hex20 turns
  warp mode off when it ends.
- Ctrl+C (SIGINT) enters its debugger, which reads lines from stdin
  (its prompt `cccc:pppp> `, the cycle counter and PC; stdio only
  flushes it with stdin a terminal, so stdin and stdout are both the
  pseudo terminal, and a key sent with a debugger line is lost in
  stdio's buffer); `w` toggles warp, `g FILE` plays a WAV file (8-bit
  mono 44100 Hz) into the external cassette input, `m` dumps the main
  CPU's RAM `$0000`--`$7FFF`, `c` continues. An unimplemented
  instruction (DAA, SWI, WAI) or opcode stops it with a message and the
  debugger's prompt.
- The screen in RAM (1.0 and 1.1 alike): the LCD's 4 × 20 characters at
  `$0220`; the virtual screen at the address in `$0270` (to `$0272`),
  the window's top line at `$0274`, its columns and lines less 1 at
  `$0276`, `$0277` (BASIC's default: 40 × 8 at `$3DB7`), the cursor's
  line in the window at `$0279` (`$0278` isn't the cursor's column:
  it is 3 after `az!>` in 1.1, 0 in 1.0). BASIC's prompt is `>`, on the
  cursor's line.
- Keys are typed on the console, where curses reads one per 10000 of
  the emulator's steps (`{F1}` as `ESC O P`, PF1); a key right after a
  PF key is lost, so the script types them a tenth of a second apart.

hex20.py waits for `Searching` on the virtual screen, plays the
recording and puts warp back on, then reads the RAM every half second:
the program has started when `RT_ENTRYS` (the word crt0's first
instruction, `STS`, names) isn't 0, and has ended when the cursor's
line ends with `>`; keys (`X.keys`) are typed once it has started. The
recordings play at 612900 / 13 = 47146 samples a second instead of 44100
(hex20 takes a sample every 13 of its cycles), which the ROM's 750 µs
threshold tolerates. A test takes 5 to 15 seconds (most of it the tape:
the emulator runs some 3.5 times faster than the machine), four at a
time; about two minutes for the suite.

What it showed: the recordings load (header, data blocks, CRCs, the EOF
block, short and long gaps, programs at `$0C40` and `$2000`), `LOADM`
runs the program with `,,R` (not `,R`: above) and refuses a `MEMSET`
too low (`BD Error`); the hooks' DSPSCR output (CR LF, lower case, CLS),
KEYIN input (RETURN as 13, PF1 as `$FE $F1`, skipped), the program's
own stack (STACKPTR within `$0A40`--`$0C3F`, `SP` there in the
debugger's trace), MEMORY after the program, the return to BASIC (its
prompt; `EXEC &H0C40` runs a loaded program), and an INTERRUPT 1 procedure (TOF,
the timer's overflow, through the RAM vector `$010C`) with the
operating system's interrupts running; the 30 run programs it runs
and the two obj programs print what sim6801 prints. Not shown: the
monitor's A, R and G (`Break` and B after G), NMI, SCI and ICF
interrupts, BREAK, a real cassette player's levels and speed.

**hex20's limits** that matter here: DAA, SWI and WAI aren't
implemented (DEC compiles to DAA, so `run/flags` is left out; the hooks
and the runtime use none of them), and BRN doesn't skip its offset: the
offset byte runs as the next opcode, so `RT_TIME`'s `BRN RT_TIME2`
(`21 FA`) is followed by `ORAB $21F8` (`FA 21 F8`), 4 more cycles, B
ORed with the byte at `$21F8`: under hex20 a `TIME` unit is 61 cycles
instead of 60, and longer if that byte isn't 0. (With `cpu->pc++` added
to `op_brn` in `hd6301.c`, `TIME(10)`, `(100)` and `(250)` measured with
the free-running counter take 600, 6000 and 15000 cycles, as in
sim6801.) No trap interrupt on illegal opcodes; the FRC can't be reset;
no microcassette.

## Simulator
The tests run programs in sim6801, a headless MC6801/6803 simulator (`-c 6301` for the HD6301/6303, `-c 6800` for the MC6800) split out of mc6801-tools at 2.3.0 and extended for plm01 (retrotinker/sim6801, 1.0.0 and 1.1.0), then absorbed back into mc6801-tools at its 2.5.0, with its history (https://github.com/retrotinker/mc6801-tools/tree/master/sim6801, local clone `~/claude/mc6801-tools/sim6801`; mc6801-tools' CLAUDE.md has a sim6801 section; its package is still `sim6801`): with `--io BASE` it has sim6809's I/O block and exit statuses (the port's byte, 124 at the instruction limit, 125 for an illegal opcode, 2 for a usage error), interrupts and the cycle counter. A change there that plm01 needs is made, released and packaged in mc6801-tools first. The rt (M2), run and fuzz (M3) suites run their programs with `--io 0xFF00`, run6303, obj6303 and fuzz6303 (M6) with `-c 6303` too (sim6801's HD6303 counts, from the HD6301V1 data sheet), the mc10 suite (M5) with `--io 0xFF00 --rom 0xE000` and a stand-in ROM loaded after the program, and the psion suite (M7) with `-c 6303 --io 0xFF00 --rom 0x8000` and a stand-in operating system loaded after the procedure (with the timer raising NMI), and the hx20 suite (M8) likewise, with a stand-in ROM loaded after the program decoded from its recording (with the timer raising IRQ); the cycle counter (+12..+15, latched by reading +12) times `RT_TIME`, and the interrupt lines (+6, +7) test `PLM_SETINT`.

## Test suites
| Suite | Milestone | Contents |
|---|---|---|
| man | M1, M7, M8 | `docs/man/plmc01.1` (and, since M7, `plmob3.1`, since M8 `plmhx20.1`) formats without warnings (`groff -man -ww -z`) and names every option `plmc01 --help` (`plmob3 --help`, `plmhx20 --help`) lists |
| lex, parse | M1 | `--tokens` / `--ast` golden files (4 and 16 programs) |
| err | M1 | 207 programs that must fail (M6 added `opt_cpu_bad`: `--cpu 6809`, a usage error); the `.err` file's first line is the expected message, with position; an optional first line `/* PLMCARGS: ... */` passes options (relative to the repository root, as in `include_dir`). M4 removed M3's `m4_*` tests, made `int_number` INTERRUPT 5 (SWI) and added `int_reset` (7) for the 6801's numbers, and un-skipped `opt_vectors_nonmain` |
| rt | M2 | `tests/rt/X.s` + `X.out`: the runtime libraries called from 6801 assembly, assembled by as01 and linked by ld01 at `$0100` (any as01 or ld01 message fails), with `-Cplm ... -lhooks -lplm` if X exports `PLM_MAIN`, otherwise with `tests/rt/harness.s` (sim6801's `harness.inc` as an ld01 module: `TBEGIN`/`TEND`, `JSR CHKA` + `FCB`, `JSR CHKD` + `FDB`, `JMP DONE` exits with the number of failures) and `-lplm -lhooks`; run in `sim6801 --io 0xFF00` and again with `-c 6303` (the same expected output: `RT_TIME`'s cycles are the same on both); stdout then `rc=N`. `muldiv` (22 edge cases, X kept by `RT_MUL16`), `misc` (`RT_COPY` with 0 and wrapping, `RT_PARITY`, `RT_TIME` to the cycle), `hooks` (crtplm + sim hooks through the ABI, the stack balanced at `$FEFE`), `setint` (`PLM_SETINT` for B = 0–7: the vectors `$FFF0`–`$FFFE` read back, SWI's and reset's untouched; then the I/O block's IRQ and NMI); then `runtime/example/hooks.s` must assemble and link in place of `-lhooks`. 9 tests (4 programs on two CPUs, and the template) |
| run | M3, M4, M6 | 42 complete programs (`tests/run/`), compiled by plmc01, assembled by as01, linked by ld01 at `$0100` with `-Lruntime -Lruntime/sim -Cplm ... -lhooks -lplm`, made S-records by objcopy01 (with `--vectors`: linked with `-Sruntime/vectors.ld` straight to S-records), run in `sim6801 --io 0xFF00` (`X.in` on stdin), stdout plus `rc=N` compared with `X.out` and `X.rc` (default 0); `/* PLMCARGS: ... */` (first line), `/* LDARGS: ... */` (first two) and `/* SIMARGS: ... */` (first three, M4) give compiler, ld01 and sim6801 options (`-T0x0100`: ld01 reads `-T0100` as octal). M3 added `offsets` (indexed offsets past 255, `ABX`/`MUL` subscripts, DO CASE tables) and `move`; `atabs`, `atio` and `time` got `-T0x0100`, `org` `-T0x2000`, and `time`'s comment the 6801's cycle counts. M4 un-skipped `reentrant`, `public`, `memory`, `interrupt` and `org`, and added `bigframe` (frames past 255 bytes: scalars, loop variables, elements, BASED views, structures, `.X`, operators, arguments; frames and argument lists over 16 bytes), `intvec` and `vectors`. M6 added `bitops` (the HD6301 forms; a `NOT-MC10:` line, since its page-zero variables at `$40`–`$43` are BASIC's on the MC-10) and gave `time` a `NOT-6303:` line, which went again with the CPU-neutral `RT_TIME`. **`interrupt`, adapted from plm09:** INTERRUPT 0 (IRQ) became 4 and 2 (NMI) 6; plm09's FIRQ procedure QUICK is gone (no FIRQ), and the NMI procedure does its work instead, counting unless a flag (LEAVE) makes it `GOTO RECOVER` as before. So "DISABLE masks IRQ and FIRQ" became IRQ only; "FIRQ, and both lines at once (FIRQ first)" became NMI (taken while disabled too) and both lines at once with NMI first (an ORDER variable, printed); "FIRQ from the timer during arithmetic (the FIRQ entry must save registers)" became NMI from the timer (period 500 instructions, since NMI can interrupt its own procedure, which takes some 300) during arithmetic, `SUM$TO` and a 40-byte MOVE, with IRQ disabled, the NMI procedure calling `SUM$TO` and doing a MOVE of its own (which fails without the entry's saving of RT_COPY's words: checked by disabling it); the IRQ parts (a CALLed interrupt procedure enabling interrupts, the timer IRQ sharing the REENTRANT `SUM$TO`, PLUS keeping the carry under interrupts) and NMI with GOTO out are unchanged. 22 values printed (plm09's 20, plus a third count of NMIs and ORDER) |
| fuzz | M3, M4 | `tests/gen/exprgen.c` random expression programs, checked against its independent C model of PL/M-80's typing rules; 200 seeds by default (`N=`). Half of its programs run inside a REENTRANT procedure (M4; M3 ran it with `-n`, which makes the same random draws but keeps everything at the outer level), and in two seeds out of three (by `seed % 3`, outside the random draws) those start with an unused `PAD` array of 236 bytes (the scalars straddle the 255-byte reach of an indexed offset) or 300 (all past it). 10000 seeds passed without the padding and 6000 with it |
| mc10 | M5 | the MC-10 hooks in `sim6801 --io 0xFF00 --rom 0xE000` against the stand-in ROM (`tests/mc10/fakerom.s`, above), which checks the stack, the RAM vectors and the interrupt mask when the program returns: `tests/mc10/X.plm` with `X.out` (CR newlines, written with `printf '...\r'`; `X.in`, `X.rc`) linked at `$5000` (`hello`: `CLS`, `PUTCH`, LF as CR, `PUTDEC`, lower case; `builtins`; `halt` deep in calls; `input`: `GETCH`, `EXIT(7)`; `interrupt`: IRQ and NMI procedures through `$420C`/`$4212`, the `JMP`s read back, a program ending with interrupts enabled); then every run program with no `PLMCARGS`/`LDARGS`/`SIMARGS` line, no `.in` (GETCH would wait) and no `NOT-MC10:` line (only `intvec`, which writes the vectors at `$FFF0`), its `.out` with LF made CR (33); then `tests/mc10/obj` (two modules at `$6000`, `-A PROG=0x6000`, S9 entry checked). 39 tests |
| xroar-mc10, xroar-alice | M5 | the tests/mc10 programs with an `X.screen` file (`hello`, `builtins`, `halt`, `input` with `X.keys`, and, only here, `tof`: 20 timer overflows counted by an INTERRUPT 1 procedure, and `time`: `TIME(100)` measured with the free-running counter, 9027 cycles) and tests/mc10/obj (`$6000`), as `.c10` files under XRoar 1.13 (`-machine mc10` / `alice`, `-bas` the ROM from `$MC10_ROM`/`$ALICE_ROM`, by default extracted from MAME's `/usr/share/mame/roms/mc10.zip`/`alice.zip` into `build/tests/roms`; skipped without XRoar or the ROM): `-run X.c10 [-type keys] -trap pc=0xE271 -trap-range 2 -trap-snap X.sna -trap-timeout 0 -timeout 60`. `$E271` is BASIC's command loop (after the reset code; it prints OK): its first trigger is the start-up, the second only when the program has returned to BASIC. `tools/mc10_screen.py` finds the screen in the snapshot 512 bytes before BASIC's RAM vectors (seven `RTI 0 0` and `JMP $EC2E`), which are only there if the hooks put them back; XRoar's snapshot keeps the internal 4K (chunk `RAM0`) and the pack (`RAM1`) apart. 7 tests each, the same `.screen` files for both machines |
| psion | M7 | the Psion hooks and plmob3 in `sim6801 -c 6303 --io 0xFF00 --rom 0x8000` against the stand-in operating system (`tests/psion/fakeos.s`, above): every program compiled with `--cpu 6303`, linked at 0 and `$0101` with `psion.ld`, made an OB3 file and an OPK image by `plmob3 -m 256` and checked by `ob3tool.py check` (1 test), then run at `$2F01` (1; plmob3's default stack of 256 bytes) and, made with `-s 0` (the system's stack) unless the program's `PLMOB3ARGS:` say otherwise, at `$4A6E` (1): `tests/psion/X.plm` with `X.out` (CR LF newlines, FF for `CLS`; `X.in`, `X.rc`, `PLMOB3ARGS:`): `hello` (`CLS`, `PUTCH`, `PUTDEC`, lower case, `EXIT(42)`), `input` (`GETCH`, CR, `EXIT(7)`), `interrupt` (IRQ1 through BTA_1IQ, the vector read back, DISABLE masking it, OCI's procedure never installed, the end with interrupts disabled), `wait` (`-w`: GET reads a key after the program's), `deep` (`-s 1024 -m 64`: 100 REENTRANT calls, MEMORY filled and checked, STACKPTR in the program's own stack); then every run program with no `PLMCARGS`/`LDARGS`/`SIMARGS` line, no `.in` and no `NOT-PSION:` line (`bitops` and `structs` use page zero at `$40`--`$43`, the system's; `intvec` writes the ROM's vectors), its `.out` with LF made CR LF; then the obj programs (two modules and three). `bigframe`'s frames need more than 1024 bytes of stack (hence `-s 2048`). 117 tests |
| mame-psionxp | M7 | the tests/psion programs with an `X.screen` file (`hello`, `input` with `X.keys`, `deep`, and, only here, `time`: `TIME(100)` measured with the free-running counter, interrupts disabled, 9027 cycles, as sim6801 counts it for the HD6303), made by `plmob3 -w` (and `PLMOB3ARGS:`) into OPK images, under MAME 0.289 (`mame psionxp -dpak1 X.OPK -autoboot_script tests/psion/psionxp.lua`, ROMs from `$PSION_ROMS`, default `/usr/share/mame/roms`; skipped without MAME or the ROMs): the procedure run from the calculator, the display printed when the program has ended (its GET waiting) and after a key (the calculator showing the exit status). 4 tests |
| hx20 | M8 | the HX-20 hooks and plmhx20 in `sim6801 -c 6303 --io 0xFF00 --rom 0x8000` against the stand-in ROM (`tests/hx20/fakerom.s`, above): every program compiled with `--cpu 6303`, linked with `hx20.ld` (at `$0C40`; the obj programs at `$2000`), recorded by `plmhx20 -q -n T` (the obj programs with `-l`) and checked by `castool.py check` against the format, the S-records and the options (1 test), then decoded from the recording by `castool.py srec` and run with the stand-in ROM linked for its address (1): `tests/hx20/X.plm` with `X.out` (CR LF newlines, FF for `CLS`; `X.in`, `X.rc`): `hello` (`CLS`, `PUTCH`, `PUTDEC`, lower case, `EXIT(42)`), `input` (`GETCH`, PF1 skipped), `interrupt` (NMI and ICF through `$011B`/`$0112`, the `JMP`s read back, IRQ1's left to the system while its interrupts keep coming, an end with interrupts disabled), `deep` (60 REENTRANT calls, STACKPTR within `$0A40`--`$0C3F`, MEMORY after the program), `time` (`TIME(1)`, `(10)`, `(100)`, `(250)`: 60, 600, 6000, 15000 cycles); then every run program with no `PLMCARGS`/`LDARGS`/`SIMARGS` line, no `.in` and no `NOT-HX20:` line (`bigframe` needs about 2K of stack; `bitops` and `structs` put variables at `$40`--`$43`, the HX-20's real-time clock; `intvec` writes the ROM's vectors), its `.out` with LF made CR LF; then the obj programs. 76 tests |
| hex20 | after M8 | the HX-20 hooks and plmhx20's recordings on hex20 with the real ROMs (above; `HEX20=` or `hex20` on PATH, `$HX20_ROMS`: MAME's zip or a directory, default `/usr/share/mame/roms/ehx20.zip`, picked by CRC into `build/tests/hex20-roms`; skipped without either): each program built as for the hx20 suite (`--cpu 6303`, `hx20.ld`, `plmhx20 -n T`, with the MEMSET address plmhx20 prints) and run by `tests/hx20/hex20.py` (`MEMSET`, `LOADM"CAS1:T.BIN",,R`, the recording played, the screen read from RAM after BASIC's prompt), four at a time (`HEX20_JOBS`): `tests/hx20/X.plm` with `X.screen` (the LCD; `X.keys` typed once the program runs, `{F1}` for PF1) on each ROM version found (1.1 and 1.0 in MAME's set): `hello`, `input` (`AB{F1}C` and RETURN), `deep`, and, only here, `tof` (20 timer overflows counted by an INTERRUPT 1 procedure); then, on 1.1, the hx20 suite's run programs but those whose code has DAA, SWI or WAI (`flags`: DEC), with `WIDTH 40,64` typed first, the virtual screen after LOADM's `Found:` line compared with `X.out` and BASIC's `>` (30); then the obj programs (at `$2000`, `-l`). 40 tests, about two minutes |
| run6303, obj6303, fuzz6303 | M6 | the run (42; a `NOT-6303:` line would leave one out, and since the CPU-neutral `RT_TIME` none has one), obj (2) and fuzz (200 seeds; `N=`) programs compiled with `--cpu 6303` and run in `sim6801 -c 6303 --io 0xFF00`, with the same expected output; a run program's `HD6301-USES:` line lists instructions its code must contain (`bitops`: `XGDX AIM OIM EIM TIM`). 6000 fuzz seeds passed |
| obj | M4 | programs of several modules (`tests/obj/NAME/`: `main.plm`, the main module, and others), each module compiled and assembled, linked by ld01 with the sim hooks at `$0100`, run in sim6801: `calls` (PUBLIC procedures with BYTE and ADDRESS arguments and results, a PUBLIC REENTRANT one recursing, a call back into the main module, a non-main module using hooks, MOVE, `*`, `/`, INITIAL and DATA) and `chain` (three modules, an exit status set in another module) |

## Milestones
| # | Milestone | Verification | Status |
|---|---|---|---|
| M1 | The skeleton: fork plm09 0.7.0-3 with its history; rename plmc09/plm09 to plmc01/plm01 (binary, `--version`, messages, spec, rpmlintrc, docs, man page, `/usr/share/plm01/runtime`), version 0.1.0; remove `--os9`, `--memory`, OS-9 and the 6809-only targets and suites; `make` builds plmc01 only; `make test` runs man, lex, parse and err; CI, spec and docs for M1 | `make test` passes with zero warnings; `make rpm` and rpmlint (0 errors, 0 warnings) | done |
| M2 | The runtime (crt0, mul16, div16, copy, time, parity) rewritten for the 6801, the sim hooks and the example template (the on-chip SCI), built with as01/ar01; the rt suite on sim6801; install of the runtime, the RPM's doc patch and dependencies on mc6801-tools and sim6801; CI with them; version 0.2.0 | rt suite (5 tests); `make test` with zero warnings; `make rpm` and rpmlint (0 errors, 0 warnings) | done |
| M3 | Expressions and statements with codegen "A" (stack-depth tracking, `TSX`-based access): `src/codegen.c` rewritten for as01 (with ordinary, EXTERNAL and PUBLIC procedures), as01's reserved names checked by sema, the run and fuzz suites and `make run F=` back (M4 tests skipped, `exprgen -n`), contrib's Makefiles for mc6801-tools; version 0.3.0 | run suite (33 tests, 5 skipped for M4), fuzz (200 seeds in `make test`; 5000 checked); `make test` with zero warnings (gcc and clang) | done |
| M4 | Procedures, REENTRANT frames (on the stack, `TSX` + depth, no frame pointer; frames past 255 bytes), programs of several modules, INTERRUPT procedures numbered by the 6801's vector table (sema, `RT_INTn` saving the flags and RT_COPY's words, `PLM_SETINT` in the sim hooks), `--vectors` with an ld01 script `runtime/vectors.ld` (installed); the obj suite in `make test`, the run suite's M4 tests, the fuzz suite's REENTRANT half; version 0.4.0 | run suite (41 tests), obj (2), err (206), fuzz (200 seeds in `make test`; 10000 checked, 6000 with padded frames); `make test` with zero warnings (gcc and clang); `make rpm` and rpmlint | done |
| M5 | MC-10 (16K RAM pack) and Alice targets: `runtime/mc10` (one library for both, on the ROMs' `POLCAT`, `CHROUT`, screen clear and RAM vectors; BASIC's stack; back to BASIC; `CLS`), load address `$5000`, `.c10` cassette files via objcopy01, the mc10 suite with a stand-in ROM in sim6801, the xroar-mc10 and xroar-alice suites on the real ROMs, `tools/mc10_screen.py`, contrib's `TARGET=mc10`; version 0.5.0 | mc10 (39 tests), xroar-mc10 and xroar-alice (7 each, on MAME's ROMs here; skipped in CI); `make test` with zero warnings (gcc and clang); `make rpm` and rpmlint | done |
| M6 | `--cpu 6303` (6301, 6303; 6801, 6803 the default): HD6301 code with as01's `CPU 6301` directive, `XGDX` for D/X moves, `AIM`/`OIM`/`EIM` for a variable ANDed, ORed or XORed with a constant, `TIM` for IF/WHILE bit tests; the runtime stays MC6801 code; the run6303, obj6303 and fuzz6303 suites in `sim6801 -c 6303`, a check that default output has no HD6301 instruction; version 0.6.0 | run6303 (41), obj6303 (2), fuzz6303 (200 in `make test`; 6000 checked), the default output of every run, obj, mc10 and fuzz program unchanged; `make test` with zero warnings; `make rpm` and rpmlint | done |
| M7 | Psion Organiser II XP target: `runtime/psion` (the operating system's DP$EMIT and KB$GETK, `CLS`, the RAM vectors of the free interrupts, the system's stack, a return to OPL with the exit status), `psion.ld`, plmob3 (OB3 files with a self-relocating QCO_RUN_ASSEM stub, OPK images; `-m`, `-s`, `-w`; man page, installed, in the RPM), the psion suite with a stand-in operating system and OPL in sim6801 and an independent OB3/OPK checker, the mame-psionxp suite on the real ROM, contrib's `TARGET=psion`; version 0.7.0 | psion (117 tests), mame-psionxp (4, on MAME's ROMs here; skipped in CI), man (2); `make test` with zero warnings (gcc); `make rpm` and rpmlint | done |
| M8 | Epson HX-20 target: `runtime/hx20` (the jump table's DSPSCR and KEYIN, `CLS`, the RAM vectors of the free interrupts, a stack of the program's own at `$0A40`--`$0C3F`, a return to BASIC or the monitor), `hx20.ld`, plmhx20 (cassette recordings as the monitor's W writes them, WAV files for BASIC's `LOADM`; `-n`, `-l`, `-q`; man page, installed, in the RPM), the hx20 suite with a stand-in ROM in sim6801 and an independent decoder of the recordings, contrib's `TARGET=hx20`; no emulator suite (MAME's `ehx20` doesn't boot, and its cassette isn't connected; the hex20 suite came after 0.8.0, on hex20); version 0.8.0 | hx20 (76 tests), man (3); `make test` with zero warnings (gcc); `make rpm` and rpmlint | done |
| later | Codegen "B": a temporary pool | the suites, and code size | |

plm09's own milestones (M0–M10 and the additions after them, which built
the front end, the 6809 code generator, its targets and test suites) are
in plm09's DESIGN.md and in the git history up to the fork.

## Known gaps
- **Language:** PUBLIC and EXTERNAL variables, and `:=`, are not supported. Arrays are one-dimensional and can't be parameters.
- **Interrupts in sim6801:** only IRQ and NMI can be raised; the on-chip SCI and timer interrupts (0–3) are tested by their vectors and by running their entries through IRQ's vector. The HD6301's extra vectors (TRAP at `$FFEE`; the HD6301X/Y's IRQ2 and others below `$FFF0`) have no INTERRUPT number.
- **MC-10 and Alice:** no hooks for the 4K machines without the RAM pack, or for the Alice 32 and Alice 90 (another ROM, with its RAM vectors at `$3200` and an EF9345 display; MAME's `alice32.zip`, `alice90.zip`) or the MCX-128 expansion's BASIC (`alice_mcx128.zip`, vectors at `$0100`). The clock (0.894886 MHz) is assumed for both machines. `GETCH` has no cursor. Programs with input files can't run in the mc10 suite unless they stop before the input ends (the fake `POLCAT` returns "no key" there, and `GETCH` waits). The xroar suites can't type a `CLEAR` before the program (`-run` types its own line first).
- **Psion Organiser II:** the XP only (CM, LA, LZ and POS models untested; see TODO). Loading through the Comms Link (`XTRECV:` with type 3) follows its manual but couldn't be tried here (no Comms Link emulation); the procedures were loaded from datapak images under MAME. The program runs on the system's stack by default (about 200 bytes); overflowing it, or a program that never ends (ON/CLEAR isn't checked meanwhile), needs the battery taken out. `TIME` is lengthened by the keyboard interrupt. The interrupts left to programs (SIO, TOI, ICI, IRQ1) were tested only in sim6801. No hooks for the Organiser's serial port, buzzer, clock or files.
- **Epson HX-20:** nothing has run on a real HX-20. On hex20 (the hex20 suite) with the real ROMs, BASIC's `LOADM` loads the recordings and runs them with `,,R`, and the hooks' output, input, stack, interrupt vectors and return to BASIC work; the monitor's A, R and G (and G's `Break` on return) were read from the ROM, not run, and NMI, SCI and ICF procedures ran only in sim6801. hex20 lacks DAA (DEC), SWI and WAI, and runs BRN's offset byte as an opcode (above), and isn't packaged. MAME's `ehx20` 0.289 doesn't boot, and its driver (0.289 and master) doesn't connect the cassette. The program's stack is 512 bytes, fixed by the hooks (`RT_STACKTOP` `$0C40`); BREAK isn't handled while a program runs; no hooks for the printer, the sound, the serial ports or the cassette. The expansion unit's RAM (`$4000`--`$5FFF`) isn't used (plmhx20 refuses a program past `$3FFF`).
- **REENTRANT frame layout** keeps declaration order (for aliases), so scalars declared after a big array are reached the long way; `may_copy()` counts any EXTERNAL call (hooks included) as a possible MOVE.
- **STACKPTR** is the 6801's S (one below the last byte pushed), as `STS`/`LDS` see it; M2's notes had considered S + 1 (the 6809's meaning), but M3 took S itself, so that reading and setting it agree with `STS`/`LDS` (and with `RT_MAINS`). Differences of two readings, which is what programs measure, are the same either way.
- **Size:** M3 made no attempt at optimization beyond plm09's (simple operands used directly, constant offsets folded, `ABX`/`MUL` for BYTE subscripts). Commutative operators still push their right operand when only the left one is simple (`TOTAL + I` pushes I), and uninitialized variables are stored in the image as zeros (`.DATA`); code generation "B" and ROM-based targets will want both looked at (the MC-10's cassette files carry those zeros too).

## Verification (end-to-end)
- `make && make test` builds plmc01, plmob3 and plmhx20 without warnings and the runtime, and runs the rt, man, lex, parse, err, run, obj, mc10, xroar-mc10, xroar-alice, psion, mame-psionxp, hx20, hex20, fuzz, run6303, obj6303 and fuzz6303 suites (the xroar ones need XRoar and the ROMs, mame-psionxp MAME and the Psion's ROMs, hex20 hex20 and the HX-20's ROMs).
- `make rpm`, then `rpmlint -r plm01.rpmlintrc` on the RPMs and the spec: 0 errors, 0 warnings.
- `make docs` rebuilds the manual.

## Documentation rule
Every changed or added feature updates the matching files in `docs/`, in the same commit:
- `plmc01.md` for the compiler, language, hooks or code generation
- this file for architecture, layout, test suites or milestones
- `README.md` when anything users see changes
- `man/plmc01.1` when plmc01's options, exit statuses or usage change (`man/plmob3.1` for plmob3's, `man/plmhx20.1` for plmhx20's)

Then rebuild the PDF with `make docs`.
