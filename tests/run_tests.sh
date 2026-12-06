#!/usr/bin/env bash
# plm01 test runner.
#   run_tests.sh rt|man|lex|parse|err|run|obj|mc10   run one suite
#   run_tests.sh run6303|obj6303|fuzz6303 [N]  run, obj or fuzz with
#                       plmc01 --cpu 6303, in sim6801 -c 6303
#   run_tests.sh xroar-mc10|xroar-alice      the mc10 programs under XRoar
#   run_tests.sh psion                      the Psion hooks and plmob3 in sim6801
#   run_tests.sh mame-psionxp               the psion programs under MAME
#   run_tests.sh hx20                       the HX-20 hooks and plmhx20 in sim6801
#   run_tests.sh hex20                      the HX-20 programs under hex20
#   run_tests.sh fuzz [N]                   N random programs (default 200)
#   run_tests.sh one FILE.plm               compile, run, print the output
# man, lex, parse and err need only plmc01, python3 and groff.  rt, run,
# obj, mc10, psion, fuzz and one assemble with mc6801-tools' as01, link
# with ld01 and objcopy01 and run in sim6801 (--io 0xFF00): need_tools()
# looks them up (on PATH, or AS01=, LD01=, OBJCOPY01=, SIM6801=) only when
# such a suite runs.  xroar-mc10 and xroar-alice also need XRoar and the
# machine's ROM ($MC10_ROM, $ALICE_ROM), and mame-psionxp MAME and the
# Psion Organiser II XP's ROM set ($PSION_ROMS), and hex20 the hex20
# emulator ($HEX20) and the HX-20's ROMs ($HX20_ROMS); they skip
# themselves without.
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BUILD=$ROOT/build
PLMC=$BUILD/plmc01
OUT=$BUILD/tests

# the assembler, linker and simulator, for the suites that run programs:
# mc6801-tools 2.3.0 or later and sim6801 1.0.0 or later
need_tools() {
    local mct=https://github.com/retrotinker/mc6801-tools
    SIM=$(command -v "${SIM6801:-sim6801}") || { echo "${SIM6801:-sim6801} not found (https://github.com/retrotinker/sim6801)" >&2; exit 2; }
    AS01=$(command -v "${AS01:-as01}") || { echo "${AS01:-as01} not found ($mct)" >&2; exit 2; }
    LD01=$(command -v "${LD01:-ld01}") || { echo "${LD01:-ld01} not found ($mct)" >&2; exit 2; }
    OBJCOPY01=$(command -v "${OBJCOPY01:-objcopy01}") || { echo "${OBJCOPY01:-objcopy01} not found ($mct)" >&2; exit 2; }
    SIMIO=(--io 0xFF00 "${SIMCPU[@]}")
}

pass=0
fail=0
mkdir -p "$OUT"

# The processor: by default the MC6801, and compile_plm fails on any
# HD6301 instruction in plmc01's output; the run6303, obj6303 and
# fuzz6303 suites set it to the HD6303 (cpu_6303): plmc01 --cpu 6303, and
# sim6801 -c 6303 (SIMCPU, part of SIMIO).  SUITE names the suite in test names and
# build/tests files.
CPUARGS=()
SIMCPU=()
HD6301_OPS='^[[:space:]]+(CPU|XGDX|SLP|AIM|OIM|EIM|TIM)([[:space:]]|$)'
cpu_6303() {
    CPUARGS=(--cpu 6303)
    SIMCPU=(-c 6303)
}

