#!/bin/sh
# cut: differential tests against GNU cut (C locale). References: GNU manual
# "cut invocation"; POSIX.1-2024 cut. Multibyte (UTF-8) behaviour is not
# implemented and not tested.
UTIL="cut"
. "$(dirname "$0")/testlib.sh"

W="$(mktemp -d)"; cd "$W"
printf 'abcdefghij\nABCDEFGHIJ\n0123456789\nshort\n\n' > txt
printf 'a:b:c:d:e\n1:2:3\nnodelim\n::\n:x:\na:b:c:d:e:f:g' > col
printf 'a\tb\tc\nd\te\tf\n\tx\t\nplain\n' > tab
printf 'a\0b\0c\0d' > nul
printf 'a,b;c d\n' > mixed
head -c 3000 /dev/urandom > bin

printf "\n[ -b / -c ]\n"
for l in 1 3 1,3 2-4 -3 8- 1-3,5-7 3-1,2 1,1,1 4-4 5-2,1 1-2,2-3 1-2,3-4 11 20- 1,20 -1,3- 3,1 2-,1- '1 3' '2-3 5'; do
    run_cmp "-b $l" -b "$l" txt
done
run_cmp "-c same as -b"           -c 2-4 txt
run_cmp "-n accepted"             -n -b 1-3 txt
run_cmp "--bytes=2-3"             --bytes=2-3 txt
run_cmp "--characters 2-3"        --characters 2-3 txt
run_cmp "-b2-3 attached"          -b2-3 txt
run_cmp "--complement -b"         --complement -b 2-4 txt
run_cmp "--complement -b 1"       --complement -b 1 txt
run_cmp "--complement open"       --complement -b 3- txt
run_cmp "--complement -3"         --complement -b -3 txt
run_cmp "--complement all"        --complement -b 1- txt
run_cmp "--output-delimiter -b"   -b 1-2,5-6 --output-delimiter=: txt
run_cmp "--output-delimiter adjacent" -b 1-2,3-4 --output-delimiter=: txt
run_cmp "--output-delimiter single" -b 1,3,5 --output-delimiter=-- txt
run_cmp "output-delimiter complement" --complement -b 2-3 --output-delimiter=: txt
run_cmp "binary -b"               -b 1-5,100-110 bin
run_cmp "no trailing newline"     -b 1-2 col

printf "\n[ -f ]\n"
for l in 1 2 1,3 2- -2 1-2,4 3 5 6 7 1,1 2-3,1 3-1,2 10; do
    run_cmp "-f $l -d:" -f "$l" -d: col
done
run_cmp "default tab delimiter"    -f 2 tab
run_cmp "-f 1,3 tab"               -f 1,3 tab
run_cmp "-s"                       -f 1 -d: -s col
run_cmp "-s tab"                   -f 2 -s tab
run_cmp "--only-delimited"         -f 1 -d: --only-delimited col
run_cmp "--delimiter=:"            -f 2 --delimiter=: col
run_cmp "-d: attached"             -f2 -d: col
run_cmp "-d with space"            -f 1 -d ' ' mixed
run_cmp "-d,"                      -f 2 -d, mixed
run_cmp "--output-delimiter -f"    -f 1,3 -d: --output-delimiter=' | ' col
run_cmp "--output-delimiter empty" -f 1,3 -d: --output-delimiter= col
run_cmp "--complement -f"          --complement -f 2 -d: col
run_cmp "--complement -f 1-2"      --complement -f 1-2 -d: col
run_cmp "--complement -s"          --complement -s -f 1 -d: col
run_cmp "-d empty (NUL delim)"     -f 1 -d '' nul
run_cmp "empty fields kept"        -f 2 -d: col
run_cmp "-f beyond last field"     -f 9 -d: col

printf "\n[ -z ]\n"
run_cmp "-z -b"                    -z -b 1 nul
run_cmp "-z -f"                    -z -f 1 -d: nul
run_cmp "--zero-terminated"        --zero-terminated -b 1 nul

