#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# test_json_in.sh - --json-in (not in GNU): files taken from JSON records.
# rm, mv and shred run here, so everything happens in a fresh directory and the
# names given to them come from listings of that directory.
BIN=${BIN:-$(cd "$(dirname "$0")/.." && pwd)/zig-out/bin}
export LC_ALL=C
pass=0
fail=0
ok()  { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL $1"; }
W="$(mktemp -d)" || exit 1
trap 'rm -rf "$W"' EXIT
cd "$W" || exit 1

nl='
'
fresh() {
    cd "$W" || exit 1
    rm -rf t && mkdir -p t/sub t/out && cd t || exit 1
    printf 'one\n' > a.o
    printf 'two\n' > "sp ace.o"
    : > "new${nl}line.o"
    : > "$(printf 'bad\377.o')"
    : > ./-
    : > ./-rf
    : > sub/deep.o
    : > keep
}
left() { find . -type f ! -name keep | wc -l; }

fresh
"$BIN/find" . -name '*.o' -json | "$BIN/rm" --json-in 2>"$W/err"
[ $? = 0 ] && [ ! -s "$W/err" ] && [ "$(left)" = 2 ] && [ -f ./- ] && [ -f ./-rf ] && ok || bad "find -json | rm removes exactly the matches, odd names included"
for form in --json --json=lines; do
    fresh
    "$BIN/ls" $form . | "$BIN/rm" -r --json-in
    [ $? = 0 ] && [ "$(find . | wc -l)" = 1 ] && ok || bad "ls $form | rm -r removes every record"
done

# nothing to do is not "this directory"
fresh
before=$(find . | sort | cksum)
for cmd in rm "rm -r" du wc stat sha256sum touch shred "cp -t out" "mv -t out"; do
    for input in '' '[]'; do
        out=$(printf '%s' "$input" | "$BIN/"$cmd --json-in 2>&1); rc=$?
        [ $rc = 0 ] && [ -z "$out" ] && ok || bad "$cmd --json-in with '$input': rc=$rc $out"
    done
done
[ "$(find . | sort | cksum)" = "$before" ] && ok || bad "empty input changed something"

# a bad record anywhere means nothing is touched
for input in '{"path":"a.o"}
{"name":"keep"}' '{"path":"a.o"}
keep' '[{"path":"a.o"},{"path":null}]' '[{"path":"a.o"},' 'a.o' '{"path":"a.o"}
{"path":""}' '{"path":"a.o"}
{"path":"bad�.o"}'; do
    fresh
    printf '%s\n' "$input" | "$BIN/rm" --json-in 2>"$W/err"
    rc=$?
    [ $rc = 1 ] && [ -f a.o ] && [ -f keep ] && grep -q -e '--json-in' "$W/err" && ok || bad "refused input removed or said nothing: $input"
done

fresh
echo '{"path":"a.o"}' | "$BIN/rm" --json-in keep 2>/dev/null
[ $? = 1 ] && [ -f a.o ] && [ -f keep ] && ok || bad "operands beside --json-in are refused"
echo '{"path":"a.o"}' | "$BIN/rm" 2>/dev/null
[ $? = 1 ] && [ -f a.o ] && ok || bad "without the option JSON on stdin names nothing"
echo '{"path":"total","total":true}' | "$BIN/rm" --json-in
[ $? = 0 ] && ok || bad "a total record is skipped"
echo '{"path":"a.o"}' | "$BIN/cp" --json-in 2>/dev/null
[ $? = 1 ] && ok || bad "cp --json-in needs -t"
echo '{"path":"a.o"}' | "$BIN/mv" --json-in out 2>/dev/null
[ $? = 1 ] && [ -f a.o ] && ok || bad "mv --json-in refuses a destination operand"

printf '[{"path":"a.o"},{"path":"sp ace.o"}]' | "$BIN/cp" --json-in -t out && cmp -s a.o out/a.o && cmp -s "sp ace.o" "out/sp ace.o" && ok || bad "cp --json-in -t"
rm -f out/*
printf '{"path":"a.o"}\n' | "$BIN/mv" --json-in -t out && [ ! -e a.o ] && [ -f out/a.o ] && ok || bad "mv --json-in -t"
printf '{"path":"made"}\n' | "$BIN/touch" --json-in && [ -f made ] && ok || bad "touch --json-in"
printf '{"path":"made"}\n' | "$BIN/shred" -u --json-in && [ ! -e made ] && ok || bad "shred -u --json-in"

# reading commands: the same output as with the names as operands
fresh
same() { # name, command...
    name=$1; prog=$2; shift 2
    want=$("$BIN/$prog" "$@" a.o "sp ace.o") && got=$(printf '{"path":"a.o"}\n{"path":"sp ace.o"}\n' | "$BIN/$prog" "$@" --json-in) && [ -n "$want" ] && [ "$want" = "$got" ] && ok || bad "$name"
}
same "stat" stat -c '%n %s'
same "du" du -b
same "wc" wc
same "sha256sum" sha256sum
same "md5sum" md5sum
same "cksum" cksum
"$BIN/du" --json -c a.o keep | "$BIN/wc" --json-in > out/n 2>&1 && grep -q total out/n && ok || bad "du -c --json | wc --json-in"
printf '{"path":"-"}\n' | "$BIN/wc" -c --json-in | grep -q '\./-' && ok || bad "a file called - is not standard input"
printf '{"path":"b\\ufffd"}\n' | "$BIN/stat" --json-in 2>&1 | grep -q 'cannot stat' && ok || bad "a reading command may try a U+FFFD name"
"$BIN/rm" --help | grep -q -e '--json-in.*not in GNU' && ok || bad "--help lists --json-in"

echo "Summary: $pass passed, $fail failed"
[ "$fail" = 0 ]
