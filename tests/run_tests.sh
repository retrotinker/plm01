#!/usr/bin/env bash
# plm01 test runner.
#   run_tests.sh man|lex|parse|err          run one suite (make test: M1)
#   run_tests.sh rt|run|obj|fuzz [N]|one FILE.plm
#                                           skipped until M2-M4 (see below)
# man, lex, parse and err need only plmc01, python3 and groff.
#
# rt, run, obj, fuzz and one are plm09's suites, kept with their test
# files: they assemble, link and run programs, and so wait for the 6801
# runtime (M2: rt) and code generator (M3: run, fuzz, one; M4: obj).  Their
# code below still uses plm09's 6809 tools (bcc09's as09, ld09 and
# objcopy09, and sim6809), which M2 replaces with mc6801-tools' as01, ld01
# and objcopy01 and sim6801; need_tools() looks them up only when such a
# suite runs.
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BUILD=$ROOT/build
PLMC=$BUILD/plmc01
OUT=$BUILD/tests

# the assembler, linker and simulator, for the suites that run programs
need_tools() {
    SIM=$(command -v "${SIM6809:-sim6809}") || { echo "${SIM6809:-sim6809} not found (https://github.com/retrotinker/sim6809)" >&2; exit 2; }
    AS09=$(command -v "${AS09:-as09}") || { echo "${AS09:-as09} not found (https://github.com/retrotinker/bcc09)" >&2; exit 2; }
    LD09=$(command -v "${LD09:-ld09}") || { echo "${LD09:-ld09} not found (https://github.com/retrotinker/bcc09)" >&2; exit 2; }
    OBJCOPY09=$(command -v "${OBJCOPY09:-objcopy09}") || { echo "${OBJCOPY09:-objcopy09} not found (https://github.com/retrotinker/bcc09)" >&2; exit 2; }
}

# a suite that needs what a later milestone brings: reported and skipped
not_yet() {    # $1 = suite, $2 = milestone and what it brings
    echo "$1: not yet: needs $2 (skipped)"
    exit 0
}

pass=0
fail=0
mkdir -p "$OUT"