printf "\n[ stdin and multiple files ]\n"
CMP_STDIN="$W/txt"
run_cmp "stdin"                    -b 1-2
run_cmp "stdin as -"               -b 1-2 -
run_cmp "two files"                -b 1-2 txt col
run_cmp "missing among files"      -b 1-2 txt nope col
run_cmp "-- then file"             -b 1 -- txt

printf "\n[ Errors ]\n"
run_cmp "no list"                  txt
run_cmp "no list, no file"
run_cmp "-b and -f"                -b 1 -f 1 txt
run_cmp "-d with -b"               -b 1 -d: txt
run_cmp "-s with -b"               -b 1 -s txt
run_cmp "-d multi-char"            -f 1 -d:: col
run_cmp "zero position"            -b 0 txt
run_cmp "zero field"               -f 0 col
run_cmp "-0"                       -b -0 txt
run_cmp "decreasing"               -b 3-1 txt
run_cmp "bad range"                -b a txt
run_cmp "bad range 2"              -b 1-a txt
run_cmp "bad field"                -f x col
run_cmp "just dash"                -b - txt
run_cmp "empty list"               -b '' txt
run_cmp "list of commas"           -b ',' txt
run_cmp "invalid option"           -x txt
run_cmp "unrecognized long"        --nope txt
run_cmp "-b missing arg"           -b
run_cmp "missing file only"        -b 1 nope

cd /; rm -rf "$W"
# A line of any length is cut as it is read (under a memory limit, since
# holding it would take all the memory there is).
for o in "-b1" "-c5-10" "--complement -b2" "-f1" "-f1 -d:"; do
    exp=$(head -c 400000000 /dev/zero | /usr/bin/cut $o | cksum)
    act=$( (ulimit -v 200000; head -c 400000000 /dev/zero | timeout 60 "$BIN_DIR/cut" $o) | cksum)
    if [ "$exp" = "$act" ]; then PASS=$((PASS + 1)); echo "PASS 400 MB line $o"
    else FAIL=$((FAIL + 1)); echo "FAIL 400 MB line $o"; fi
done
# Pieces of a line that cross the reads give what the whole line would.
awk 'BEGIN { for (l = 0; l < 3; l++) { for (i = 0; i < 30000; i++) printf "ab%s", i % 97 ? "" : ":"; print "" } }' > "$TEST_TMP/longlines"
for o in "-b65530-65545" "-b1,65536,65537-" "-f2 -d:" "-f1,300- -d:" "-f2- -d: -s" "--complement -f3 -d:" "-b2-4,70000 --output-delimiter=<>"; do
    run_cmp "long lines $o" $o "$TEST_TMP/longlines"
done

printf "\n[ coreutils 9.12: -w, -F, -O ]\n"
run_expect "-w"                 'a\tb  c\n' 'b\tc\n'   0 -w -f2,3
run_expect "-w leading blanks"  '  a b\n'    '\ta\n'    0 -w -f1,2
run_expect "-s -w no delimiter" 'abc\n'      ''         0 -s -w -f2
run_expect "-s -w first"        'a b c\n'    'a\n'      0 -s -w -f1
run_expect "-w with -d"         ''           ''         1 -w -d: -f1
run_expect "-w trailing blanks" 'a  \n'      'a\t\n'    0 -w -f1,2
run_expect "-w no last newline" 'a  '        'a\t\n'    0 -w -f1,2
run_expect "--whitespace-delimited" '  a b\n' '\ta\n'   0 --whitespace-delimited -f1,2
run_expect "-F"                 'a\tb  c\n'  'b c\n'    0 -F 2,3
run_expect "-F -O"              'a\tb  c\n'  'b_c\n'    0 -F 2,3 -O _
run_expect "-F -d"              '1,2,3\n'    '2 3\n'    0 -F 2,3 -d ,
run_expect "trimmed"            '  a b  \n'  'a\tb\n'   0 --whitespace-delimited=trimmed -f1,2
run_expect "trimmed -s"         '  a  \n'    ''         0 -s --whitespace-delimited=trimmed -f1
run_expect "trimmed, blank line" '   \nx y\n' '\ny\n'   0 --whitespace-delimited=trim -f2
run_expect "bad -w argument"    ''           ''         1 --whitespace-delimited=bad -f1
run_expect "-w with -b"         ''           ''         1 -w -b1
run_expect "-w --complement"    'a b c\n'    'a\tc\n'   0 -w --complement -f2
run_expect "-w -z"              'a b\0c d\0' 'b\0d\0'   0 -w -z -f2
run_expect "-O"                 'a:b:c\n'    'b_._c\n'  0 -d: -O _._ -f2,3
run_expect "--no-partial"       'abc\n'      'ab\n'     0 --no-partial -b1-2
run_cmp "two -f lists" -d: -f1 -f2
run_cmp "two -b lists" -b1 -b2

