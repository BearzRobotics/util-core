#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# test_json_in_all.sh - --json-in on the commands that take file names and are
# wrapped by src/jsonin.zig (`wrap`): the output with the names given as JSON
# records on standard input is the output with the names as operands.
# Needs python3 only to write the records.
ROOT=$(cd "$(dirname "$0")/.." && pwd)
BIN="${BIN:-$ROOT/zig-out/bin}"
export LC_ALL=C
pass=0; fail=0
ok()  { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL $1"; }
W="$(mktemp -d)" || exit 1
trap 'rm -rf "$W"' EXIT
cd "$W" || exit 1

printf 'one two\nthree four\n' > a.txt
printf 'three four\nfive six\n' > b.txt
printf 'alpha\nbeta\n' > c.txt
printf 'b 1\nc 2\n' > j1.txt
printf 'b x\nc y\n' > j2.txt
printf 'a b\n' > dep.txt
mkdir d && printf 'x\n' > d/f
ln -s a.txt link

# JSON records for the given names, one per line
records() {
    python3 -c '
import json, sys
for n in sys.argv[1:]:
    print(json.dumps({"path": n, "size": 1}))' "$@"
}

# same NAME "OPTIONS" FILE...: operands against records
same() {
    name=$1; opts=$2; shift 2
    cmd=${opts%% *}
    [ "$opts" = "$cmd" ] && opts= || opts=${opts#* }
    # shellcheck disable=SC2086
    want=$("$BIN/$cmd" $opts "$@" 2>&1; echo "rc=$?")
    # shellcheck disable=SC2086
    got=$(records "$@" | "$BIN/$cmd" --json-in $opts 2>&1; echo "rc=$?")
    [ "$want" = "$got" ] && ok || { bad "$name"; printf 'want: %s\ngot:  %s\n' "$want" "$got" | head -6; }
}

same cat "cat" a.txt b.txt
same head "head -n1" a.txt b.txt
same tail "tail -n1" a.txt b.txt
same nl "nl" a.txt
same od "od -c" a.txt
same fold "fold -w5" a.txt
same fmt "fmt" a.txt
same expand "expand" a.txt
same unexpand "unexpand" a.txt
same cut "cut -c1-2" a.txt b.txt
same paste "paste" a.txt b.txt
same sort "sort" a.txt b.txt
same tac "tac" a.txt b.txt
same pr "pr -t" a.txt
same join "join" j1.txt j2.txt
same comm "comm" a.txt b.txt
same tsort "tsort" dep.txt
same sum "sum" a.txt b.txt
same uniq "uniq" a.txt
same base64 "base64" a.txt
same base32 "base32" a.txt
same basenc "basenc --base16" a.txt
same ptx "ptx" a.txt
same cmp "cmp" a.txt b.txt
same diff "diff" a.txt b.txt
same diff3 "diff3" a.txt b.txt c.txt
same sdiff "sdiff" a.txt b.txt
same grep "grep three" a.txt b.txt
same "grep -e" "grep -e four -e six" a.txt b.txt
same "grep -r" "grep -r x" d
same sed "sed s/o/0/" a.txt b.txt
same "sed -e" "sed -n -e 1p" a.txt b.txt
same readlink "readlink" link
same realpath "realpath" a.txt d
same pathchk "pathchk" a.txt
same dircolors "dircolors -b" a.txt
same ls "ls -d" a.txt d
same dir "dir -d" a.txt d
same df "df -P" .
same tree "tree" d

# files that need a space, a newline and a leading dash in their name
printf 'q\n' > 'sp ace' ; printf 'n\n' > 'new
line'; printf 'd\n' > ./-dash
same "odd names" "cat" 'sp ace' 'new
line' ./-dash

# "-" is a file called "-", never standard input
printf 'minus\n' > ./-
if [ "$(records - | "$BIN/cat" --json-in)" = minus ]; then ok; else bad 'a file called -'; fi

# acting on files
printf '0123456789' > t1; printf '0123456789' > t2
records t1 t2 | "$BIN/truncate" --json-in -s 3
[ "$(wc -c < t1)" -eq 3 ] && [ "$(wc -c < t2)" -eq 3 ] && ok || bad truncate
records m1 m2/sub | "$BIN/mkdir" --json-in -p
[ -d m1 ] && [ -d m2/sub ] && ok || bad mkdir
records m1 m2/sub | "$BIN/rmdir" --json-in
[ ! -d m1 ] && [ ! -d m2/sub ] && ok || bad rmdir
: > u1; : > u2
records u1 | "$BIN/unlink" --json-in
[ ! -e u1 ] && [ -e u2 ] && ok || bad unlink
records u1 u2 | "$BIN/unlink" --json-in 2>/dev/null; [ $? = 1 ] && [ -e u2 ] && ok || bad 'unlink takes one'

records p1 p2 | "$BIN/mkfifo" --json-in
[ -p p1 ] && [ -p p2 ] && ok || bad mkfifo
mkdir dest
records a.txt b.txt | "$BIN/ln" --json-in -s -t dest
[ -L dest/a.txt ] && [ -L dest/b.txt ] && ok || bad ln
mkdir dest2
records a.txt b.txt | "$BIN/install" --json-in -m 644 -t dest2
[ -f dest2/a.txt ] && [ -f dest2/b.txt ] && ok || bad install
printf 'x1\n' > s1
records s1 | "$BIN/sed" --json-in -i s/x/y/
[ "$(cat s1)" = y1 ] && ok || bad 'sed -i'

# what is refused
"$BIN/cat" --json-in a.txt </dev/null 2>"$W/err"; [ $? = 1 ] && grep -q 'cannot be combined' "$W/err" && ok || bad 'operand beside --json-in'
"$BIN/grep" --json-in x </dev/null; [ $? = 0 ] || [ $? = 1 ] && ok || bad 'a pattern is allowed'
"$BIN/grep" --json-in x a.txt </dev/null 2>/dev/null; [ $? = 1 ] && ok || bad 'a second operand beside grep --json-in'
records a.txt | "$BIN/install" --json-in dest 2>/dev/null; [ $? = 1 ] && ok || bad 'install without -t'
records a.txt b.txt | "$BIN/uniq" --json-in 2>/dev/null; [ $? = 1 ] && ok || bad 'uniq takes one'
printf 'not json\n' | "$BIN/cat" --json-in 2>/dev/null; [ $? = 1 ] && ok || bad 'invalid input'
printf '[]\n' | "$BIN/cat" --json-in; [ $? = 0 ] && ok || bad 'no records'
printf '[]\n' | "$BIN/grep" --json-in -e x; [ $? = 0 ] && ok || bad 'no records, grep'
printf '{"path":"a\xef\xbf\xbd"}\n' | "$BIN/truncate" --json-in -s 0 2>/dev/null; [ $? = 1 ] && ok || bad 'a name with U+FFFD is refused when files change'
printf '{"path":"nothere"}\n' | "$BIN/cat" --json-in 2>/dev/null; [ $? = 1 ] && ok || bad 'a missing file still fails'

# --help lists it, once, at the end
n=$("$BIN/cat" --help | grep -c -e '--json-in'); [ "$n" = 1 ] && ok || bad 'help'

printf ' json-in (wrapped commands): %d/%d passed\n' "$pass" $((pass + fail))
[ "$fail" = 0 ]