ok()  { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL $1: $2"; }

# compile $1 (a .plm file; more plmc01 options after $2) to $2.s and
# assemble it to the object $2.o, with the listing $2.lst
compile_plm() {
    local src=$1 base=$2
    shift 2
    "$PLMC" "$@" -o "$base.s" "$src" 2>"$base.plmc01.err" || { cat "$base.plmc01.err"; return 1; }
    "$AS09" -o "$base.o" -l "$base.lst" "$base.s" >"$base.as.err" 2>&1 ||
        { grep -B1 '^\*\*\*\*\*' "$base.as.err" || cat "$base.as.err"; return 1; }
}

# link objects into $1 with crtplm.o, the runtime and runtime/$2's hooks,
# at address $3 (hex); then come the objects and other ld09 options.
# Any ld09 output (a warning) fails.
link_prog() {
    local out=$1 target=$2 addr=$3
    shift 3
    "$LD09" -T"$addr" -L"$ROOT/runtime" -L"$ROOT/runtime/$target" -o "$out" -Cplm "$@" \
        -lhooks -lplm >"$out.err" 2>&1 && [ ! -s "$out.err" ] || { cat "$out.err"; return 1; }
}

# an executable from ld09 ($1) as another format ($2: srec) in $3
convert() {
    "$OBJCOPY09" -O "$2" "$1" "$3" 2>"$3.err" || { cat "$3.err"; return 1; }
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

# runtime test: tests/rt/X.s, assembled by as09 and linked by ld09 at $0100
# with the runtime libraries: with crtplm.o and the sim hooks if it
# exports PLM_MAIN (as a compiled program would), otherwise with the check
# harness (tests/rt/harness.s).  It is run, and its stdout plus "rc=N"
# compared with X.out.
suite_rt() {
    local f name base objs
    need_tools
    "$AS09" -o "$OUT/rt-harness.o" "$ROOT/tests/rt/harness.s" >"$OUT/rt-harness.err" 2>&1 ||
        { bad rt/harness "as09 failed"; cat "$OUT/rt-harness.err"; return; }
    for f in "$ROOT"/tests/rt/*.s; do
        [ -e "$f" ] || continue
        name=rt/$(basename "$f" .s)
        [ "$name" = rt/harness ] && continue
        base=$OUT/rt-$(basename "$f" .s)
        if ! "$AS09" -o "$base.o" -l "$base.lst" "$f" >"$base.err" 2>&1; then
            bad "$name" "as09 failed"; cat "$base.err"; continue
        fi
        if grep -qE '^[[:space:]]+EXPORT[[:space:]].*PLM_MAIN' "$f"; then
            objs=(-Cplm "$base.o" -lhooks -lplm)
        else
            objs=("$OUT/rt-harness.o" "$base.o" -lplm -lhooks)
        fi
        if ! "$LD09" -T0100 -L"$ROOT/runtime" -L"$ROOT/runtime/sim" -o "$base.out" "${objs[@]}" \
                >"$base.err" 2>&1 ||
            ! "$OBJCOPY09" -O srec "$base.out" "$base.s19" >>"$base.err" 2>&1; then
            bad "$name" "link failed"; cat "$base.err"; continue
        fi
        # ld09's warnings (such as a symbol imported in the wrong segment)
        if [ -s "$base.err" ]; then
            bad "$name" "link warnings"; cat "$base.err"; continue
        fi
        "$SIM" "$base.s19" </dev/null >"$base.stdout" 2>"$base.stderr"
        echo "rc=$?" >>"$base.stdout"
        check_diff "$name" "$base.stdout" "${f%.s}.out" && ok
    done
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
# compiler options, and a "/* LDARGS: ... */" line in the first two ld09
# options (such as -T2000).  With --vectors, runtime/vectors.ld has ld09
# write the S-records itself.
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
    "$SIM" "$base.s19" <"${3:-/dev/null}" >"$2" 2>"$base.sim.err"
    echo "rc=$?" >>"$2"
}

suite_run() {
    local f name act exp
    need_tools
    for f in "$ROOT"/tests/run/*.plm; do
        [ -e "$f" ] || continue
        name=run/$(basename "$f" .plm)
        act=$OUT/run-$(basename "$f" .plm).stdout
        build_and_run "$f" "$act" "$( [ -e "${f%.plm}.in" ] && echo "${f%.plm}.in")" \
            || { bad "$name" "build failed"; continue; }
        exp=$OUT/run-$(basename "$f" .plm).expected
        cat "${f%.plm}.out" >"$exp"
        echo "rc=$(cat "${f%.plm}.rc" 2>/dev/null || echo 0)" >>"$exp"
        check_diff "$name" "$act" "$exp" && ok
    done
    # the example (real hardware) hooks must assemble and link with
    # compiled code, in place of -lhooks
    if [ -e "$OUT/run-hello.o" ]; then
        if "$AS09" -o "$OUT/hooks-example.o" "$ROOT/runtime/example/hooks.s" \
                >"$OUT/hooks-example.err" 2>&1 &&
           "$LD09" -T0100 -L"$ROOT/runtime" -o "$OUT/hello-example.out" -Cplm "$OUT/run-hello.o" \
                "$OUT/hooks-example.o" -lplm >>"$OUT/hooks-example.err" 2>&1 &&
           [ ! -s "$OUT/hooks-example.err" ]; then
            ok
        else
            bad run/example-hooks "the runtime/example hooks don't assemble or link"
            cat "$OUT/hooks-example.err"
        fi
    fi
}

# Programs of several modules (tests/obj/NAME/*.plm, with main.plm the main
# module, the one with statements): each compiled and assembled, linked
# by ld09 with the sim hooks, run in sim6809; stdout and the exit status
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
        "$SIM" "$base.s19" <"$( [ -e "$d/main.in" ] && echo "$d/main.in" || echo /dev/null)" \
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
    cc -std=c11 -O2 -Wall -Wextra -Werror -o "$gen" "$ROOT/tests/gen/exprgen.c" || { bad fuzz "generator build"; return; }
    for seed in $(seq 1 "$n"); do
        "$gen" "$seed" "$OUT/fuzz.plm" "$OUT/fuzz.out"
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
    # M2 enables rt (need_tools; suite_rt), M3 run, fuzz and one, M4 obj
    rt)    not_yet rt "the 6801 runtime (M2)" ;;
    run|fuzz) not_yet "$1" "the 6801 code generator (M3)" ;;
    obj)   not_yet obj "the 6801 code generator's modules (M4)" ;;
    one)   echo "one: not yet: needs the 6801 code generator (M3)" >&2; exit 2 ;;
    *) echo "usage: $0 rt|man|lex|parse|err|run|obj|fuzz [N]|one FILE" >&2; exit 2 ;;
esac

if [ $((pass + fail)) -eq 0 ] && [ "$1" != fuzz ]; then
    echo "$1: no tests"
else
    echo "$1: $pass passed, $fail failed"
fi
[ "$fail" -eq 0 ]
