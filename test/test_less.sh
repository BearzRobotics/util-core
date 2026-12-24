#!/bin/sh
# less: the non-interactive behaviour against GNU less 668 (when standard
# output is not a terminal both copy their input), and the interactive
# behaviour on a pseudo-terminal (test/pty_less.py, needs python3).
UTIL="less"
# The options the user keeps in LESS would change what both show.
unset LESS
. "$(dirname "$0")/testlib.sh"

F="$TEST_TMP/in.txt"
printf 'one\ntwo\nthree\n' > "$F"
printf 'a\tb\n\n\nlast without newline' > "$TEST_TMP/odd.txt"
: > "$TEST_TMP/empty.txt"

run_cmp "copy a file"             "$F"
run_cmp "copy two files"          "$F" "$TEST_TMP/odd.txt"
run_cmp "copy an empty file"      "$TEST_TMP/empty.txt"
run_cmp "odd file"                "$TEST_TMP/odd.txt"
run_cmp "-F on a pipe"            -F "$F"
run_cmp "-R"                      -R "$F"
run_cmp "-P copies off a terminal" '-Ps%f$' "$F"
CMP_STDIN="$F" run_cmp "-P= in LESS form" -P=x
run_cmp "-N copies without numbers off a terminal" -N "$F"
CMP_STDIN="$F" run_cmp "stdin implicit"
CMP_STDIN="$F" run_cmp "stdin by name -"   -

check() { d=$1; shift; if "$@" >/dev/null 2>&1; then PASS=$((PASS+1)); echo "PASS $d"; else FAIL=$((FAIL+1)); echo "FAIL $d"; fi; }
# Off a terminal, what cannot be shown is said on standard output with status
# 0, as GNU less does (issue 7, M10).
mkdir "$TEST_TMP/dir"; : > "$TEST_TMP/unreadable"; chmod 000 "$TEST_TMP/unreadable"
run_cmp "missing file"            "$TEST_TMP/nope"
run_cmp "missing file among others" "$F" "$TEST_TMP/nope" "$TEST_TMP/odd.txt" "$F"
run_cmp "two missing files"       "$TEST_TMP/nope" "$TEST_TMP/nope2"
run_cmp "a directory"             "$TEST_TMP/dir"
check "a directory with -f"       sh -c "$BIN_DIR/less -f $TEST_TMP/dir | grep -q '^read error'"
run_cmp "a device"                /dev/null
run_cmp "a device with -f"        -f /dev/null
[ -r "$TEST_TMP/unreadable" ] || run_cmp "an unreadable file" "$TEST_TMP/unreadable"
# GNU's long options (M8).
for o in --file-size --intr=x --no-number-headers --rscroll=x --status-line --line-num-width=5 --search-options=W --proc-backspace --PROC-BACKSPACE --proc-return --PROC-TAB --no-vbell --old-bot --match-shift=3 --no-search-header-lines --no-search-header-columns --status-col-width=3 --use-backslash; do
    run_cmp "option $o" $o "$F"
done
# Messages of options that leave the input copied (M9).
for o in "-k$TEST_TMP/nope" "--lesskey-file=$TEST_TMP/nope" --color=Sd --color=zz "--use-color --color=Sr"; do
    run_cmp "message $o" $o "$F"
done
printf 'x\n' | "$BIN_DIR/less" -o "$TEST_TMP/log" >/dev/null 2>&1
check "-o keeps no log off a terminal" test ! -e "$TEST_TMP/log"
check "a full disk is silent, as in GNU" sh -c "$BIN_DIR/less $F >/dev/full 2>$TEST_TMP/full.err && test ! -s $TEST_TMP/full.err"
check "--help"                   sh -c "$BIN_DIR/less --help | grep -q 'Usage: less'"
check "--version"                sh -c "$BIN_DIR/less --version | grep -q 'less (util-core)'"
# Status 1 and a reason: a missing or crashing less must not pass (VIEW-028).
check "bad option"               sh -c "out=\$($BIN_DIR/less --nonsense 2>&1 </dev/null); [ \$? = 1 ] && echo \"\$out\" | grep -q \"unrecognized option '--nonsense'\""

if command -v python3 >/dev/null 2>&1; then
    if python3 "$(dirname "$0")/pty_less.py" "$BIN_DIR" >"$TEST_TMP/pty.out" 2>&1; then
        PASS=$((PASS+1)); echo "PASS pseudo-terminal session (scroll, search, stream, follow, quit)"
    else
        FAIL=$((FAIL+1)); echo "FAIL pseudo-terminal session"; cat "$TEST_TMP/pty.out"
    fi
else
    SKIP=$((SKIP+1)); echo "SKIP pseudo-terminal session (no python3)"
fi
# The same keys to GNU less and ours, on screens of a private tmux server.
if command -v tmux >/dev/null 2>&1 && command -v bash >/dev/null 2>&1 && [ -x /usr/bin/less ]; then
    bash "$(dirname "$0")/tmux_less.sh" "$BIN_DIR" > "$TEST_TMP/tmux.out" 2>&1
    PASS=$((PASS + $(grep -c '^PASS' "$TEST_TMP/tmux.out")))
    bad=$(grep -c '^FAIL' "$TEST_TMP/tmux.out")
    FAIL=$((FAIL + bad))
    [ "$bad" -eq 0 ] || grep -v '^PASS' "$TEST_TMP/tmux.out"
else
    skip_test "screen comparison (needs tmux, bash and /usr/bin/less)"
fi
# A read error is not the end of the file (VIEW-027).
out=$( (ulimit -v 1000000; "$BIN_DIR/less" /proc/self/mem) </dev/null 2>&1 >/dev/null; echo "status $?")
case $out in
*"Input/output error"*"status 1") PASS=$((PASS + 1)); echo "PASS less read error" ;;
*) FAIL=$((FAIL + 1)); echo "FAIL less read error: $out" ;;
esac

print_summary
[ "$FAIL" -eq 0 ]