# Run a shell snippet with GNU and with ours first in PATH, each in a fresh
# directory holding a file `f` and a directory `sub`; compare all output and
# the status. Endless cases are stopped by the memory cap and the timeout.
run_shell_cmp() {
    _d=$1
    for _w in gnu ours; do
        _dir=$(mktemp -d)
        if [ "$_w" = gnu ]; then _p=${GNU_BIN:-/usr/bin}; else _p=$(cd "$BIN_DIR" && pwd); fi
        _r=$(cd "$_dir" && printf 'apple\nbanana\nApple pie\n\n\ncherry\n' > f && mkdir sub &&
            { (ulimit -v 1000000; PATH="$_p:$PATH" LC_ALL=C timeout 20 sh -c "$2" 2>&1); echo "rc=$?"; } | /usr/bin/od -c)
        eval "_r_$_w=\$_r"
        rm -rf "$_dir"
    done
    if [ "$_r_gnu" = "$_r_ours" ]; then
        PASS=$((PASS + 1)); echo "PASS $_d"
    else
        FAIL=$((FAIL + 1)); echo "FAIL $_d"
        printf '     GNU : %s\n     OURS: %s\n' "$_r_gnu" "$_r_ours"
    fi
}

printf "\n[ Issue #9: behaviour matched to GNU ]\n"
run_shell_cmp 'cut -f1 "no such"' 'cut -f1 "no such"'
run_shell_cmp 'cut -f1 "a'\''b"' 'cut -f1 "a'\''b"'
run_shell_cmp 'cut -f1 "$(printf '\''x\ny'\'')"' 'cut -f1 "$(printf '\''x\ny'\'')"'
run_shell_cmp 'cut -c1 <&-' 'cut -c1 <&-'
run_shell_cmp 'cut -d '\''\n'\'' -f2 f' 'cut -d '\''
'\'' -f2 f'
run_shell_cmp 'cut -c 99999999999999999999 f' 'cut -c 99999999999999999999 f'
run_shell_cmp 'cut -c 1-99999999999999999999 f' 'cut -c 1-99999999999999999999 f'
run_shell_cmp 'cut -f '\''a b'\'' f' 'cut -f '\''a b'\'' f'
run_shell_cmp 'printf '\''a:'\'' | cut -z -d: -f2 | od -c' 'printf '\''a:'\'' | cut -z -d: -f2 | od -c'
run_shell_cmp 'printf '\''a\0b:'\'' | cut -z -d: -f2 | od -c' 'printf '\''a\0b:'\'' | cut -z -d: -f2 | od -c'
run_shell_cmp 'printf '\''a:b:'\'' | cut -z -d: -f3 | od -c' 'printf '\''a:b:'\'' | cut -z -d: -f3 | od -c'
run_shell_cmp 'cut -c1 sub' 'cut -c1 sub'

print_summary
