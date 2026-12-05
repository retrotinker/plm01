# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

plm01 is a Linux compiler (`plmc01`, written in C11) for PL/M-80 (a "tiny core" subset that is in fact most of it) for the Motorola MC6801/6803 and Hitachi HD6301/6303. It is a fork of plm09 (the 6809 compiler, local clone `~/claude/plm09`, https://github.com/retrotinker/plm09), made from plm09 0.7.0-3 (commit `c0b93fad8905`) with its history; don't change plm09 from here. plm01 has no GitHub repository yet: work locally (no remote, no tags, no releases) unless the maintainer says otherwise.

**Status: milestones M1 (the skeleton) and M2 (the runtime) are done** (version 0.2.0). The front end (lexer, parser, sema, symtab, util) is plm09's and complete. `runtime/` is the 6801's (as01 source: crt0, mul16, div16, copy, time, parity; hooks `sim` and `example`), built by `make`, installed, and tested by the rt suite in sim6801; only `runtime/vectors.ld` is still plm09's (ld09), unused until M4. The code generator is still plm09's and emits **6809** assembly for bcc09's as09. The milestones (docs/DESIGN.md has the table; keep it current):
- M3: expressions and statements with codegen "A" (hardware stack, compile-time stack-depth tracking, `TSX`-based access) → the run suite (non-REENTRANT) and fuzz
- M4: procedures, REENTRANT frames, multi-module (obj suite), interrupts with the 6801's vector table and `--vectors`
- M5: MC-10 (16K RAM pack) and Alice targets: ROM vectors, `.c10` cassettes via objcopy01, a stand-in ROM in sim6801, XRoar screen tests
- M6: a 6303 code generation option (XGDX etc.); M7: Psion Organiser II; M8: Epson HX-20; later: codegen "B" (a temporary pool)

The 6801: A, B, D, X, S only (no Y, U or DP register; direct addressing is page zero); indexed only `n,X` with n 0–255; no `,S` addressing (`TSX` gives X = S+1), no `CMPD`, no `SEX`; `PSHX`/`PULX`, `ABX`, `MUL`, `LDD`/`STD`/`ADDD`/`SUBD`/`LSRD`/`ASLD`. The HD6301 adds `XGDX`, `AIM`/`OIM`/`EIM`/`TIM`, `SLP`.

Tools from M2 on: mc6801-tools 2.3.0 or later (local clone `~/claude/mc6801-tools`, read its CLAUDE.md): as01 (`-c 6301` for HD6301 instructions; `LBRA`/`LBSR`/`LBcc` relaxed to short branches when in reach), ld01, ar01, objcopy01. Simulator: sim6801 1.0.0 or later (local clone `~/claude/sim6801`, read its CLAUDE.md): `--io BASE` gives sim6809's I/O block and exit statuses, so plm09's run tests and expected outputs carry over. A change there that plm01 needs is made, released and packaged in that project first.

Removed from plm09 at M1 (don't bring back): `--os9`, `--memory`, the OS-9 position-independent mode (`pic`, `sema_pic`), `runtime/crt0os9.s`, `runtime/os9`, the coco, flex, simon6809, kswichit and searle6809 targets, the suites coco, xroar, os9, nitros9, flex, dragonflex, simon6809, kswichit, searle6809, and `tools/coco_screen.py`/`flexdisk.py`.

Requirements: gcc (or clang), make, mc6801-tools 2.3.0 or later (`make` builds the runtime with as01/ar01; the rt suite links with ld01/objcopy01), sim6801 1.0.0 or later (rt suite), python3 and groff; found on PATH or given as `AS01=`, `AR01=`, `LD01=`, `OBJCOPY01=`, `SIM6801=` (e.g. `PATH=~/claude/sim6801/build:$PATH`). `make docs` needs pandoc and xelatex.

## Commands

- `make` builds `build/plmc01` with `-std=c11 -Wall -Wextra -Werror`, and the runtime libraries in place (`runtime/crtplm.o`, `runtime/libplm.a` from `RT_MODULES`, `runtime/TARGET/libhooks.a` for `HOOK_TARGETS` = sim) with as01/ar01. Warnings are errors (`WERROR ?= -Werror`; `CFLAGS`/`LDFLAGS` are only `-O2 -g`/empty, so rpmbuild's flags can replace them without losing the warnings).
- `make install` copies `plmc01` to `$(DESTDIR)$(BINDIR)` (`BINDIR ?= $(PREFIX)/bin`, `PREFIX ?= /usr/local`), `docs/man/plmc01.1` to `$(DESTDIR)$(MANDIR)/man1` (`MANDIR ?= $(PREFIX)/share/man`), and the runtime (sources, `crtplm.o`, `libplm.a`, `sim/`, `example/`; not `vectors.ld`) to `$(DESTDIR)$(DATADIR)/plm01/runtime` (`DATADIR ?= $(PREFIX)/share`). Test it with `DESTDIR=/tmp/...`, never into system paths.
- `make rpm` / `make srpm` build `plm01.spec` from `git archive v$(VERSION)` (HEAD until the version is tagged, so commit first) into `build/rpm`; check with `rpmlint -r plm01.rpmlintrc build/rpm/RPMS/*/*.rpm build/rpm/SRPMS/*.rpm plm01.spec` (0 errors, 0 warnings; the rpmlintrc filters rpmlint's complaints about the 6801 libraries in `/usr/share/plm01`, and rpmlint reports an unused filter as an error). `VERSION` in the Makefile (`PLM01_VERSION`, printed by `--version`) must match the spec's `Version`; bump both and add a `%changelog` entry together. The spec `BuildRequires: mc6801-tools >= 2.3.0, sim6801 >= 1.0.0` and the TeX packages, `Requires: mc6801-tools >= 2.3.0`, builds plmc01 and the runtime, runs `make test` in `%check`, installs the runtime in `%{_datadir}/plm01/runtime`, and rebuilds the PDF from the patched Markdown into the noarch `plm01-doc`. A mock build needs the mc6801-tools 2.3.0 and sim6801 RPMs through `mock --addrepo` (a local repo made with `createrepo_c`).
- The RPM's docs say `-L/usr/share/plm01/runtime ...`: `make rpm` generates `SOURCES/plm01-$(VERSION)-datadir.patch` with `tools/rpmdocs.py`, which rewrites every `-I runtime`, `-Lruntime`, `-Sruntime/...` and `runtime/...` path in the files listed in `RPMDOCS` (Makefile: README.md, docs/plmc01.md, docs/man/plmc01.1) and swaps each `<!-- source-paths -->` block (`.\" source-paths` in man pages) for the `installed-paths` comment block before it, with `@RUNTIME@` filled in. It fails if a listed file doesn't change, so add a file to `RPMDOCS` only if it has runtime paths, and wrap any sentence that is only true in the source tree in such a block. Don't write `runtime/...` paths to files that aren't installed (such as `vectors.ld`).
- `make test` runs the suites that can pass at M2: rt, man, lex, parse, err. A single suite: `make <suite>-test`. `make run-test`, `obj-test`, `fuzz-test` and `make run F=...` report "not yet" until M3 (run, fuzz, run F=) and M4 (obj).
- `make clean` removes `build/` and the runtime's objects and libraries.
- GitHub Actions CI (`.github/workflows/ci.yml`) runs `make test` with gcc and clang in a `fedora:44` container (make, the compiler, python3, groff-base, diffutils), with mc6801-tools (`as`, `ar`, `ld` directories) and sim6801 built from their masters and put on PATH. Changing workflow files needs the gh token's `workflow` scope.
- `make docs` rebuilds `docs/plmc01.pdf` from its Markdown source with pandoc + xelatex (`docs/tex/footnotehyper.sty` stands in for a package this TeX installation lacks). See the documentation rule below.

The suites are run by `tests/run_tests.sh <suite>`. On a mismatch it prints a diff and leaves `*.diff` files and every intermediate (`.o`, `.lst`, `.aout`, `.s19`, stdout, stderr) in `build/tests/`. There is no single-test switch. man, lex, parse and err need only plmc01, python3 and groff; rt (and run, obj, fuzz, whose code is otherwise plm09's and dispatched to `not_yet` until M3/M4) look up as01, ld01, objcopy01 and sim6801 lazily in `need_tools()`. To repeat an rt test by hand (harness tests; a test exporting `PLM_MAIN` links `-Cplm X.o -lhooks -lplm` instead of the harness):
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
- **rt:** `tests/rt/X.s` + `X.out`: the runtime libraries called from 6801 assembly, assembled by as01 and linked by ld01 at $0100 (any as01 or ld01 message, a warning included, fails): with `-Cplm ... -lhooks -lplm` if X exports `PLM_MAIN`, otherwise with `tests/rt/harness.s` (sim6801's `harness.inc` made an ld01 module: `TBEGIN`/`TEND`, `JSR CHKA` + `FCB`, `JSR CHKD` + `FDB`, `JMP DONE`) and `-lplm -lhooks`; run in `sim6801 --io 0xFF00`. The expected output is stdout followed by a last line `rc=N`. Then `runtime/example/hooks.s` must assemble and link (with `rt-hooks.o`) in place of `-lhooks`. Import a symbol under the location counter that defines it (`RT_ENTRYS`, `RT_CDST` under `.BSS`), or ld01 warns. Use `LBSR`/`LBRA` (or `BSR`) within a module: as01 warns `short branch would do` on a `JSR`/`JMP` in reach.
- Kept for M3–M4 (plm09's conventions, to be carried over): **run** `tests/run/X.plm` + `.out` (+ `.rc`, `.in`; `/* PLMCARGS: ... */` first line, `/* LDARGS: ... */` in the first two), **obj** `tests/obj/NAME/` (`main.plm` + other modules + `main.out`), **fuzz** `tests/gen/exprgen.c SEED out.plm out.expected` (random expression programs, half inside a REENTRANT procedure, with its own C model of the typing rules; if you change a typing rule, change it in both `src/sema.c` and `exprgen.c`).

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
- **Built-ins:** all PL/M-80 built-in procedures other than LENGTH/LAST/SIZE, on undeclared names, become `E_BUILTIN` (`builtin`, `lhs` = argument, `rhs` = count; MOVE keeps `args`) in `check_value_builtin()` (table `builtins[]`; TIME and MOVE only as `CALL`), compiled by `gen_builtin()`; `exprgen.c` models most of them. The predeclared variables MEMORY and STACKPTR are symbols (`Symbol.predef`) in a scope with id -1 around the program's, so declarations hide them: MEMORY is the linker's end of the data (`__end`, ld09's name in plm09's code generator), and a read of STACKPTR becomes `BI_STACKPTR`. Hooks give `RT_CYCLES100` (TIME). INPUT and OUTPUT (8080 port I/O) are deliberately not provided: `lookup()` reports an undeclared one as "not supported" (use a BYTE variable AT the device), and they are ordinary declarable names.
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
- `RT_COPY`: source X, count D (0 copies nothing), destination in the `.BSS` word `RT_CDST` (store it first; import it under `.BSS`); returns X = source + count, `RT_CDST` = destination + count. Uses fixed words (`RT_CSRC`, `RT_CEND`): not reentrant.
- `RT_TIME`: B × 100 µs; a pass is 6 × `RT_TIMEK` + 10 cycles (MC6801 counts), `RT_TIMEK = (RT_CYCLES100-7)/6` defined by the hooks (as01 can't compute with an import); exact at 1 MHz (100 cycles). The HD6303's counts differ (4K + 8): M6.
- `RT_PARITY`: B → $FF (even) or 0; X kept.
- Hooks export `RT_STACKTOP`, `RT_CYCLES100`, `RT_TIMEK`, `PLM_EXIT`, `PLM_HALT`, `PLM_SETINT`, `PUTCH`, `PUTDEC`, `GETCH`, `EXIT`. ABI: arguments pushed as words (`PSHB`, `PSHA`), left to right, last also in D, caller pops; after `TSX` the return address is at 0,X and the last argument at 2,X; hooks may change A, B, X, CC. sim: I/O at $FF00 (`sim6801 --io 0xFF00`), `RT_STACKTOP` $FF00, `RT_CYCLES100` 100 (1 MHz), `PLM_SETINT` 0 → $FFF8 (IRQ), 2 → $FFFC (NMI), 1 (plm09's FIRQ) and others ignored until M4 renumbers INTERRUPT. example: the on-chip SCI ($10–$13), set up on first use unless already enabled, `RT_CYCLES100` 123 (1.2288 MHz).

### plm09's 6809 code generator (`src/codegen.c`, until M3/M4)

Everything below describes the code generator as plm09 left it; it still runs at M1, and the 6801 rewrite keeps its structure (one `gen_*` per construct, the evaluation order the fuzz model mirrors, the output names and file layout) while replacing the emit layer.

**Code generation conventions:**
- BYTE values live in B and ADDRESS values in D.
- A binary operator evaluates its right operand, pushes it, evaluates the left, then combines with `op ,S+` or `op ,S++`.
- Statement control flow uses long branches. Comparisons use unsigned branches only (BLO/BHS/BHI/BLS).
- A BYTE result is widened with `CLRA` only where a 16-bit value is needed (`gen_as`).
- Relational results are produced as values with a short branch. IF and WHILE conditions skip that and branch straight on the compare (`gen_cond_false`).
- BYTE*BYTE uses `MUL` inline. Everything else calls `RT_MUL16` or `RT_DIV16` (`runtime/mul16.s`, `div16.s`), with X = left and D = right; DIV16 returns the quotient in D and the remainder in X.
- **Internal calls:** if no argument contains a call, each argument is stored straight into the callee's static parameter slot. Otherwise all arguments are pushed first and then popped into the slots, so that `F(1,F(2,3))` works. Then `JSR P_name`.
- **EXTERNAL calls (the hook ABI):** each argument is pushed as a 16-bit word, the last one is also left in D, then `JSR NAME` and `LEAS 2n,S`.
- **PUBLIC procedures:** `emit_public_entry()` writes, after the procedure, an entry labeled with the bare name that accepts that ABI (words on the stack, arg i of n at `2+2*(n-1-i),S`): it stores them in the static parameter slots and `JMP P_X`, or for REENTRANT re-pushes them in declared widths, calls and pops. Sema: outer level only, not with EXTERNAL, not a register name; `sema_public_procs`.
- **Modules and imports:** every output is an object. `sema_main` (the outer block has statements) makes it the main module, which exports `PLM_MAIN`; only it may have INTERRUPT procedures, `--vectors` or INITIAL AT a number. PUBLIC procedures and labels are `EXPORT`ed. Anything another module defines must be `IMPORT`ed: call runtime/hook routines with `call_rt()` (or `need()` the name), and take an EXTERNAL procedure's or label's name through `ext()`; codegen lists the collected names at the end, and the suites assemble without `as09 -u`, so a missing one fails. MEMORY is ld09's `__end` (imported in `.DATA`; an `EQU` can't name an import). Flags (`RT_CC`/`RT_RES`) are per module.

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
| exact name | EXTERNAL procedure |

**Layout of the generated .s file** (as09):
1. `.TEXT`, `SETDP 0`, `EXPORT PLM_MAIN` (main module) and the PUBLIC names
2. `PLM_MAIN`, the procedures, PUBLIC and interrupt entries, DATA and INITIAL templates
3. `.DATA`: `RT_MAINS`/`RT_CC`/`RT_RES`, every variable in declaration order (one section: an alias may span several), then the AT aliases' `EQU`s; `IMPORT __end` if MEMORY is used
4. `.TEXT`: the constant lists, and with `--vectors` the table $FFF0–$FFFF in `LOC 15` (placed by `runtime/vectors.ld`)
5. the `IMPORT`s, `END` (no entry: crtplm.o's `ENTRY RT_START` gives it)

**GOTO in codegen:** within a procedure (or main) a GOTO is just `LBRA`, because statements leave the stack balanced. A GOTO out of a procedure (`Stmt.goto_out`) must `LDS RT_MAINS`, which `PLM_MAIN` saves at entry when `sema_goto_out` is set. Keep that invariant if you add anything that leaves data on the stack across statements.

**BASED and `.` in codegen:**
- BASED variables are never `fixed_location()`. They are reached through `based_location()` / `gen_base_x()`, which loads X with the base's value, or through `gen_elem_offset()`.
- `gen_addr()` handles every form of the dot operator.

**INITIAL/DATA in codegen:** as09 output has `FCB`/`FDB` (INITIAL among the variables in `.DATA`, DATA among the code); INITIAL AT a number is a template that the `PLM_MAIN` prologue copies there (`needs_template()`, `RT_COPY`), with addresses stored at run time. Emit constant lists after everything that might register one.

**AT in codegen:** an AT variable is an `EQU` (`at_text()`): `M_X EQU $nnnn` for a number, or the target's label plus offset for an alias, which inherits the target's `absolute`/`in_code`. The EQUs come after all variables' storage (no EQU may refer forward: as09 can't). INITIAL AT an alias is written into the storage it lands in (`build_images()`/`emit_image()`, no `ORG`). These codegen checks (and `--vectors` outside the main module) are the only errors after sema; `error_at()`/`fatal()` remove the output file (`output_path`).

**Structures in codegen:** every reference (`E_NAME`, `E_INDEX`, `E_MEMBER`) goes through `const_offset()` → `fixed_location`/`based_location`, or through `gen_elem_offset()` (computed offset in D, base in X after any `RT_MUL16`). Element sizes come from the symbol (`elem_size`), not from the expression's type.

**Arrays in codegen:**
- Use `fixed_location()` for variables and constant-subscript elements; it gives a byte offset for `var_ref()`.
- Computed subscripts go through `gen_elem_offset()`, which leaves the offset in D and the base in X.
- A store pushes the value first.

**Iterative DO / DO CASE:** these follow the PL/M-80 manual's rules exactly (limit and step re-evaluated, exit on wrap-around), and the fuzz model in `exprgen.c` mirrors them. Change both together. DO CASE tables hold offsets (`FDB Lk-Ltab`), so they stay position-independent.

**REENTRANT in codegen:** a REENTRANT procedure's parameters and variables are `Symbol.storage == ST_FRAME` (still in `sema_vars`, with `owner` = the procedure, skipped by `emit_variables`). `layout_frame()` in sema gives offsets from Y; `emit_frame()` emits them as `EQU`s before the procedure, and `var_ref()` adds `,Y`. Y must survive everything a REENTRANT procedure calls: EXTERNAL calls are wrapped in `PSHS Y`/`PULS Y` whenever `sema_reentrant`, and nothing else may use Y (only the INITIAL AT prologue does, before any procedure runs). Callers push arguments in their declared widths and pop them with `LEAS`.

**INTERRUPT in codegen:** `sema_interrupt[n]` (0 IRQ, 1 FIRQ, 2 NMI). `PLM_MAIN` calls the hook `PLM_SETINT` (B = n, X = `RT_INTn`) for each; `RT_INTn` (after the procedures) sets DP=0, calls the procedure and does `RTI`, saving the registers itself for FIRQ. A CALL of an interrupt procedure is followed by `ANDCC #$AF`. Hooks for new targets need `PLM_SETINT` only if programs use INTERRUPT.

Keep the PL/M-80 reserved words of unimplemented features reserved in the lexer.

## as01 and ld01 pitfalls

- ld01's `.BSS` (counter 4) is a real `NOLOAD` section after the data: not in the file and not zeroed (ld09 wrote it as zeros). Initialized data under `.BSS` is a link error.
- ld01 warns when a symbol is imported under another location counter than its definition; the suites treat that as a failure.
- ld01 reads all objects and libraries before resolving, so library order doesn't matter; `-T` takes C numbers or `$hex` (`-T0x0100`).
- as01: `ENTRY` is a directive; `ORG` only with `-b`; labels can't be `A`, `B`, `D`, `X`; it warns `short branch would do` for a `JSR`/`JMP` a `BSR`/`BRA` reaches (`LBSR`/`LBRA`/`LBcc` choose themselves, 2.3.0 or later); an `EQU` can't use an imported symbol.
