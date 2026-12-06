#!/usr/bin/env bash
# plm01 test runner.
#   run_tests.sh rt|man|lex|parse|err|run   run one suite
#   run_tests.sh fuzz [N]                   N random programs (default 200)
#   run_tests.sh one FILE.plm               compile, run, print the output
#   run_tests.sh obj                        skipped until M4 (see below)
# man, lex, parse and err need only plmc01, python3 and groff.  rt, run,
# fuzz and one assemble with mc6801-tools' as01, link with ld01 and
# objcopy01 and run in sim6801 (--io 0xFF00): need_tools() looks them up
# (on PATH, or AS01=, LD01=, OBJCOPY01=, SIM6801=) only when such a suite
# runs.
#
# Until milestone M4 (REENTRANT and INTERRUPT procedures, --vectors,
# programs of several modules), the run suite skips the tests that need
# it, which say why in a line "/* M4: ... */" among their first three;
# exprgen writes only programs without REENTRANT (-n); and obj is skipped.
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
    SIMIO=(--io 0xFF00)
}

# a suite that needs what a later milestone brings: reported and skipped
not_yet() {    # $1 = suite, $2 = milestone and what it brings
    echo "$1: not yet: needs $2 (skipped)"
    exit 0
}

pass=0
fail=0
skip=0
mkdir -p "$OUT"

ok()  { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL $1: $2"; }

# compile $1 (a .plm file; more plmc01 options after $2) to $2.s and
# assemble it to the object $2.o, with the listing $2.lst.  Any as01
# output (a warning) fails.
compile_plm() {
    local src=$1 base=$2
    shift 2
    "$PLMC" "$@" -o "$base.s" "$src" 2>"$base.plmc01.err" || { cat "$base.plmc01.err"; return 1; }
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

# the reason a test waits for milestone M4, if it does: a line
# "/* M4: reason */" among its first three
m4_reason() {
    sed -n '1,3s/^\/\* M4: \(.*\) \*\/$/\1/p' "$1"
}

suite_err() {
    local f name act want args why
    for f in "$ROOT"/tests/err/*.plm; do
        [ -e "$f" ] || continue
        name=err/$(basename "$f" .plm)
        act=$OUT/err-$(basename "$f" .plm).stderr
        why=$(m4_reason "$f")
        if [ -n "$why" ]; then
            echo "SKIP $name: M4: $why"; skip=$((skip + 1)); continue
        fi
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
# compiler options, and a "/* LDARGS: ... */" line in the first two ld01
# options (such as -T0x2000).  With --vectors, runtime/vectors.ld has the
# linker write the S-records itself (plm09's ld09 script until M4).
build_and_run() {
    local base=${2%.stdout} args ldargs
    args=$(sed -n '1s/^\/\* PLMCARGS: \(.*\) \*\/$/\1/p' "$1")
    ldargs=$(sed -n '1,2s/^\/\* LDARGS: \(.*\) \*\/$/\1/p' "$1")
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
    "$SIM" "${SIMIO[@]}" "$base.s19" <"${3:-/dev/null}" >"$2" 2>"$base.sim.err"
    echo "rc=$?" >>"$2"
}

suite_run() {
    local f name act exp why
    need_tools
    for f in "$ROOT"/tests/run/*.plm; do
        [ -e "$f" ] || continue
        name=run/$(basename "$f" .plm)
        why=$(m4_reason "$f")
        if [ -n "$why" ]; then
            echo "SKIP $name: M4: $why"; skip=$((skip + 1)); continue
        fi
        act=$OUT/run-$(basename "$f" .plm).stdout
        build_and_run "$f" "$act" "$( [ -e "${f%.plm}.in" ] && echo "${f%.plm}.in")" \
            || { bad "$name" "build failed"; continue; }
        exp=$OUT/run-$(basename "$f" .plm).expected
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
        name=obj/$(basename "$d")
        base=$OUT/obj-$(basename "$d")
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

# The man pages in docs/man: each must format without groff warnings, and
# must mention every option its program's --help lists.
suite_man() {
    local p o warn missing
    for p in plmc01; do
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
    local n=${1:-200} gen=$BUILD/exprgen seed act
    need_tools
    if [ ! -e "$ROOT/tests/gen/exprgen.c" ]; then
        echo "fuzz: no generator yet (skipped)"; exit 0
    fi
    "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror -o "$gen" "$ROOT/tests/gen/exprgen.c" || { bad fuzz "generator build"; return; }
    for seed in $(seq 1 "$n"); do
        # -n: no REENTRANT procedure until M4
        "$gen" -n "$seed" "$OUT/fuzz.plm" "$OUT/fuzz.out"
        act=$OUT/fuzz.stdout
        echo "rc=0" >>"$OUT/fuzz.out"
        if ! build_and_run "$OUT/fuzz.plm" "$act"; then
            bad "fuzz/$seed" "build failed"
        elif check_diff "fuzz/$seed" "$act" "$OUT/fuzz.out"; then
            ok
            continue
        fi
        cp "$OUT/fuzz.plm" "$OUT/fuzz-fail-$seed.plm"
        echo "  program kept as $OUT/fuzz-fail-$seed.plm"
        break
    done
}

case ${1:-} in
    lex)   suite_golden lex --tokens tok ;;
    parse) suite_golden parse --ast ast ;;
    err)   suite_err ;;
    man)   suite_man ;;
    rt)    suite_rt ;;
    run)   suite_run ;;
    fuzz)  suite_fuzz "${2:-200}" ;;
    obj)   not_yet obj "programs of several modules (M4)" ;;
    one)
        [ -n "${2:-}" ] || { echo "usage: $0 one FILE.plm" >&2; exit 2; }
        need_tools
        act=$OUT/one.stdout
        build_and_run "$2" "$act" /dev/stdin || exit 1
        cat "$act"; exit 0 ;;
    *) echo "usage: $0 rt|man|lex|parse|err|run|obj|fuzz [N]|one FILE" >&2; exit 2 ;;
esac

if [ $((pass + fail)) -eq 0 ] && [ "$1" != fuzz ]; then
    echo "$1: no tests"
else
    echo "$1: $pass passed, $fail failed$( [ "$skip" -gt 0 ] && echo ", $skip skipped")"
fi
[ "$fail" -eq 0 ]
