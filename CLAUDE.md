# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

plm01 is a Linux compiler (`plmc01`, written in C11) for PL/M-80 (a "tiny core" subset that is in fact most of it) for the Motorola MC6801/6803 and Hitachi HD6301/6303. It is a fork of plm09 (the 6809 compiler, local clone `~/claude/plm09`, https://github.com/retrotinker/plm09), made from plm09 0.7.0-3 (commit `c0b93fad8905`) with its history; don't change plm09 from here. GitHub: retrotinker/plm01 (public; `origin`). Commit and push only when the maintainer asks; no tags or releases yet.

**Status: milestones M1 (the skeleton), M2 (the runtime), M3 (the 6801 code generator: expressions and statements), M4 (REENTRANT, INTERRUPT, `--vectors`, modules) and M5 (the MC-10 and Alice targets) are done** (version 0.5.0). The front end (lexer, parser, sema, symtab, util) is plm09's and complete. `runtime/` is the 6801's (as01 source: crt0, mul16, div16, copy, time, parity; hooks `sim`, `mc10` and `example`; `vectors.ld`, the ld01 script for `--vectors`), built by `make`, installed, and tested by the rt suite in sim6801. The code generator emits MC6801 assembly for as01 (codegen "A": hardware stack, compile-time stack-depth tracking, `TSX`-based access, REENTRANT frames on the stack without a frame pointer). The milestones (docs/DESIGN.md has the table; keep it current):
- M3 (done): expressions and statements with codegen "A" → the run suite and fuzz
- M4 (done): procedures, REENTRANT frames, multi-module (obj suite), interrupts with the 6801's vector table and `--vectors`
- M5 (done): MC-10 (16K RAM pack) and Alice targets: `runtime/mc10` (one library for both ROMs), `.c10` cassettes via objcopy01, a stand-in ROM in sim6801 (mc10 suite), XRoar screen tests (xroar-mc10, xroar-alice)
- M6: a 6303 code generation option (XGDX etc.); M7: Psion Organiser II; M8: Epson HX-20; later: codegen "B" (a temporary pool)

The 6801: A, B, D, X, S only (no Y, U or DP register; direct addressing is page zero); indexed only `n,X` with n 0–255; no `,S` addressing (`TSX` gives X = S+1), no `CMPD`, no `SEX`; `PSHX`/`PULX`, `ABX`, `MUL`, `LDD`/`STD`/`ADDD`/`SUBD`/`LSRD`/`ASLD`. The HD6301 adds `XGDX`, `AIM`/`OIM`/`EIM`/`TIM`, `SLP`.

Tools from M2 on: mc6801-tools 2.3.0 or later (local clone `~/claude/mc6801-tools`, read its CLAUDE.md): as01 (`-c 6301` for HD6301 instructions; `LBRA`/`LBSR`/`LBcc` relaxed to short branches when in reach), ld01, ar01, objcopy01. Simulator: sim6801 1.0.0 or later (local clone `~/claude/sim6801`, read its CLAUDE.md): `--io BASE` gives sim6809's I/O block and exit statuses, so plm09's run tests and expected outputs carry over. A change there that plm01 needs is made, released and packaged in that project first.

Removed from plm09 at M1 (don't bring back): `--os9`, `--memory`, the OS-9 position-independent mode (`pic`, `sema_pic`), `runtime/crt0os9.s`, `runtime/os9`, the coco, flex, simon6809, kswichit and searle6809 targets, the suites coco, xroar, os9, nitros9, flex, dragonflex, simon6809, kswichit, searle6809, and `tools/coco_screen.py`/`flexdisk.py`.

Requirements: gcc (or clang), make, mc6801-tools 2.3.0 or later (`make` builds the runtime with as01/ar01; the rt, run, obj, mc10 and fuzz suites assemble and link with as01/ld01/objcopy01), sim6801 1.0.0 or later (rt, run, obj, mc10, fuzz), python3 and groff; optionally XRoar (1.13.1 here) and the MC-10/Alice ROMs for xroar-mc10 and xroar-alice (`$MC10_ROM`, `$ALICE_ROM`: the 8K image or a MAME zip, default `/usr/share/mame/roms/mc10.zip`, `alice.zip`; never copy the ROMs, or anything derived from them byte for byte, into the repository); found on PATH or given as `AS01=`, `AR01=`, `LD01=`, `OBJCOPY01=`, `SIM6801=` (e.g. `PATH=~/claude/sim6801/build:$PATH`). `make docs` needs pandoc and xelatex.

## Commands

- `make` builds `build/plmc01` with `-std=c11 -Wall -Wextra -Werror`, and the runtime libraries in place (`runtime/crtplm.o`, `runtime/libplm.a` from `RT_MODULES`, `runtime/TARGET/libhooks.a` for `HOOK_TARGETS` = sim mc10) with as01/ar01. Warnings are errors (`WERROR ?= -Werror`; `CFLAGS`/`LDFLAGS` are only `-O2 -g`/empty, so rpmbuild's flags can replace them without losing the warnings).
- `make install` copies `plmc01` to `$(DESTDIR)$(BINDIR)` (`BINDIR ?= $(PREFIX)/bin`, `PREFIX ?= /usr/local`), `docs/man/plmc01.1` to `$(DESTDIR)$(MANDIR)/man1` (`MANDIR ?= $(PREFIX)/share/man`), and the runtime (sources, `crtplm.o`, `libplm.a`, `vectors.ld`, `sim/`, `mc10/`, `example/`) to `$(DESTDIR)$(DATADIR)/plm01/runtime` (`DATADIR ?= $(PREFIX)/share`). Test it with `DESTDIR=/tmp/...`, never into system paths.
- `make rpm` / `make srpm` build `plm01.spec` from `git archive v$(VERSION)` (HEAD until the version is tagged, so commit first) into `build/rpm`; check with `rpmlint -r plm01.rpmlintrc build/rpm/RPMS/*/*.rpm build/rpm/SRPMS/*.rpm plm01.spec` (0 errors, 0 warnings; the rpmlintrc filters rpmlint's complaints about the 6801 libraries in `/usr/share/plm01`, and rpmlint reports an unused filter as an error). `VERSION` in the Makefile (`PLM01_VERSION`, printed by `--version`) must match the spec's `Version`; bump both and add a `%changelog` entry together. The spec `BuildRequires: mc6801-tools >= 2.3.0, sim6801 >= 1.0.0` and the TeX packages, `Requires: mc6801-tools >= 2.3.0`, builds plmc01 and the runtime, runs the suites needing nothing external in `%check` (all but xroar-mc10 and xroar-alice, listed explicitly), installs the runtime in `%{_datadir}/plm01/runtime`, and rebuilds the PDF from the patched Markdown into the noarch `plm01-doc`. A mock build needs the mc6801-tools 2.3.0 and sim6801 RPMs through `mock --addrepo` (a local repo made with `createrepo_c`).
- The RPM's docs say `-L/usr/share/plm01/runtime ...`: `make rpm` generates `SOURCES/plm01-$(VERSION)-datadir.patch` with `tools/rpmdocs.py`, which rewrites every `-I runtime`, `-Lruntime`, `-Sruntime/...` and `runtime/...` path in the files listed in `RPMDOCS` (Makefile: README.md, docs/plmc01.md, docs/man/plmc01.1) and swaps each `<!-- source-paths -->` block (`.\" source-paths` in man pages) for the `installed-paths` comment block before it, with `@RUNTIME@` filled in. It fails if a listed file doesn't change, so add a file to `RPMDOCS` only if it has runtime paths, and wrap any sentence that is only true in the source tree in such a block. Don't write `runtime/...` paths to files that aren't installed.
- `make test` runs rt, man, lex, parse, err, run, obj, mc10, xroar-mc10, xroar-alice, fuzz (the xroar ones skip themselves without XRoar or the ROM, as in CI). A single suite: `make <suite>-test`; `make fuzz-test N=...` (default 200 seeds). `make run F=prog.plm` compiles, assembles, links and simulates one program, then prints its output and `rc=N`.
- `make clean` removes `build/` and the runtime's objects and libraries.
- GitHub Actions CI (`.github/workflows/ci.yml`) runs `make test` with gcc and clang in a `fedora:44` container (make, the compiler, python3, groff-base, diffutils), with mc6801-tools (`as`, `ar`, `ld` directories) and sim6801 built from their masters and put on PATH. Changing workflow files needs the gh token's `workflow` scope.
- `make docs` rebuilds `docs/plmc01.pdf` from its Markdown source with pandoc + xelatex (`docs/tex/footnotehyper.sty` stands in for a package this TeX installation lacks). See the documentation rule below.

The suites are run by `tests/run_tests.sh <suite>`. On a mismatch it prints a diff and leaves `*.diff` files and every intermediate (`.s`, `.o`, `.lst`, `.aout`, `.s19`, stdout, stderr) in `build/tests/`. There is no single-test switch. man, lex, parse and err need only plmc01, python3 and groff; rt, run, obj, fuzz and `one` look up as01, ld01, objcopy01 and sim6801 lazily in `need_tools()`. Any as01 or ld01 output (a warning) fails a test. To repeat a run test by hand:
```
build/plmc01 -o build/t.s t.plm
as01 -o build/t.o -l build/t.lst build/t.s
ld01 -T0x0100 -Lruntime -Lruntime/sim -o build/t.aout -Cplm build/t.o -lhooks -lplm
objcopy01 -O srec build/t.aout build/t.s19
sim6801 --io 0xFF00 build/t.s19 </dev/null; echo rc=$?
```
(With `--vectors`: `ld01 -T0x0100 -Sruntime/vectors.ld -Lruntime -Lruntime/sim -o build/t.s19 -Cplm build/t.o -lhooks -lplm`, no objcopy01.)
To repeat an rt test by hand (harness tests; a test exporting `PLM_MAIN` links `-Cplm X.o -lhooks -lplm` instead of the harness):
```
as01 -o build/h.o tests/rt/harness.s
as01 -o build/t.o -l build/t.lst tests/rt/misc.s
ld01 -T0x0100 -Lruntime -Lruntime/sim -o build/t.aout build/h.o build/t.o -lplm -lhooks
objcopy01 -O srec build/t.aout build/t.s19
sim6801 --io 0xFF00 build/t.s19 </dev/null; echo rc=$?
```

**Test file conventions:**
- **man:** `docs/man/plmc01.1` must format with no output from `groff -man -ww -z`, and every option `--help` lists (lines starting with spaces and `-`) must appear in the page as a whole word, written with `\-`.
- **lex / parse:** `tests/lex/X.plm` + `.tok` and `tests/parse/X.plm` + `.ast`. These are golden files compared with `plmc01 --tokens` and `plmc01 --ast` output.
- **err:** `tests/err/X.plm` + `.err`. Compilation must fail, and its stderr must contain the first line of `.err`. An optional first line `/* PLMCARGS: ... */` passes compiler options, relative to the repository root (the suites' working directory), as in `include_dir`. INCLUDE fragments live in subdirectories (`tests/err/include/`, `tests/run/include/`), which the `*.plm` globs don't reach.
- **rt:** `tests/rt/X.s` + `X.out`: the runtime libraries called from 6801 assembly, assembled by as01 and linked by ld01 at $0100 (any as01 or ld01 message, a warning included, fails): with `-Cplm ... -lhooks -lplm` if X exports `PLM_MAIN`, otherwise with `tests/rt/harness.s` (sim6801's `harness.inc` made an ld01 module: `TBEGIN`/`TEND`, `JSR CHKA` + `FCB`, `JSR CHKD` + `FDB`, `JMP DONE`) and `-lplm -lhooks`; run in `sim6801 --io 0xFF00`. The expected output is stdout followed by a last line `rc=N`. Then `runtime/example/hooks.s` must assemble and link (with `rt-hooks.o`) in place of `-lhooks`. Import a symbol under the location counter that defines it (`RT_ENTRYS`, `RT_CDST`, `RT_CSRC`, `RT_CEND` under `.BSS`), or ld01 warns. `setint` checks `PLM_SETINT` for B = 0–7 (vectors read back) and IRQ/NMI through the I/O block. Use `LBSR`/`LBRA` (or `BSR`) within a module: as01 warns `short branch would do` on a `JSR`/`JMP` in reach.
- **run:** `tests/run/X.plm` + `.out`, plus optional `.rc` (expected exit status, default 0) and `.in` (stdin). Compiled, assembled by as01, linked by ld01 at `$0100` with the sim hooks, made S-records by objcopy01, run in `sim6801 --io 0xFF00`; stdout plus `rc=N` compared. An optional first line `/* PLMCARGS: ... */` passes compiler options, a `/* LDARGS: ... */` line (in the first two) ld01 options (C numbers: `-T0x0100`, not ld09's `-T0100`, which ld01 reads as octal; the last `-T` wins), and a `/* SIMARGS: ... */` line (in the first three) sim6801 options (`vectors`: `--rom 0xFFF0 --reset`). With `--vectors` in PLMCARGS the program is linked with `-Sruntime/vectors.ld` straight to S-records. sim6801 can raise only IRQ and NMI (I/O block +6/+7, timer +8..+10): `intvec` tests interrupts 0–3 by their vectors and by running each entry through IRQ's vector.
- **mc10:** `tests/mc10/X.plm` with `X.out` (CR newlines, as the MC-10's: write it with `printf '...\r'`; + `X.in`, `X.rc`; a test without `.out` runs only under XRoar, like `tof` and `time`, which use the 6803's timer that sim6801 lacks), linked at `$5000` with `runtime/mc10`, made S-records and run in `sim6801 --io 0xFF00 --rom 0xE000` together with `tests/mc10/fakerom.s` (placed by `fakerom.ld`, `ld01 -A PROG=0x5000`), loaded last so its S9 entry (a fake `EXEC`) wins. The fake ROM: `POLCAT` = the I/O block's input (0 at its end: `GETCH` then waits, so input must end with what stops the program), `CHROUT` writes A unchanged, `$FBD4` prints `[C]`, vectors at `$FFF0` through RAM `$4200` + 3n; its `EXEC` puts `RTI`s in the RAM vectors, `SEI`, `LDS #$4F9A`, `JSR PROG`, and exits 99 (S changed), 97 (I clear) or 98 (a RAM vector not BASIC's again), else with the hooks' B. Then the run programs without `PLMCARGS`/`LDARGS`/`SIMARGS`, `.in` or a `NOT-MC10:` line, their `.out` with LF made CR; then `tests/mc10/obj/` (main.plm, util.plm, main.out) linked at `$6000` against a fake ROM made with `-A PROG=0x6000` (the S9 entry checked).
- **xroar-mc10, xroar-alice:** the `tests/mc10` programs with an `X.screen` file (+ `X.keys`, XRoar `-type` text: `\r` is ENTER), and `tests/mc10/obj` (`obj/main.screen`), as `objcopy01 -O c10 -n T` files under `xroar -machine mc10|alice -bas ROM -run T.c10 -trap pc=0xE271 -trap-range 2 -trap-snap X.sna -trap-timeout 0 -timeout 60`; `tools/mc10_screen.py` prints the 32×16 screen. The same `.screen` files serve both machines. Start each program with `CALL CLS` (BASIC's `F T` from CLOADM is on the screen otherwise). XRoar facts the suites rely on:
  - The MC-10 and Alice have no cassette motor control, so XRoar's tape stays paused: a typed `CLOADM` with `-load-tape` (`.c10` or `.wav`) never finds the file. `-run` starts the tape and types `CLOADM:EXEC`; `-type` text is typed after that line, and reaches the program's `GETCH` (the ROM's `POLCAT`), so nothing (such as `CLEAR`) can be typed before the program runs.
  - `$E271` is BASIC's command loop: trigger 1 is the start-up, trigger 2 the return from the program (`-trap-range 2`; an error message would come there too, and show on the screen).
  - `-bas FILE` loads the BASIC ROM for these machines too (the help says "CoCo only"). The suite extracts the ROM from a zip into `build/tests/roms`.
  - The snapshot keeps the internal 4K (chunk `RAM0`, `$4000`--`$4FFF`) apart from the RAM pack (`RAM1`); `mc10_screen.py` finds the screen 512 bytes before BASIC's RAM vectors at `$4200` (seven `3B 00 00`, then `7E EC 2E`), which are there only if the hooks put them back.
  - XRoar's MC6803 counts cycles as the MC6801 data sheet does (`time`: 8827), and raises the timer interrupts (`tof`).
- **obj:** `tests/obj/NAME/` (`main.plm`, the main module, + other modules + `main.out`, optional `main.rc`/`main.in`): each module compiled and assembled, all linked by ld01 at `$0100` with the sim hooks, run in sim6801.
- **fuzz:** `tests/gen/exprgen.c [-n] SEED out.plm out.expected` writes a random expression program and computes its expected output with its own C model of the typing rules; half the programs run inside a REENTRANT procedure (`-n`, M3's mode, keeps them at the outer level with the same random draws), and of those, seeds with `seed % 3` 1 or 2 start the frame with an unused `PAD` array of 236 or 300 bytes so the scalars are partly or wholly beyond `TSX`'s 255-byte reach. Built with `$CC` (the Makefile exports it). A failing program is kept as `build/tests/fuzz-fail-SEED.plm`. If you change a typing rule, change it in both `src/sema.c` and `exprgen.c`.

## Documentation rule

Every changed or added feature must update the matching files in `docs/`, in the same commit as the feature:
- `docs/plmc01.md`: compiler options, language, semantics, diagnostics, hooks, code generation
- `docs/DESIGN.md`: architecture, repository layout, test suites, milestones and differences from the plan
- `README.md` as well, whenever anything users see changes
- `docs/man/plmc01.1` whenever plmc01's options, exit statuses or usage change (the man suite checks every `--help` option appears)

Then run `make docs` and commit the regenerated `docs/plmc01.pdf`. The manuals quote real output and messages, so take them from actual runs and check them against the code (for example `plmc01 --help`, and the `error_at`/`unsupported` strings in `src/`). Describe plm01 as it is: mark what is still plm09's 6809 code as such, with the milestone that replaces it.

## Architecture

### Compiler (`src/`)

The pipeline is `lexer.c` → `parser.c` (recursive descent, builds `ast.h` nodes) → `sema.c` (with `symtab.c`) → `codegen.c`, and `main.c` is the driver. Each stage reports the first error through `error_at()` in `util.c` and exits. Error tests match these messages, so a reworded message means updating `tests/err/*.err`.

- **Lexer and parser:**
  - The parser pulls tokens from the lexer through a growable lookahead buffer that also does LITERALLY substitution: `peek_at(k)` expands visible literal names at positions 0..k.
  - A name being *defined* must be read with `next_raw_ident()`, and tested with `raw_type()`, never with an expanding peek. Otherwise an outer literal would be substituted for it.
  - The parser has its own scope stack (`lit_push`/`lit_pop`/`declare_name`) for literals and the names that hide them.
  - Strings are `T_STRING` tokens: one or two characters make a constant, and longer ones are only valid as LITERALLY text.
  - `$` in column 1 starts a control line (`control_line()` in lexer.c); only `$INCLUDE(file)` / `$IC(file)` has an effect, and other controls are skipped (with any `(argument)`) with a warning. The err suite checks only the first line of `.err`, so `control_ignored` checks the warning and then fails on purpose. The lexer keeps a stack of reading positions and switches files transparently; every `Loc` has a `file` index into `src_files` (`loc_file()`), so diagnostics and `src_line(loc)` follow included files. Construct `Loc`s with all three fields (`-Wmissing-field-initializers`). `lex_tokens()` sets `in_body` so LITERALLY text never pops a file or reads a control line.
- **Unsupported features** (PUBLIC and EXTERNAL on variables, `:=`, and so on) are rejected in the parser with "X is not supported".
- **Labels:** any statement can carry labels (`Stmt.labels`). `DECLARE L LABEL [PUBLIC|EXTERNAL]` is a `D_LABEL` decl; sema enters it before `collect_labels()`, which then binds the block-level definition to it (`Symbol.label_declared`/`defined`/`used`). EXTERNAL labels use their exact name in the assembly; PUBLIC ones get `NAME EQU G_NAME`. Every DO body is its own scope, and `collect_labels()` must run before a block's declarations and statements are checked, because labels may be used before they are defined, even from procedures.
- **Arrays:** `NAME(args)` in an expression is parsed as `E_CALL`. Sema turns it into `E_INDEX` (`lhs` = subscript) when NAME is an array, and folds the built-ins `LENGTH`/`LAST`/`SIZE` into constants (`LENGTH`/`LAST` are BYTE if 255 or less). Assignment targets are parsed as `E_INDEX` directly.
- **INTERRUPT numbers** are the 6801's vectors, `$FFF0 + 2n` (`sema_interrupt[INTERRUPTS]`, 7 entries): 0 SCI, 1 timer overflow, 2 output compare, 3 input capture, 4 IRQ, 6 NMI; 5 (`INT_SWI`) and > 6 are errors. plm09's were 0 IRQ, 1 FIRQ, 2 NMI. Sema sets `Proc.moves` (a MOVE) and `Proc.calls_external` for the interrupt entries.
- **Built-ins:** all PL/M-80 built-in procedures other than LENGTH/LAST/SIZE, on undeclared names, become `E_BUILTIN` (`builtin`, `lhs` = argument, `rhs` = count; MOVE keeps `args`) in `check_value_builtin()` (table `builtins[]`; TIME and MOVE only as `CALL`), compiled by `gen_builtin()`; `exprgen.c` models most of them. The predeclared variables MEMORY and STACKPTR are symbols (`Symbol.predef`) in a scope with id -1 around the program's, so declarations hide them: MEMORY is the linker's end of the data (ld01's `__end`), and a read of STACKPTR becomes `BI_STACKPTR`. Hooks give `RT_CYCLES100` (TIME). INPUT and OUTPUT (8080 port I/O) are deliberately not provided: `lookup()` reports an undeclared one as "not supported" (use a BYTE variable AT the device), and they are ordinary declarable names.
- **Structures:** `NAME[(i)].M[(j)]` becomes `E_MEMBER` (`member_suffix()`). A whole structure is only allowed under `.` and the built-ins, which sema tracks with `whole_ok`/`shorthand_ok`; always check subscripts with `check_sub()`, which clears them.
- **Declaration order:** sema processes declarations in source order (declare before use). A procedure's name is visible inside its own body. The one exception: `check_block` predeclares the outer level's REENTRANT procedures (`Symbol.pending`), and `lookup()` lets only REENTRANT procedures see a pending one.
- **Output of sema:** it gives every `Expr` a `type` (BYTE or ADDRESS), resolves `sym`, sets `Stmt.proc` for RETURN, and fills `sema_vars` (the data section) and `sema_procs` (the order procedures are emitted in). It also checks argument counts and typed/untyped procedure use, and builds a call graph that rejects any cycle through a procedure that isn't REENTRANT (`check_recursion`), because those use static storage as in classic PL/M-80.

Debug output: `plmc01 --tokens` and `plmc01 --ast`.

**Semantic rules that are easy to get wrong:**
- All arithmetic and comparisons are unsigned.
- BYTE op BYTE for `+ - MOD AND OR XOR` gives BYTE; `+ -` wrap at 8 bits *before* any widening.
- `*` and `/` always give an ADDRESS result. `MOD` follows the `+ -` rule: BYTE MOD BYTE is BYTE. (Checked against the z80pack PL/M-80 summary; Intel manual 9800268B is the primary source.)
- One-character string constants are BYTE, two-character ones ADDRESS.
- Relationals give 0FFH or 00H.
- IF and WHILE test only bit 0 of the condition.
- AND and OR do not short-circuit.
- The "flags" (PLUS, MINUS, SCL, SCR, DEC, CARRY, ZERO, SIGN, PARITY) are those of the last `+ - PLUS MINUS SCL SCR DEC` executed, kept in `RT_CC` (carry bit 0, half carry bit 5) and `RT_RES` (the result; a BYTE stored twice) by `save_flags()`, only as far as `sema_carry`/`sema_half`/`sema_result` say; interrupt entry code saves them. Right operands are evaluated before left ones (and a count before its pattern), and `exprgen.c`'s carry statements model exactly that, so keep the order if you change `gen_operands`. In BYTE code A is free, which `save_flags` and DEC rely on.
- Constants of 255 or less are typed BYTE.


### Runtime (`runtime/`, M2)

DESIGN.md "Runtime libraries and targets" has the details and the reasons. `crt0.s` → `crtplm.o` (`ld01 -Cplm`: `STS RT_ENTRYS`, `LDX #RT_STACKTOP`/`BEQ`/`TXS` unless 0 (S = RT_STACKTOP − 1: the stack is the memory below it), `JSR PLM_MAIN`, `CLRB`, `JMP PLM_EXIT`), one module per routine in `libplm.a`, and `runtime/TARGET/hooks.s` → `libhooks.a` (`sim`; `example/hooks.s` is a template linked as an object). Interfaces (the 6801 has only A, B, X, S, CC):
- `RT_MUL16`: X × D → D (low 16 bits); X preserved. `RT_DIV16`: X / D → quotient D, remainder X; ÷0 gives $FFFF and the dividend. Both stack-only (`TSX`), reentrant.
- `RT_COPY`: source X, count D (0 copies nothing), destination in the `.BSS` word `RT_CDST` (store it first; import it under `.BSS`); returns X = source + count, `RT_CDST` = destination + count. Uses fixed words (`RT_CSRC`, `RT_CEND`, exported for the interrupt entries, which save all three): not reentrant.
- `RT_TIME`: B × 100 µs; a pass is 6 × `RT_TIMEK` + 10 cycles (MC6801 counts), `RT_TIMEK = (RT_CYCLES100-7)/6` defined by the hooks (as01 can't compute with an import); exact at 1 MHz (100 cycles). The HD6303's counts differ (4K + 8): M6.
- `RT_PARITY`: B → $FF (even) or 0; X kept.
- Hooks export `RT_STACKTOP`, `RT_CYCLES100`, `RT_TIMEK`, `PLM_EXIT`, `PLM_HALT`, `PLM_SETINT`, `PUTCH`, `PUTDEC`, `GETCH`, `EXIT` (mc10 also `CLS`). ABI: arguments pushed as words (`PSHB`, `PSHA`), left to right, last also in D, caller pops; after `TSX` the return address is at 0,X and the last argument at 2,X; hooks may change A, B, X, CC. sim: I/O at $FF00 (`sim6801 --io 0xFF00`), `RT_STACKTOP` $FF00, `RT_CYCLES100` 100 (1 MHz), `PLM_SETINT` stores X at $FFF0 + 2B for B = 0–4, 6 (5 SWI, 7+ ignored); example's `PLM_SETINT` is empty (vectors in ROM: use `--vectors`). example: the on-chip SCI ($10–$13), set up on first use unless already enabled, `RT_CYCLES100` 123 (1.2288 MHz).
- **mc10** (the MC-10 and the Alice: their ROMs differ only in `$F85F`–`$F9C5`, the keyboard; DESIGN.md "The MC-10 and Alice target" lists every ROM address used and how it was found): `RT_STACKTOP` 0 (BASIC's stack; `PLM_EXIT` returns with `LDS RT_ENTRYS`/`RTS` to `EXEC`'s caller, `SEI` first: BASIC runs with I set), `RT_CYCLES100` 89 (0.894886 MHz), `PUTCH` LF→CR then `JMP` through `$FFDE` (CHROUT), `GETCH` through `$FFDC` (POLCAT) until a key, `PUTDEC` ends with CR, `CLS` `LDAB #$60`/`JMP $FBD4`, `PLM_SETINT` writes `JMP X` at `$4200` + 3B (B = 0–4, 6; the ROM's vectors jump there) after saving the 3 bytes once, `PLM_EXIT` puts them back. Default load address `$5000` (the RAM pack; `CLEAR 100,20480` keeps BASIC below it).

### Code generator (`src/codegen.c`, M3: MC6801 for as01)

M3 rewrote plm09's 6809 code generator for the 6801 ("code generation A"), keeping its structure (one `gen_*` per construct, the evaluation order the fuzz model mirrors, the output names and file layout); M4 added REENTRANT frames, INTERRUPT entries and `--vectors`. docs/DESIGN.md "Codegen" has the details and the reasons; docs/plmc01.md "Generated code" the user's view.

**Code generation conventions:**
- BYTE values live in B (A undefined, and free in BYTE code) and ADDRESS values in D. A BYTE result is widened with `CLRA` only where a 16-bit value is needed (`gen_as`; a constant is loaded with `LDD #` directly).
- **X is scratch:** nothing lives in X from one operand to the next; whatever needs X loads it right before use (`TSX`, `LDX base`, `LDX #V`, X = D). Don't add code that keeps a value in X across the evaluation of an expression.
- **Binary operators:** evaluate the right operand, `push()` it (`PSHB`, or `PSHB`/`PSHA`: big-endian at `0,X`/`1,X`), evaluate the left, then `opnd_begin()` (`TSX`), `op 0,X` (`1,X` for a low byte), `opnd_end()` (`drop_bytes()`: `INS` per byte, `PULX` per word; neither changes A, B or CC). A constant or a fixed-location variable of the operation's width is used directly as the operand (`simple_operand`). Keep the right-first order: the flags and `exprgen.c` depend on it.
- **Stack depth:** `depth` is the bytes the current statement's code has pushed at the point being emitted. Every push/pull/drop goes through `push`/`pull`/`drop_bytes` (or adjusts `depth` by hand, as the few direct `PSHA`/`PULX` do); `gen_stmt` fails with an internal error if a statement doesn't start and end at 0. REENTRANT frames are reached as `TSX` / `off+depth,X` (below).
- X = D is `d_to_x()` (`PSHB`/`PSHA`/`PULX`), D = X `x_to_d()` (`PSHX`/`PULA`/`PULB`): stack-only, so interrupt-safe; no scratch words.
- Compares: `CMPB`; 16-bit `SUBD` (no `CMPD`; D is dead after a compare). Unsigned branches only (BLO/BHS/BHI/BLS). Relational values with a short branch (`CLRB` / `LDAB #$FF`); IF and WHILE branch straight on the compare (`gen_cond_false`), otherwise `LSRB` / `LBCC`.
- Control flow uses as01's long branches (`LBcc`, `LBRA`), calls `LBSR` (`emit_call`), jumps `LBRA` (`emit_jump`): never `JSR`/`JMP` to a label (as01 warns `short branch would do` when in reach, and the suites fail on any as01 message). `JMP 0,X` (DO CASE) is fine.
- **Indexed offsets are 0–255** (`n,X` only; no `D,X`, no `LEAX`, no `,S`). Constant subscripts are `fixed_location()` operands (`V_A+k`, extended or direct). BASED constant offsets go through `based_x()` (`LDX V_P`, or for an offset over 255 `LDD V_P`/`ADDD #k`/X = D with D saved for a store). Computed subscripts: `gen_elem_x()` (X = element address: a BYTE subscript with 1–4-byte elements is `LDX #V_A`/`ABX`×size; otherwise `gen_elem_addr()`: offset in D from `gen_elem_offset()`, which returns the constant part, folded into `ADDD #V_A+c` or `ADDD V_P`, then X = D). `gen_scaled()`: BYTE subscript × non-power-of-two size ≤ 255 is `LDAA #n`/`MUL`; otherwise `scale_d()` (`ASLD`, or `LDX #n` + `RT_MUL16`). Element sizes come from the symbol (`elem_size`), not the expression's type. A store pushes the value, forms X, pulls the value (pulls leave X alone), stores through `0,X`.
- `gen_addr()` handles every form of the dot operator (address in D).
- BYTE*BYTE: `TBA`, right operand in B, `MUL`. Other `*`: `RT_MUL16` with left in D, right in X (a pushed right operand is one `PULX`). `/` and `MOD`: `RT_DIV16`, X = left, D = right (`gen_x_d`); quotient D, remainder X (`x_to_d` for MOD).
- **Flags:** `save_flags()` after `+ - PLUS MINUS SCL SCR DEC`: `ROL RT_CC`, or `TPA`/`STAA RT_CC` for BYTE when `sema_half` (H bit 5, C bit 0 in the 6801's CC); `RT_RES` stores. `load_carry()` is `LSR RT_CC`. The 6801's `TST` clears C, so SCL/SCR loops count with `INC`/`DEC` (which keep C); `LDAB` keeps C (ZERO, SIGN use `LDAB #0`/`SBCB #0`); DEC sets C and H with `TPA`...`TAP` keeping I, then `TBA`/`DAA`/`TAB`.
- STACKPTR is the 6801's S as `STS`/`LDS` see it (one below the last byte pushed): read `TSX`/`DEX`/D = X, set X = D/`INX`/`TXS`.
- MOVE: count, source, destination evaluated in that order; `STD RT_CDST` (imported under `.BSS` via `bss_imports`), `PULX` source, pull count, `LBSR RT_COPY`. TIME: B, `RT_TIME`. MEMORY: `__end` (imported under `.DATA`).
- **Internal calls:** if no argument contains a call, each argument is stored straight into the callee's static parameter slot; otherwise all are pushed first (declared widths) and pulled into the slots in reverse. Then `LBSR P_name`. A procedure ends with `gen_epilogue()` (`RTS`, after dropping a REENTRANT frame) unless its last statement is a RETURN. A REENTRANT callee gets its arguments pushed in declared widths, then `LBSR`, `stack_up(arg_size)`.
- **EXTERNAL calls (the hook ABI):** each argument pushed as a word (`PSHB`/`PSHA`), the last also in D, `LBSR NAME` (imported: `JSR`), then one `PULX` per argument (keeps the result in D).
- **PUBLIC procedures:** `emit_public_entry()` writes, after the procedure, an entry labeled with the bare name that accepts that ABI: `TSX`, arg i of n at `2+2*(n-1-i),X` (`+1` for a BYTE) into the parameter slots, `LBRA P_X`; for a REENTRANT procedure each is pushed again in its declared width instead (X stays put), then `LBSR P_X`, `stack_up(arg_size)`, `RTS`. Sema: outer level only, not with EXTERNAL, not a name as01 reserves (`as01_reserved()`: `A B D X` and as01's instructions/directives a PL/M name can spell); `sema_public_procs`.
- **DO CASE:** a table of absolute addresses (`FDB Lk`, relocated by ld01): BYTE selector `CMPB #n`/`LBHS`, `LDX #tab`/`ABX`/`ABX`; ADDRESS selector `SUBD #n`/`LBHS`/`ASLD`/`ADDD #tab+2n`/X = D; then `LDX 0,X`/`JMP 0,X`.
- **Iterative DO** follows the PL/M-80 manual's rules exactly (limit and step re-evaluated, exit on wrap-around: `LBCC` after the `STAB`/`STD`, which keep C), and the fuzz model in `exprgen.c` mirrors them. Change both together.
- **REENTRANT (design A, no frame pointer):** parameters and locals are `Symbol.storage == ST_FRAME` (`in_frame()`: not BASED), offsets from S + 1 between statements (sema's `layout_frame()`: locals 0.. in declaration order, return address, arguments last-to-first), emitted as `Vn_X EQU off` by `emit_frame()`; `frame_offset()` resolves aliases. Prologue `stack_down(frame_size)` (`PSHX`/`DES` up to 16 bytes, else `TSX`/D=X/`SUBD`/X=D/`TXS`), epilogue `stack_up(frame_size)` (keeps D; `PULX`/`INS` up to 16, else D saved and restored around a computed S) then `RTS`. **Every variable access goes through `var_op()`** (static: `op V_X+off`; frame: `frame_x()` then `op xop(0)`), or `opnd_begin(o, w)` for a right operand, `gen_elem_x()` (sets `xop`), `gen_addr()`, `gen_elem_addr()`: never `var_ref()` of a variable that may be in a frame. `frame_x(v, off, span, keep)`: `TSX` and `xop(k)` = `Vn_X+off+depth+k,X` if that plus `span` is ≤ 255; else X computed (`TSX`, D=X, `ADDD #Vn_X+off+depth`, X=D), saving D with `KEEP_D` and CC too with `KEEP_CC` (the iterative DO's store before `LBCC`). Code that holds X across a simple operand must cope (`gen_x_d` pushes the left operand). EXTERNAL calls from frame code need nothing extra (their pushes are counted in `depth`).
- **INTERRUPT:** `RT_INTn` (`emit_interrupt_entries()`, after the procedures): the 6801 stacks all registers, so it only pushes `RT_CC` (if `sema_carry||sema_half`), `RT_RES` (`sema_result`) and, if `may_copy(p)` (a MOVE, or any EXTERNAL call, reachable through `callees`), `RT_CDST`/`RT_CSRC`/`RT_CEND` (`bss_imports`; `copy.o` exports them), then `LBSR P_X`, pulls them back, `RTI`. `PLM_MAIN` calls `PLM_SETINT` (`LDX #RT_INTn`, `LDAB #n`) for each. A CALL of an interrupt procedure is followed by `CLI`; `HALT` gets `CLI` first when the module has INTERRUPT procedures (`has_interrupts()`).
- **`--vectors`:** `LOC 15` + eight `FDB`s ($FFF0 SCI, TOF, OCF, ICF, IRQ, SWI, NMI, reset): `RT_INTn` or 0, `RT_START` (imported) for reset; main module only (`fatal`). `runtime/vectors.ld` (ld01's default script from `ld01 -P` with `OUTPUT_FORMAT(srec)` and LOC15 in `.vectors 0xFFF0`) places it; `-T` still moves `.text`.
- **Modules and imports:** every output is an object. `sema_main` (the outer block has statements) makes it the main module, which exports `PLM_MAIN`; only it may have INTERRUPT procedures, `--vectors` or INITIAL AT a number. PUBLIC procedures and labels are `EXPORT`ed. Anything another module defines must be `IMPORT`ed under the location counter that defines it: runtime/hook routines with `call_rt()` (or `need()`), EXTERNAL procedures and labels through `ext()` (all `.TEXT`), `RT_CDST` (and the interrupt entries' `RT_CSRC`, `RT_CEND`) in `bss_imports` (`.BSS`), `__end` under `.DATA`. The suites assemble without `as01 -u`, so a missing one fails. Flags (`RT_CC`/`RT_RES`) are per module.

**GOTO:** within a procedure (or main) a GOTO is just `LBRA`, because statements leave the stack balanced. A GOTO out of a procedure (`Stmt.goto_out`, also from a REENTRANT procedure or an interrupt handler) must `LDS RT_MAINS`, which `PLM_MAIN` saves at entry (`STS`) when `sema_goto_out` is set; that discards frames and interrupt state too. Keep that invariant (the `depth` check enforces it).

**INITIAL/DATA:** `FCB`/`FDB` (INITIAL among the variables in `.DATA`, DATA among the code); INITIAL AT a number is a template that the `PLM_MAIN` prologue copies there (`needs_template()`: `LDD #M_X`/`STD RT_CDST`/`LDX #tpl`/`LDD #n`/`RT_COPY`), with addresses stored at run time. Emit constant lists after everything that might register one.

**AT:** an AT variable is an `EQU` (`at_text()`): `M_X EQU $nnnn` for a number, or the target's label plus offset for an alias, which inherits the target's `absolute`/`in_code`. The EQUs come after all variables' storage (no EQU may refer forward). INITIAL AT an alias is written into the storage it lands in (`build_images()`/`emit_image()`, no `ORG`: as01 has it only with `-b`). These codegen checks (and `--vectors` outside the main module) are the only errors after sema; `error_at()`/`fatal()` remove the output file (`output_path`).

**Variables:** all in `.DATA`, in declaration order (one section: an alias may span several), `RMB` included, so they're in the image and start as 0; ld01's `.BSS` is NOLOAD and not cleared, so never put PL/M variables there without deciding what they then start as.

**Names in the output.** PL/M identifiers contain no `_`, so these prefixes never collide with user names:

| Name | Meaning |
|---|---|
| `V_X` | global variable |
| `Vn_X` | variable local to procedure scope n |
| `M_X` / `Mn_X` | variable AT a fixed address (`Symbol.absolute`) |
| `P_X` | procedure |
| `G_X` / `Gn_X` | statement label |
| `Lnnn` | compiler label |
| `RT_*` | runtime routine |
| `PLM_*` | hook entry point |
| exact name | EXTERNAL procedure (not a name as01 reserves) |

**Layout of the generated .s file** (as01):
1. `.TEXT`, `EXPORT PLM_MAIN` (main module) and the PUBLIC names (no `SETDP`: direct addressing is always page zero, and as01 picks it for known `$00xx` addresses)
2. `PLM_MAIN` (INITIAL templates, then `PLM_SETINT` calls), the procedures (a REENTRANT one after its frame `EQU`s), PUBLIC entries, PUBLIC label `EQU`s, interrupt entries `RT_INTn`, DATA and INITIAL templates
3. `.DATA`: `RT_MAINS`/`RT_CC`/`RT_RES`, every variable in declaration order, then the AT aliases' `EQU`s; `IMPORT __end` if MEMORY is used
4. `.TEXT`: the constant lists; with `--vectors`, `LOC 15` and the table, then `.TEXT`
5. the `.TEXT` `IMPORT`s, then `.BSS` and its `IMPORT`s (`RT_CDST`, `RT_CSRC`, `RT_CEND`), `END` (no entry: crtplm.o's `ENTRY RT_START` gives it)

Keep the PL/M-80 reserved words of unimplemented features reserved in the lexer.

## as01 and ld01 pitfalls

- ld01's `.BSS` (counter 4) is a real `NOLOAD` section after the data: not in the file and not zeroed (ld09 wrote it as zeros). Initialized data under `.BSS` is a link error.
- ld01 warns when a symbol is imported under another location counter than its definition; the suites treat that as a failure.
- ld01 reads all objects and libraries before resolving, so library order doesn't matter; `-T` takes C numbers or `$hex` (`-T0x0100`).
- as01: `ENTRY` is a directive; `ORG` only with `-b`; labels can't be `A`, `B`, `D`, `X`; it warns `short branch would do` for a `JSR`/`JMP` a `BSR`/`BRA` reaches (`LBSR`/`LBRA`/`LBcc` choose themselves, 2.3.0 or later); an `EQU` can't use an imported symbol.