ok()  { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL $1: $2"; }

# compile $1 (a .plm file; more plmc01 options after $2) to $2.s and
# assemble it to the object $2.o, with the listing $2.lst.  Any as01
# output (a warning) fails.
compile_plm() {
    local src=$1 base=$2
    shift 2
    "$PLMC" "$@" "${CPUARGS[@]}" -o "$base.s" "$src" 2>"$base.plmc01.err" ||
        { cat "$base.plmc01.err"; return 1; }
    if [ ${#CPUARGS[@]} -eq 0 ] && grep -qE "$HD6301_OPS" "$base.s"; then
        echo "an HD6301 instruction in MC6801 output:"; grep -nE "$HD6301_OPS" "$base.s" | head -5
        return 1
    fi
    "$AS01" -o "$base.o" -l "$base.lst" "$base.s" >"$base.as.err" 2>&1 && [ ! -s "$base.as.err" ] ||
        { cat "$base.as.err"; return 1; }
}

# link objects into $1 with crtplm.o, the runtime and runtime/$2's hooks,
# at address $3 (hex); then come the objects and other ld01 options.
# Any ld01 output (a warning) fails.
link_prog() {
    local out=$1 target=$2 addr=$3
    shift 3
    "$LD01" -T"0x$addr" -L"$ROOT/runtime" -L"$ROOT/runtime/$target" -o "$out" -Cplm "$@" \
        -lhooks -lplm >"$out.err" 2>&1 && [ ! -s "$out.err" ] || { cat "$out.err"; return 1; }
}

# an executable from ld01 ($1) as another format ($2: srec) in $3
convert() {
    "$OBJCOPY01" -O "$2" "$1" "$3" 2>"$3.err" || { cat "$3.err"; return 1; }
}

# compare actual file $2 with expected $3; name $1
check_diff() {
    if diff -u "$3" "$2" >"$2.diff" 2>&1; then
        return 0
    fi
    bad "$1" "output differs (see $2.diff)"
    head -20 "$2.diff"
    return 1
}

# runtime test: tests/rt/X.s, assembled by as01 and linked by ld01 at $0100
# with the runtime libraries: with crtplm.o and the sim hooks if it
# exports PLM_MAIN (as a compiled program would), otherwise with the check
# harness (tests/rt/harness.s).  It is run in sim6801 --io 0xFF00, and its
# stdout plus "rc=N" compared with X.out.  Any as01 or ld01 message (a
# warning) fails.  Then runtime/example/hooks.s (the template for real
# hardware, which sim6801 can't run) must assemble and link in place of
# -lhooks, with the hooks test.
suite_rt() {
    local f name base objs
    need_tools
    "$AS01" -o "$OUT/rt-harness.o" "$ROOT/tests/rt/harness.s" >"$OUT/rt-harness.err" 2>&1 &&
        [ ! -s "$OUT/rt-harness.err" ] ||
        { bad rt/harness "as01 failed"; cat "$OUT/rt-harness.err"; return; }
    for f in "$ROOT"/tests/rt/*.s; do
        [ -e "$f" ] || continue
        name=rt/$(basename "$f" .s)
        [ "$name" = rt/harness ] && continue
        base=$OUT/rt-$(basename "$f" .s)
        if ! "$AS01" -o "$base.o" -l "$base.lst" "$f" >"$base.err" 2>&1 || [ -s "$base.err" ]; then
            bad "$name" "as01 failed"; cat "$base.err"; continue
        fi
        if grep -qE '^[[:space:]]+EXPORT[[:space:]].*PLM_MAIN' "$f"; then
            objs=(-Cplm "$base.o" -lhooks -lplm)
        else
            objs=("$OUT/rt-harness.o" "$base.o" -lplm -lhooks)
        fi
        if ! "$LD01" -T0x0100 -L"$ROOT/runtime" -L"$ROOT/runtime/sim" -o "$base.aout" "${objs[@]}" \
                >"$base.err" 2>&1 ||
            ! "$OBJCOPY01" -O srec "$base.aout" "$base.s19" >>"$base.err" 2>&1; then
            bad "$name" "link failed"; cat "$base.err"; continue
        fi
        # ld01's warnings (such as a symbol imported under another location
        # counter than the one that defines it)
        if [ -s "$base.err" ]; then
            bad "$name" "link warnings"; cat "$base.err"; continue
        fi
        "$SIM" "${SIMIO[@]}" "$base.s19" </dev/null >"$base.stdout" 2>"$base.stderr"
        echo "rc=$?" >>"$base.stdout"
        check_diff "$name" "$base.stdout" "${f%.s}.out" && ok
        # and on the HD6303, which runs 6801 code in other cycle counts
        # (RT_TIME's loop must take the same on both)
        "$SIM" -c 6303 "${SIMIO[@]}" "$base.s19" </dev/null >"$base.6303.stdout" 2>"$base.6303.stderr"
        echo "rc=$?" >>"$base.6303.stdout"
        check_diff "$name (HD6303)" "$base.6303.stdout" "${f%.s}.out" && ok
    done
    if [ -e "$OUT/rt-hooks.o" ]; then
        if "$AS01" -o "$OUT/rt-example.o" "$ROOT/runtime/example/hooks.s" \
                >"$OUT/rt-example.err" 2>&1 &&
           "$LD01" -T0x4000 -L"$ROOT/runtime" -o "$OUT/rt-example.aout" -Cplm "$OUT/rt-hooks.o" \
                "$OUT/rt-example.o" -lplm >>"$OUT/rt-example.err" 2>&1 &&
           [ ! -s "$OUT/rt-example.err" ]; then
            ok
        else
            bad rt/example-hooks "the runtime/example hooks don't assemble or link"
            cat "$OUT/rt-example.err"
        fi
    fi
}

suite_golden() {    # $1 = dir, $2 = plmc01 flag, $3 = expected extension
    local f name act
    for f in "$ROOT/tests/$1"/*.plm; do
        [ -e "$f" ] || continue
        name=$1/$(basename "$f" .plm)
        act=$OUT/$1-$(basename "$f" .plm).$3
        "$PLMC" "$2" "$f" >"$act" 2>&1
        check_diff "$name" "$act" "${f%.plm}.$3" && ok
    done
}

suite_err() {
    local f name act want args
    for f in "$ROOT"/tests/err/*.plm; do
        [ -e "$f" ] || continue
        name=err/$(basename "$f" .plm)
        act=$OUT/err-$(basename "$f" .plm).stderr
        args=$(sed -n '1s/^\/\* PLMCARGS: \(.*\) \*\/$/\1/p' "$f")
        # shellcheck disable=SC2086
        if "$PLMC" $args -o "$OUT/err.s" "$f" 2>"$act" >/dev/null; then
            bad "$name" "compiled without error"; continue
        fi
        want=$(head -1 "${f%.plm}.err")
        if grep -qF -- "$want" "$act"; then ok; else
            bad "$name" "expected '$want' in:"; cat "$act"
        fi
    done
}

# compile, assemble, link (at $0100) and run; stdout plus "rc=N" goes to
# $2.  A first line "/* PLMCARGS: ... */" in the source passes extra
# compiler options, a "/* LDARGS: ... */" line in the first two ld01
# options (such as -T0x2000), and a "/* SIMARGS: ... */" line in the first
# three sim6801 options (such as --rom 0xFFF0).  With --vectors,
# runtime/vectors.ld has the linker write the S-records itself.
build_and_run() {
    local base=${2%.stdout} args ldargs simargs
    args=$(sed -n '1s/^\/\* PLMCARGS: \(.*\) \*\/$/\1/p' "$1")
    ldargs=$(sed -n '1,2s/^\/\* LDARGS: \(.*\) \*\/$/\1/p' "$1")
    simargs=$(sed -n '1,3s/^\/\* SIMARGS: \(.*\) \*\/$/\1/p' "$1")
    # shellcheck disable=SC2086
    compile_plm "$1" "$base" $args || return 10
    if [[ " $args " == *" --vectors "* ]]; then
        # shellcheck disable=SC2086
        link_prog "$base.s19" sim 0100 $ldargs -S"$ROOT/runtime/vectors.ld" "$base.o" || return 11
    else
        # shellcheck disable=SC2086
        link_prog "$base.aout" sim 0100 $ldargs "$base.o" && convert "$base.aout" srec "$base.s19" ||
            return 11
    fi
    # shellcheck disable=SC2086
    "$SIM" "${SIMIO[@]}" $simargs "$base.s19" <"${3:-/dev/null}" >"$2" 2>"$base.sim.err"
    echo "rc=$?" >>"$2"
}

suite_run() {
    local f name act exp
    need_tools
    for f in "$ROOT"/tests/run/*.plm; do
        [ -e "$f" ] || continue
        [ ${#CPUARGS[@]} -gt 0 ] && grep -q 'NOT-6303:' "$f" && continue
        name=$SUITE/$(basename "$f" .plm)
        act=$OUT/$SUITE-$(basename "$f" .plm).stdout
        build_and_run "$f" "$act" "$( [ -e "${f%.plm}.in" ] && echo "${f%.plm}.in")" \
            || { bad "$name" "build failed"; continue; }
        if [ ${#CPUARGS[@]} -gt 0 ]; then       # the HD6301 forms it must use
            local op missing=
            for op in $(sed -n 's/^ *HD6301-USES: //p' "$f"); do
                grep -qP "^\t$op(\t|$)" "${act%.stdout}.s" || missing+=" $op"
            done
            [ -n "$missing" ] && { bad "$name" "no$missing in the code"; continue; }
        fi
        exp=$OUT/$SUITE-$(basename "$f" .plm).expected
        cat "${f%.plm}.out" >"$exp"
        echo "rc=$(cat "${f%.plm}.rc" 2>/dev/null || echo 0)" >>"$exp"
        check_diff "$name" "$act" "$exp" && ok
    done
}

# Programs of several modules (tests/obj/NAME/*.plm, with main.plm the main
# module, the one with statements): each compiled and assembled, linked
# by ld01 with the sim hooks, run in sim6801; stdout and the exit status
# compared with NAME/main.out (+ main.rc, main.in).
suite_obj() {
    local d name base f m objs
    need_tools
    for d in "$ROOT"/tests/obj/*/; do
        [ -e "$d/main.plm" ] || continue
        name=$SUITE/$(basename "$d")
        base=$OUT/$SUITE-$(basename "$d")
        objs=()
        for f in "$d"*.plm; do
            m=$base-$(basename "$f" .plm)
            if ! compile_plm "$f" "$m"; then
                bad "$name" "build failed on $(basename "$f")"; continue 2
            fi
            objs+=("$m.o")
        done
        if ! link_prog "$base.aout" sim 0100 "${objs[@]}" || ! convert "$base.aout" srec "$base.s19"; then
            bad "$name" "link failed"; continue
        fi
        "$SIM" "${SIMIO[@]}" "$base.s19" <"$( [ -e "$d/main.in" ] && echo "$d/main.in" || echo /dev/null)" \
            >"$base.stdout" 2>"$base.sim.err"
        echo "rc=$?" >>"$base.stdout"
        cat "$d/main.out" >"$base.expected"
        echo "rc=$(cat "$d/main.rc" 2>/dev/null || echo 0)" >>"$base.expected"
        check_diff "$name" "$base.stdout" "$base.expected" && ok
    done
}

# The MC-10 hooks (runtime/mc10, which serve the Alice too) in sim6801,
# against tests/mc10/fakerom.s, a stand-in for Micro Color BASIC whose
# fake EXEC also checks the stack, the RAM vectors and the interrupt mask
# when the program returns (exit status 99, 98, 97).  The fake ROM's
# S-records are loaded after the program's, so its entry point wins;
# $E000 up is ROM (--rom), as on the machine.  First tests/mc10/X.plm
# with X.out (CR newlines, as the ROM's; + X.in, X.rc), linked at $5000;
# then the run programs that need no options (no PLMCARGS, LDARGS or
# SIMARGS line), no input (GETCH waits for a key) and have no
# "NOT-MC10:" line, with X.out's LF newlines made CR (PUTCH sends LF as
# CR, PUTDEC ends with CR); then tests/mc10/obj, two modules linked at
# $6000 against a fake ROM whose EXEC enters there.
mc10_run() {    # $1 = name, $2 = S-records, $3 = fake ROM, $4 = input, $5 = expected output, $6 = rc
    local base=${2%.s19}
    cat "$2" "$3" >"$base.both.s19"
    "$SIM" "${SIMIO[@]}" --rom 0xE000 "$base.both.s19" <"$4" >"$base.stdout" 2>"$base.sim.err"
    echo "rc=$?" >>"$base.stdout"
    { cat "$5"; echo "rc=$6"; } >"$base.expected"
    check_diff "$1" "$base.stdout" "$base.expected" && ok
}

# the fake ROM ($1), entered at $2 (hex)
mc10_fakerom() {
    "$AS01" -o "${1%.s19}.o" "$ROOT/tests/mc10/fakerom.s" >"$1.err" 2>&1 && [ ! -s "$1.err" ] &&
        "$LD01" -S"$ROOT/tests/mc10/fakerom.ld" -A PROG="0x$2" -o "$1" "${1%.s19}.o" >"$1.err" 2>&1 &&
        [ ! -s "$1.err" ] || { cat "$1.err"; return 1; }
}

suite_mc10() {
    local rom=$OUT/mc10-fakerom.s19 f name base in
    need_tools
    mc10_fakerom "$rom" 5000 || { bad mc10/fakerom "build failed"; return; }
    for f in "$ROOT"/tests/mc10/*.plm; do
        [ -e "${f%.plm}.out" ] || continue          # XRoar only (tof, time)
        name=mc10/$(basename "$f" .plm)
        base=$OUT/mc10-$(basename "$f" .plm)
        if ! compile_plm "$f" "$base" || ! link_prog "$base.aout" mc10 5000 "$base.o" ||
           ! convert "$base.aout" srec "$base.s19"; then
            bad "$name" "build failed"; continue
        fi
        in=${f%.plm}.in; [ -e "$in" ] || in=/dev/null
        mc10_run "$name" "$base.s19" "$rom" "$in" "${f%.plm}.out" "$(cat "${f%.plm}.rc" 2>/dev/null || echo 0)"
    done
    for f in "$ROOT"/tests/run/*.plm; do
        sed -n '1,3p' "$f" | grep -qE '^/\* (PLMCARGS|LDARGS|SIMARGS): ' && continue
        grep -q 'NOT-MC10:' "$f" && continue
        [ -e "${f%.plm}.in" ] && continue
        name=mc10/run-$(basename "$f" .plm)
        base=$OUT/mc10-run-$(basename "$f" .plm)
        if ! compile_plm "$f" "$base" || ! link_prog "$base.aout" mc10 5000 "$base.o" ||
           ! convert "$base.aout" srec "$base.s19"; then
            bad "$name" "build failed"; continue
        fi
        tr '\n' '\r' <"${f%.plm}.out" >"$base.cr"
        mc10_run "$name" "$base.s19" "$rom" /dev/null "$base.cr" "$(cat "${f%.plm}.rc" 2>/dev/null || echo 0)"
    done
    local d=$ROOT/tests/mc10/obj m objs=()
    base=$OUT/mc10-obj
    mc10_fakerom "$base-rom.s19" 6000 || { bad mc10/obj "the fake ROM's build failed"; return; }
    for f in "$d"/main.plm "$d"/util.plm; do
        m=$base-$(basename "$f" .plm)
        compile_plm "$f" "$m" || { bad mc10/obj "build failed on $(basename "$f")"; return; }
        objs+=("$m.o")
    done
    if ! link_prog "$base.aout" mc10 6000 "${objs[@]}" || ! convert "$base.aout" srec "$base.s19"; then
        bad mc10/obj "link failed"; return
    fi
    if ! grep -q '^S9036000' "$base.s19"; then
        bad mc10/obj "entry point is not \$6000"; return
    fi
    mc10_run mc10/obj "$base.s19" "$base-rom.s19" /dev/null "$d/main.out" 0
}

# The same programs on an emulated MC-10 or Alice (XRoar -machine mc10 or
# alice, $1), with the real ROM: $MC10_ROM or $ALICE_ROM (default MAME's
# /usr/share/mame/roms/mc10.zip or alice.zip), the 8K ROM image or a zip
# holding it as mc10.rom or alice.rom, which is extracted into build/tests.
# Each tests/mc10/X.plm with an X.screen file is written as a cassette file
# (objcopy01 -O c10) and run with XRoar's -run, which loads it and types
# CLOADM:EXEC; X.keys, if present, is typed after that (-type), so the
# program's GETCH reads it.  XRoar traps the second time BASIC's command
# loop is entered at $E271 (the first is at start-up), which happens only
# when the program has returned to BASIC, snapshots the machine, and
# tools/mc10_screen.py decodes the text screen, compared with X.screen.
# tests/mc10/obj, linked at $6000, runs the same way.  Skipped when xroar
# or the ROM is missing.
suite_xroar() {
    local machine=$1 var rom f name base keys
    need_tools
    case $machine in
        mc10)  var=MC10_ROM;  rom=${MC10_ROM:-/usr/share/mame/roms/mc10.zip} ;;
        alice) var=ALICE_ROM; rom=${ALICE_ROM:-/usr/share/mame/roms/alice.zip} ;;
    esac
    command -v xroar >/dev/null || { echo "xroar-$machine: xroar not found (skipped)"; exit 0; }
    [ -r "$rom" ] || { echo "xroar-$machine: no ROM at $rom (set $var; skipped)"; exit 0; }
    if [[ $rom == *.zip ]]; then
        mkdir -p "$OUT/roms"
        python3 -I -c '
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as z:
    open(sys.argv[3], "wb").write(z.read(sys.argv[2]))
' "$rom" "$machine.rom" "$OUT/roms/$machine.rom" ||
            { echo "xroar-$machine: no $machine.rom in $rom (skipped)"; exit 0; }
        rom=$OUT/roms/$machine.rom
    fi
    xroar_run() {   # $1 = name, $2 = .c10 file, $3 = keys, $4 = expected screen
        local b=${2%.c10} type=()
        rm -f "$b.sna"
        [ -n "$3" ] && type=(-type "$3")
        timeout 120 xroar -q -machine "$machine" -bas "$rom" -ui null -ao null -no-ratelimit \
            -run "$2" "${type[@]}" -trap pc=0xE271 -trap-range 2 -trap-snap "$b.sna" \
            -trap-timeout 0 -timeout 60 >/dev/null 2>&1
        if [ ! -e "$b.sna" ]; then
            bad "$1" "never returned to BASIC (no trap at \$E271)"; return
        fi
        python3 -I "$ROOT/tools/mc10_screen.py" "$b.sna" >"$b.screen" 2>&1
        check_diff "$1" "$b.screen" "$4" && ok
    }
    for f in "$ROOT"/tests/mc10/*.plm; do
        [ -e "${f%.plm}.screen" ] || continue
        name=xroar-$machine/$(basename "$f" .plm)
        base=$OUT/xroar-$machine-$(basename "$f" .plm)
        if ! compile_plm "$f" "$base" || ! link_prog "$base.aout" mc10 5000 "$base.o" ||
           ! "$OBJCOPY01" -O c10 -n T "$base.aout" "$base.c10" 2>"$base.c10.err"; then
            bad "$name" "build failed"; continue
        fi
        keys=$(cat "${f%.plm}.keys" 2>/dev/null)
        xroar_run "$name" "$base.c10" "$keys" "${f%.plm}.screen"
    done
    local d=$ROOT/tests/mc10/obj m objs=()
    base=$OUT/xroar-$machine-obj
    for f in "$d"/main.plm "$d"/util.plm; do
        m=$base-$(basename "$f" .plm)
        compile_plm "$f" "$m" || { bad "xroar-$machine/obj" "build failed on $(basename "$f")"; return; }
        objs+=("$m.o")
    done
    if ! link_prog "$base.aout" mc10 6000 "${objs[@]}" ||
       ! "$OBJCOPY01" -O c10 -n T "$base.aout" "$base.c10" 2>"$base.c10.err"; then
        bad "xroar-$machine/obj" "link failed"; return
    fi
    xroar_run "xroar-$machine/obj" "$base.c10" "" "$d/main.screen"
}

# The Psion Organiser II XP hooks (runtime/psion) and plmob3 in sim6801
# (-c 6303), against tests/psion/fakeos.s, a stand-in for the XP's
# operating system and OPL: it runs the procedure's Q code from where
# tests/psion/ob3tool.py's S-records put it, as OPL would (RTA_PC at the
# QCO_RUN_ASSEM, JSR to the stub), provides DP$EMIT and KB$GETK through
# SWI and the RAM interrupt vectors, interrupts the program with NMI
# (the clock) every 741 instructions, and checks the stack pointer, the
# RAM vectors, the interrupt mask and the stub's B and carry when the
# machine code returns (exit statuses 99, 98, 97, 94); the procedure's
# RETURN gives the exit status.  Each program is compiled with --cpu
# 6303, linked with runtime/psion/psion.ld at 0 and $0101, made an OB3
# file and an OPK image by plmob3 (-m 256, so MEMORY has room), checked
# by ob3tool.py against the documented formats and the two links, and
# run twice, at $2F01 with plmob3's default stack of its own (256 bytes)
# and, on the operating system's stack (plmob3 -s 0), at $4A6E, so that
# the relocation is exercised: tests/psion/X.plm with X.out (the
# output as DP$EMIT gets it: PUTCH sends LF as CR LF, CLS is FF; + X.in,
# X.rc; a "PLMOB3ARGS: ..." line gives plmob3 more options, after -s 0
# in the second run, so they win); then the
# run programs that need no options (no PLMCARGS, LDARGS or SIMARGS),
# no input (GETCH waits for a key) and have no "NOT-PSION:" line, with
# X.out's LF made CR LF; then the obj programs.
psion_link() {  # $1 = base (writes $1.lo, $1.hi), then the objects
    local base=$1 t
    shift
    for t in lo:0 hi:0x0101; do
        "$LD01" -T"${t#*:}" -S"$ROOT/runtime/psion/psion.ld" -L"$ROOT/runtime" -L"$ROOT/runtime/psion" \
            -o "$base.${t%:*}" -Cplm "$@" -lhooks -lplm >"$base.${t%:*}.err" 2>&1 &&
            [ ! -s "$base.${t%:*}.err" ] || { cat "$base.${t%:*}.err"; return 1; }
    done
}

# plmob3 $base.lo $base.hi into $base.OB3 and $base.OPK (procedure T),
# with more plmob3 options after $1, then ob3tool.py's checks
psion_ob3() {
    local base=$1
    shift
    "$BUILD/plmob3" -n T -o "$base.OB3" --opk "$base.OPK" "$@" "$base.lo" "$base.hi" \
        >"$base.ob3.err" 2>&1 || { cat "$base.ob3.err"; return 1; }
    python3 -I "$ROOT/tests/psion/ob3tool.py" check "$base.OB3" "$base.lo" "$base.hi" "$@" "$base.OPK" T \
        >"$base.check" 2>&1 || { cat "$base.check"; return 1; }
}

psion_run() {   # $1 = name, $2 = OB3 file, $3 = address (hex), $4 = input, $5 = expected output, $6 = rc
    local base=${2%.OB3}-$3
    python3 -I "$ROOT/tests/psion/ob3tool.py" srec "$2" "$3" >"$base.s19" ||
        { bad "$1" "ob3tool.py srec failed"; return; }
    "$LD01" -S"$ROOT/tests/psion/fakeos.ld" -A PROC="0x$3" -o "$base.os.s19" "$OUT/psion-fakeos.o" \
        >"$base.os.err" 2>&1 && [ ! -s "$base.os.err" ] ||
        { bad "$1" "the fake OS's link failed"; cat "$base.os.err"; return; }
    "$SIM" "${SIMIO[@]}" --rom 0x8000 "$base.s19" "$base.os.s19" <"$4" >"$base.stdout" 2>"$base.sim.err"
    echo "rc=$?" >>"$base.stdout"
    { cat "$5"; echo "rc=$6"; } >"$base.expected"
    check_diff "$1" "$base.stdout" "$base.expected" && ok
}

# build ($1 = name, $2 = base, $3 = plmob3 options, then the sources),
# then run at both addresses: $4.. after the sources are input, expected
# output, rc (as psion_run's $4-$6)
psion_test() {
    local name=$1 base=$2 opts=$3 f objs=() m
    shift 3
    local srcs=()
    while [ "$1" != -- ]; do srcs+=("$1"); shift; done
    shift
    for f in "${srcs[@]}"; do
        m=$base-$(basename "$f" .plm)
        [ ${#srcs[@]} -eq 1 ] && m=$base
        compile_plm "$f" "$m" || { bad "$name" "build failed on $(basename "$f")"; return; }
        objs+=("$m.o")
    done
    psion_link "$base" "${objs[@]}" || { bad "$name" "link failed"; return; }
    # shellcheck disable=SC2086
    psion_ob3 "$base" -m 256 $opts || { bad "$name" "plmob3 or its check failed"; return; }
    ok
    psion_run "$name" "$base.OB3" 2F01 "$@"
    cp "$base.lo" "$base-s.lo" && cp "$base.hi" "$base-s.hi"
    # shellcheck disable=SC2086
    psion_ob3 "$base-s" -m 256 -s 0 $opts || { bad "$name (-s 0)" "plmob3 or its check failed"; return; }
    psion_run "$name (-s 0)" "$base-s.OB3" 4A6E "$@"
}

suite_psion() {
    local f name base in opts d
    cpu_6303
    need_tools
    "$AS01" -o "$OUT/psion-fakeos.o" "$ROOT/tests/psion/fakeos.s" >"$OUT/psion-fakeos.err" 2>&1 &&
        [ ! -s "$OUT/psion-fakeos.err" ] || { bad psion/fakeos "as01 failed"; cat "$OUT/psion-fakeos.err"; return; }
    for f in "$ROOT"/tests/psion/*.plm; do
        [ -e "${f%.plm}.out" ] || continue          # MAME only
        name=psion/$(basename "$f" .plm)
        base=$OUT/psion-$(basename "$f" .plm)
        in=${f%.plm}.in; [ -e "$in" ] || in=/dev/null
        opts=$(sed -n '1,3s/^\/\* PLMOB3ARGS: \(.*\) \*\/$/\1/p' "$f")
        psion_test "$name" "$base" "$opts" "$f" -- "$in" "${f%.plm}.out" \
            "$(cat "${f%.plm}.rc" 2>/dev/null || echo 0)"
    done
    for f in "$ROOT"/tests/run/*.plm; do
        sed -n '1,3p' "$f" | grep -qE '^/\* (PLMCARGS|LDARGS|SIMARGS): ' && continue
        grep -q 'NOT-PSION:' "$f" && continue
        [ -e "${f%.plm}.in" ] && continue
        name=psion/run-$(basename "$f" .plm)
        base=$OUT/psion-run-$(basename "$f" .plm)
        opts=$(sed -n '1,3s/^\/\* PLMOB3ARGS: \(.*\) \*\/$/\1/p' "$f")
        python3 -I -c 'import sys; d=open(sys.argv[1],"rb").read(); open(sys.argv[2],"wb").write(d.replace(b"\n", b"\r\n"))' \
            "${f%.plm}.out" "$base.crlf"
        psion_test "$name" "$base" "$opts" "$f" -- /dev/null "$base.crlf" \
            "$(cat "${f%.plm}.rc" 2>/dev/null || echo 0)"
    done
    for d in "$ROOT"/tests/obj/*/; do
        [ -e "$d/main.plm" ] || continue
        name=psion/obj-$(basename "$d")
        base=$OUT/psion-obj-$(basename "$d")
        python3 -I -c 'import sys; d=open(sys.argv[1],"rb").read(); open(sys.argv[2],"wb").write(d.replace(b"\n", b"\r\n"))' \
            "$d/main.out" "$base.crlf"
        psion_test "$name" "$base" "" "$d"*.plm -- \
            "$( [ -e "$d/main.in" ] && echo "$d/main.in" || echo /dev/null)" "$base.crlf" \
            "$(cat "$d/main.rc" 2>/dev/null || echo 0)"
    done
}

# The tests/psion programs with an X.screen file on an emulated Psion
# Organiser II XP: MAME's psionxp, with its ROM set from $PSION_ROMS (a
# directory holding MAME's psionxp.zip and its parent psioncm.zip;
# default /usr/share/mame/roms).  Each program is made procedure X by
# plmob3 -w (waiting for a key at the end), on an OPK datapak image in
# slot B (MAME's -dpak1), with any options from a "PLMOB3ARGS: ..."
# line; tests/psion/psionxp.lua types C, EXE (the
# calculator), X:, EXE, which runs the procedure from B:, then X.keys,
# prints the display once the program waits, types a space for its GET,
# and prints the display again, where the calculator shows the
# procedure's result, the exit status: X.screen holds the four lines.
# MAME runs without throttling, sound or video, and with its own
# configuration directories in build/tests (skip_warnings, so that the
# warning about the LCD controller's ROM doesn't wait for a key).
# Skipped when mame or the ROM set is missing.
suite_mame_psionxp() {
    local roms=${PSION_ROMS:-/usr/share/mame/roms} f name base keys up home opts
    command -v mame >/dev/null || { echo "mame-psionxp: mame not found (skipped)"; exit 0; }
    home=$OUT/mame-home
    rm -rf "$home"
    mkdir -p "$home/ini"
    echo "skip_warnings 1" >"$home/ini/ui.ini"
    mame_psionxp() {
        XDG_CONFIG_HOME=$home XDG_DATA_HOME=$home XDG_STATE_HOME=$home \
            timeout 300 mame psionxp -rompath "$roms" -inipath "$home/ini" -homepath "$home" \
            -cfg_directory "$home/cfg" -nvram_directory "$home/nvram" \
            -snapshot_directory "$home/snap" -state_directory "$home/sta" \
            -diff_directory "$home/diff" -comment_directory "$home/comments" \
            -skip_gameinfo -noplugins "$@"
    }
    mame_psionxp -verifyroms >/dev/null 2>&1 ||
        { echo "mame-psionxp: no psionxp ROM set in $roms (set PSION_ROMS; skipped)"; exit 0; }
    cpu_6303
    need_tools
    for f in "$ROOT"/tests/psion/*.plm; do
        [ -e "${f%.plm}.screen" ] || continue
        name=mame-psionxp/$(basename "$f" .plm)
        base=$OUT/mame-psionxp-$(basename "$f" .plm)
        up=$(basename "$f" .plm | tr '[:lower:]' '[:upper:]')
        opts=$(sed -n '1,3s/^\/\* PLMOB3ARGS: \(.*\) \*\/$/\1/p' "$f")
        # shellcheck disable=SC2086
        if ! compile_plm "$f" "$base" || ! psion_link "$base" "$base.o" ||
           ! "$BUILD/plmob3" -w $opts -n "$up" -o "$base.OB3" --opk "$base.OPK" "$base.lo" "$base.hi" \
                >"$base.ob3.err" 2>&1; then
            bad "$name" "build failed"; cat "$base.ob3.err" 2>/dev/null; continue
        fi
        keys=$(cat "${f%.plm}.keys" 2>/dev/null)
        rm -rf "$home/nvram"
        PSION_KEYS=$(printf 'C\n%s:\n%s| |' "$up" "$keys") PSION_WAIT=150 \
            mame_psionxp -video none -sound none -nothrottle -seconds_to_run 600 \
            -dpak1 "$base.OPK" -autoboot_script "$ROOT/tests/psion/psionxp.lua" \
            >"$base.mame" 2>&1
        grep -v -e 'NEEDS REDUMP' -e 'might not run correctly' -e '^Average speed' "$base.mame" >"$base.screen"
        check_diff "$name" "$base.screen" "${f%.plm}.screen" && ok
    done
}

# The Epson HX-20 hooks (runtime/hx20) and plmhx20 in sim6801 (-c 6303),
# against tests/hx20/fakerom.s, a stand-in for the HX-20's ROM: its fake
# BASIC calls the program as LOADM ,,R does, with interrupts enabled and
# sim6801's timer raising IRQ1 (the operating system's) every 541
# instructions, and checks the stack pointer, the interrupt mask, the
# RAM vectors and BASIC's work area when the program returns (exit
# statuses 99, 97, 98, 96); DSPSCR writes A to the output, KEYIN reads
# the input (exit status 91 at its end).  Each program is compiled with
# --cpu 6303, linked with runtime/hx20/hx20.ld (at $0C40 unless noted),
# made a cassette recording (a WAV file, the tape file T.BIN) by plmhx20,
# which tests/hx20/castool.py decodes and checks against the documented
# format, the S-records and plmhx20's options (one test), then the
# program castool.py decodes from the recording is run with the fake ROM
# (another): tests/hx20/X.plm with X.out (the output as DSPSCR gets it:
# PUTCH sends LF as CR LF, CLS is FF; + X.in, X.rc); then the run
# programs that need no options (no PLMCARGS, LDARGS or SIMARGS), no
# input (GETCH waits for a key) and have no "NOT-HX20:" line, with
# X.out's LF made CR LF; then the obj programs, linked at $2000 and
# recorded with plmhx20 -l (long gaps).
hx20_test() {   # $1 = name, $2 = base, $3 = address (hex), $4 = plmhx20 option, then the sources, --, the input, expected output, rc
    local name=$1 base=$2 addr=$3 opt=$4 f m objs=() srcs=() gaps=S
    shift 4
    while [ "$1" != -- ]; do srcs+=("$1"); shift; done
    shift
    for f in "${srcs[@]}"; do
        m=$base-$(basename "$f" .plm)
        [ ${#srcs[@]} -eq 1 ] && m=$base
        compile_plm "$f" "$m" || { bad "$name" "build failed on $(basename "$f")"; return; }
        objs+=("$m.o")
    done
    "$LD01" -T"0x$addr" -S"$ROOT/runtime/hx20/hx20.ld" -L"$ROOT/runtime" -L"$ROOT/runtime/hx20" \
        -o "$base.s19" -Cplm "${objs[@]}" -lhooks -lplm >"$base.ld.err" 2>&1 && [ ! -s "$base.ld.err" ] ||
        { bad "$name" "link failed"; cat "$base.ld.err"; return; }
    [ "$opt" = -l ] && gaps=L
    # shellcheck disable=SC2086
    "$BUILD/plmhx20" -q $opt -n T -o "$base.wav" "$base.s19" >"$base.wav.err" 2>&1 ||
        { bad "$name" "plmhx20 failed"; cat "$base.wav.err"; return; }
    python3 -I "$ROOT/tests/hx20/castool.py" check "$base.wav" "$base.s19" T BIN $gaps >"$base.check" 2>&1 ||
        { bad "$name" "the recording's check failed"; cat "$base.check"; return; }
    ok
    python3 -I "$ROOT/tests/hx20/castool.py" srec "$base.wav" >"$base.tape.s19" 2>"$base.tape.err" ||
        { bad "$name" "castool.py srec failed"; cat "$base.tape.err"; return; }
    "$LD01" -S"$ROOT/tests/hx20/fakerom.ld" -A PROG="0x$addr" -o "$base.rom.s19" "$OUT/hx20-fakerom.o" \
        >"$base.rom.err" 2>&1 && [ ! -s "$base.rom.err" ] ||
        { bad "$name" "the fake ROM's link failed"; cat "$base.rom.err"; return; }
    "$SIM" "${SIMIO[@]}" --rom 0x8000 "$base.tape.s19" "$base.rom.s19" <"$1" >"$base.stdout" 2>"$base.sim.err"
    echo "rc=$?" >>"$base.stdout"
    { cat "$2"; echo "rc=$3"; } >"$base.expected"
    check_diff "$name" "$base.stdout" "$base.expected" && ok
}

crlf() {        # $1 with LF made CR LF, into $2
    python3 -I -c 'import sys; d=open(sys.argv[1],"rb").read(); open(sys.argv[2],"wb").write(d.replace(b"\n", b"\r\n"))' "$1" "$2"
}

suite_hx20() {
    local f name base in d
    cpu_6303
    need_tools
    "$AS01" -o "$OUT/hx20-fakerom.o" "$ROOT/tests/hx20/fakerom.s" >"$OUT/hx20-fakerom.err" 2>&1 &&
        [ ! -s "$OUT/hx20-fakerom.err" ] || { bad hx20/fakerom "as01 failed"; cat "$OUT/hx20-fakerom.err"; return; }
    for f in "$ROOT"/tests/hx20/*.plm; do
        [ -e "${f%.plm}.out" ] || continue
        name=hx20/$(basename "$f" .plm)
        base=$OUT/hx20-$(basename "$f" .plm)
        in=${f%.plm}.in; [ -e "$in" ] || in=/dev/null
        hx20_test "$name" "$base" 0C40 "" "$f" -- "$in" "${f%.plm}.out" \
            "$(cat "${f%.plm}.rc" 2>/dev/null || echo 0)"
    done
    for f in "$ROOT"/tests/run/*.plm; do
        sed -n '1,3p' "$f" | grep -qE '^/\* (PLMCARGS|LDARGS|SIMARGS): ' && continue
        grep -q 'NOT-HX20:' "$f" && continue
        [ -e "${f%.plm}.in" ] && continue
        name=hx20/run-$(basename "$f" .plm)
        base=$OUT/hx20-run-$(basename "$f" .plm)
        crlf "${f%.plm}.out" "$base.crlf"
        hx20_test "$name" "$base" 0C40 "" "$f" -- /dev/null "$base.crlf" \
            "$(cat "${f%.plm}.rc" 2>/dev/null || echo 0)"
    done
    for d in "$ROOT"/tests/obj/*/; do
        [ -e "$d/main.plm" ] || continue
        name=hx20/obj-$(basename "$d")
        base=$OUT/hx20-obj-$(basename "$d")
        crlf "$d/main.out" "$base.crlf"
        hx20_test "$name" "$base" 2000 -l "$d"*.plm -- \
            "$( [ -e "$d/main.in" ] && echo "$d/main.in" || echo /dev/null)" "$base.crlf" \
            "$(cat "$d/main.rc" 2>/dev/null || echo 0)"
    done
}

# The HX-20 hooks and plmhx20's recordings on hex20
# (https://github.com/kobolt/hex20), an emulator of the whole machine
# with the real ROMs: each program is built as for the hx20 suite, recorded
# by plmhx20 (file T.BIN; the MEMSET address it prints), and
# tests/hx20/hex20.py boots hex20, types MEMSET and LOADM"CAS1:T.BIN",,R
# into BASIC, plays the recording into the external cassette input, waits
# for BASIC's prompt after the program and reads the screen from RAM.
# tests/hx20/X.plm with an X.screen file (the LCD, 4 lines of 20; X.keys,
# typed once the program runs: a newline is RETURN, {F1} PF1), on every
# ROM version $HX20_ROMS has (a MAME zip or a directory, default MAME's
# ehx20.zip; tests/hx20/hx20roms.py picks hex20's files by CRC into
# build/tests/hex20-roms); then, on version 1.1, the hx20 suite's run
# programs (but those using DAA, SWI or WAI, which hex20 lacks), with a
# 40 x 64 virtual screen (WIDTH 40,64) that must hold, after LOADM's
# "Found:" line, X.out and BASIC's prompt; then the obj programs (at
# $2000, plmhx20 -l).  HEX20_JOBS (default 4) of them run at a time.
# Skipped without hex20 (on PATH or HEX20=) or the ROMs.
hex20_build() { # $1 = name, $2 = base, $3 = address (hex), $4 = plmhx20 option, then the sources; sets MEMSET
    local name=$1 base=$2 addr=$3 opt=$4 f m objs=()
    shift 4
    for f in "$@"; do
        m=$base-$(basename "$f" .plm)
        [ $# -eq 1 ] && m=$base
        compile_plm "$f" "$m" || { bad "$name" "build failed on $(basename "$f")"; return 1; }
        objs+=("$m.o")
    done
    "$LD01" -T"0x$addr" -S"$ROOT/runtime/hx20/hx20.ld" -L"$ROOT/runtime" -L"$ROOT/runtime/hx20" \
        -o "$base.s19" -Cplm "${objs[@]}" -lhooks -lplm >"$base.ld.err" 2>&1 && [ ! -s "$base.ld.err" ] ||
        { bad "$name" "link failed"; cat "$base.ld.err"; return 1; }
    # shellcheck disable=SC2086
    "$BUILD/plmhx20" $opt -n T -o "$base.wav" "$base.s19" >"$base.plmhx20" 2>&1 ||
        { bad "$name" "plmhx20 failed"; cat "$base.plmhx20"; return 1; }
    MEMSET=$(sed -n 's/.*MEMSET &H\([0-9A-F]*\) or above.*/\1/p' "$base.plmhx20")
    [ -n "$MEMSET" ] || { bad "$name" "no MEMSET address from plmhx20"; cat "$base.plmhx20"; return 1; }
}

suite_hex20() {
    local hex20 roms=${HX20_ROMS:-/usr/share/mame/roms/ehx20.zip} romdirs=() rd v f name base keys d
    hex20=$(command -v "${HEX20:-hex20}") ||
        { echo "hex20: ${HEX20:-hex20} not found (https://github.com/kobolt/hex20; set HEX20; skipped)"; exit 0; }
    [ -r "$roms" ] || { echo "hex20: no ROMs at $roms (set HX20_ROMS; skipped)"; exit 0; }
    rm -rf "$OUT/hex20-roms"
    mapfile -t romdirs < <(python3 -I "$ROOT/tests/hx20/hx20roms.py" "$roms" "$OUT/hex20-roms")
    [ ${#romdirs[@]} -gt 0 ] || { echo "hex20: no complete HX-20 ROM set in $roms (set HX20_ROMS; skipped)"; exit 0; }
    cpu_6303
    need_tools
    # the tests run HEX20_JOBS at a time (default 4), each in the
    # background, and are checked in order at the end
    local jobs=${HEX20_JOBS:-4} names=() bases=() exps=() i
    hex20_run() {   # $1 = name, $2 = base, $3 = ROM directory, $4 = expected screen, then hex20.py's options
        local n=$1 b=$2 r=$3 exp=$4
        shift 4
        while [ "$(jobs -rp | wc -l)" -ge "$jobs" ]; do wait -n; done
        rm -f "$b.status"
        ( python3 -I "$ROOT/tests/hx20/hex20.py" -t 300 "$@" "$hex20" "$r" "$b.wav" "$b.s19" "$MEMSET" \
              >"$b.screen" 2>"$b.hex20.err"; echo $? >"$b.status" ) &
        names+=("$n"); bases+=("$b"); exps+=("$exp")
    }
    for rd in "${romdirs[@]}"; do
        v=$(basename "$rd")
        for f in "$ROOT"/tests/hx20/*.plm; do
            [ -e "${f%.plm}.screen" ] || continue
            name=hex20/$v/$(basename "$f" .plm)
            base=$OUT/hex20-$v-$(basename "$f" .plm)
            hex20_build "$name" "$base" 0C40 "" "$f" || continue
            keys=(); [ -e "${f%.plm}.keys" ] && keys=(-k "${f%.plm}.keys")
            hex20_run "$name" "$base" "$rd" "${f%.plm}.screen" -s lcd "${keys[@]}"
        done
    done
    rd=${romdirs[0]}
    # the expected virtual screen: X.out, then BASIC's prompt
    expect_prompt() {
        python3 -I -c '
import sys
lines = [l.rstrip() for l in (open(sys.argv[1]).read() + ">").split("\n")]
sys.stdout.write("".join(l + "\n" for l in lines))' "$1" >"$2"
    }
    for f in "$ROOT"/tests/run/*.plm; do
        sed -n '1,3p' "$f" | grep -qE '^/\* (PLMCARGS|LDARGS|SIMARGS): ' && continue
        grep -q 'NOT-HX20:' "$f" && continue
        [ -e "${f%.plm}.in" ] && continue
        name=hex20/run-$(basename "$f" .plm)
        base=$OUT/hex20-run-$(basename "$f" .plm)
        hex20_build "$name" "$base" 0C40 "" "$f" || continue
        grep -qwE '(DAA|SWI|WAI)' "$base.s" && continue
        expect_prompt "${f%.plm}.out" "$base.expected"
        hex20_run "$name" "$base" "$rd" "$base.expected" -s program -b "WIDTH 40,64"
    done
    for d in "$ROOT"/tests/obj/*/; do
        [ -e "$d/main.plm" ] || continue
        name=hex20/obj-$(basename "$d")
        base=$OUT/hex20-obj-$(basename "$d")
        hex20_build "$name" "$base" 2000 -l "$d"*.plm || continue
        expect_prompt "$d/main.out" "$base.expected"
        hex20_run "$name" "$base" "$rd" "$base.expected" -s program -b "WIDTH 40,64"
    done
    wait
    for i in "${!names[@]}"; do
        if [ "$(cat "${bases[i]}.status" 2>/dev/null)" != 0 ]; then
            bad "${names[i]}" "$(head -1 "${bases[i]}.hex20.err")"; sed 1d "${bases[i]}.hex20.err"
        else
            check_diff "${names[i]}" "${bases[i]}.screen" "${exps[i]}" && ok
        fi
    done
}

# The man pages in docs/man: each must format without groff warnings, and
# must mention every option its program's --help lists.
suite_man() {
    local p o warn missing
    for p in plmc01 plmob3 plmhx20; do
        if [ ! -e "$ROOT/docs/man/$p.1" ]; then bad "man/$p" "no docs/man/$p.1"; continue; fi
        warn=$(groff -man -ww -z "$ROOT/docs/man/$p.1" 2>&1)
        [ -n "$warn" ] && { bad "man/$p" "groff warnings"; echo "$warn"; continue; }
        # each option, written \- in roff, as a whole word
        missing=$("$BUILD/$p" --help 2>&1 | python3 -I -c '
import re, sys
page = open(sys.argv[1]).read()
for o in re.findall(r"^ +(-[-a-z0-9]+)", sys.stdin.read(), re.M):
    roff = re.escape(o.replace("-", "\\-"))
    if not re.search(r"(^|[^-A-Za-z0-9\\])" + roff + r"($|[^-A-Za-z0-9\\])", page, re.M):
        print(o, end=" ")
' "$ROOT/docs/man/$p.1")
        [ -n "$missing" ] && { bad "man/$p" "options missing from the page:$missing"; continue; }
        ok
    done
}

suite_fuzz() {
    local n=${1:-200} first=${2:-1} gen=$BUILD/exprgen seed act
    need_tools
    if [ ! -e "$ROOT/tests/gen/exprgen.c" ]; then
        echo "fuzz: no generator yet (skipped)"; exit 0
    fi
    "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror -o "$gen" "$ROOT/tests/gen/exprgen.c" || { bad fuzz "generator build"; return; }
    for seed in $(seq "$first" $((first + n - 1))); do
        "$gen" "$seed" "$OUT/$SUITE.plm" "$OUT/$SUITE.out"
        act=$OUT/$SUITE.stdout
        echo "rc=0" >>"$OUT/$SUITE.out"
        if ! build_and_run "$OUT/$SUITE.plm" "$act"; then
            bad "$SUITE/$seed" "build failed"
        elif check_diff "$SUITE/$seed" "$act" "$OUT/$SUITE.out"; then
            ok
            continue
        fi
        cp "$OUT/$SUITE.plm" "$OUT/$SUITE-fail-$seed.plm"
        echo "  program kept as $OUT/$SUITE-fail-$seed.plm"
        break
    done
}

SUITE=${1:-}
case ${1:-} in
    lex)   suite_golden lex --tokens tok ;;
    parse) suite_golden parse --ast ast ;;
    err)   suite_err ;;
    man)   suite_man ;;
    rt)    suite_rt ;;
    run)   suite_run ;;
    fuzz)  suite_fuzz "${2:-200}" "${3:-1}" ;;
    obj)   suite_obj ;;
    run6303)  cpu_6303; suite_run ;;
    obj6303)  cpu_6303; suite_obj ;;
    fuzz6303) cpu_6303; suite_fuzz "${2:-200}" "${3:-1}" ;;
    mc10)  suite_mc10 ;;
    psion) suite_psion ;;
    hx20)  suite_hx20 ;;
    hex20) suite_hex20 ;;
    mame-psionxp) suite_mame_psionxp ;;
    xroar-mc10)  suite_xroar mc10 ;;
    xroar-alice) suite_xroar alice ;;
    one)
        [ -n "${2:-}" ] || { echo "usage: $0 one FILE.plm" >&2; exit 2; }
        need_tools
        act=$OUT/one.stdout
        build_and_run "$2" "$act" /dev/stdin || exit 1
        cat "$act"; exit 0 ;;
    *) echo "usage: $0 rt|man|lex|parse|err|run|obj|mc10|xroar-mc10|xroar-alice|psion|mame-psionxp|hx20|hex20|fuzz [N [FIRST]]|run6303|obj6303|fuzz6303 [N [FIRST]]|one FILE" >&2; exit 2 ;;
esac

if [ $((pass + fail)) -eq 0 ] && [ "$1" != fuzz ] && [ "$1" != fuzz6303 ]; then
    echo "$1: no tests"
else
    echo "$1: $pass passed, $fail failed"
fi
[ "$fail" -eq 0 ]
