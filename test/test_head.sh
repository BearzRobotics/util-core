#!/bin/sh
# head: differential tests against GNU head. References: GNU manual "head
# invocation"; POSIX.1-2024 head.
UTIL="head"
. "$(dirname "$0")/testlib.sh"

W="$(mktemp -d)"
seq 1 25 > "$W/n25"
printf 'a\nb\nc' > "$W/nonl"
printf 'a\0b\0c\0d\0' > "$W/nul"
: > "$W/empty"
head -c 300000 /dev/urandom > "$W/bin"
mkdir "$W/dir"
cd "$W"

printf "\n[ Defaults and -n ]\n"
CMP_STDIN="$W/n25"
run_cmp "default (10 lines) from stdin"
run_cmp "file operand"           n25
run_cmp "-n 3"                   -n 3 n25
run_cmp "-n3"                    -n3 n25
run_cmp "-n 0"                   -n 0 n25
run_cmp "-n larger than file"    -n 100 n25
run_cmp "--lines=4"              --lines=4 n25
run_cmp "--lines 4"              --lines 4 n25
run_cmp "--li=4 abbreviation"    --li=4 n25
run_cmp "no trailing newline"    -n 2 nonl
run_cmp "-n 10 no trailing nl"   nonl
run_cmp "empty file"             empty
run_cmp "-n -3 (all but last)"   -n -3 n25
run_cmp "-n -0"                  -n -0 n25
run_cmp "-n -100"                -n -100 n25
run_cmp "-n -1 no trailing nl"   -n -1 nonl
run_cmp "-n -2 binary"           -n -2 bin
run_cmp "-n 1K"                  -n 1K n25
run_cmp "-n 99999999999999999999999" n25 -n 99999999999999999999999
run_cmp "last of -n/-c wins"     -c 3 -n 2 n25
run_cmp "stdin as -"             -n 2 -

printf "\n[ Bytes ]\n"
run_cmp "-c 7"                   -c 7 n25
run_cmp "-c 0"                   -c 0 n25
run_cmp "-c -7 (all but last)"   -c -7 n25
run_cmp "-c 1b"                  -c 1b bin
run_cmp "-c 2KB"                 -c 2KB bin
run_cmp "-c 2K"                  -c 2K bin
run_cmp "-c 1M"                  -c 1M bin
run_cmp "-c -1M"                 -c -1M bin
run_cmp "-c -299999"             -c -299999 bin
run_cmp "-n 5000 binary"         -n 5000 bin
run_cmp "-n -5000 binary"        -n -5000 bin
run_cmp "--bytes=3"              --bytes=3 n25

printf "\n[ Headers ]\n"
run_cmp "two files"              -n 2 n25 nonl
run_cmp "-q two files"           -q -n 2 n25 nonl
run_cmp "--quiet"                --quiet -n 2 n25 nonl
run_cmp "--silent"               --silent -n 2 n25 nonl
run_cmp "-v one file"            -v -n 2 n25
run_cmp "--verbose"              --verbose -n 2 n25
run_cmp "stdin among files"      -n 1 n25 - nonl
run_cmp "three files all but last" -n -23 n25 nonl empty

printf "\n[ -z ]\n"
run_cmp "-z -n 2"                -z -n 2 nul
run_cmp "-z -n -1"               -z -n -1 nul
run_cmp "--zero-terminated"      --zero-terminated -n 3 nul

printf "\n[ Obsolete -NUM ]\n"
run_cmp "-3"                     -3 n25
run_cmp "-3q two files"          -3q n25 nonl
run_cmp "-5c"                    -5c n25
run_cmp "-2v"                    -2v n25
run_cmp "-1k"                    -1k n25

printf "\n[ POSIX 1.4: seekable stdin is left just past the consumed part ]\n"
for opt in "-n 1" "-n 2" "-c 3" "-c 0" "-n 0"; do
    e=$( (gnu $opt; cat) < n25 | od -c ); a=$( (ours $opt; cat) < n25 | od -c )
    [ "$e" = "$a" ] && { PASS=$((PASS + 1)); echo "PASS stdin offset after head $opt"; } || { FAIL=$((FAIL + 1)); echo "FAIL stdin offset after head $opt"; }
done

printf "\n[ Errors ]\n"
run_cmp "missing file"           nonexistent
run_cmp "missing among files"    -n 1 n25 nonexistent nonl
run_cmp "directory"              dir
run_cmp "directory among files"  -n 1 n25 dir
run_cmp "invalid -n"             -n abc n25
run_cmp "invalid -c"             -c 1x n25
run_cmp "empty count"            -n "" n25
run_cmp "invalid option"         -x
run_cmp "unrecognized long"      --nope
run_cmp "-n needs argument"      -n
run_cmp "digit after other option" -q3 n25
run_cmp "-- ends options"        -- -n

# "All but the last N" leaves a seekable stdin just past the last byte output.
printf 'a\nb\nc\nd\n' > off1; printf 'a\nb\nc' > off2
awk 'BEGIN { for (i = 0; i < 40000; i++) print "line", i }' > off3
for f in off1 off2 off3; do
    for o in "-n -0" "-n -1" "-n -3" "-c -0" "-c -1" "-c -2" "-c -70000" "-n -39999"; do
        case "$f $o" in "off1 -c -70000"|"off2 -c -70000"|"off1 -n -39999"|"off2 -n -39999"|"off2 -n -3") continue;; esac
        exp=$( (/usr/bin/head $o; echo ==; cat) < $f | cksum)
        act=$( ("$BIN_DIR/head" $o; echo ==; cat) < $f | cksum)
        if [ "$exp" = "$act" ]; then PASS=$((PASS + 1)); echo "PASS offset after $o $f"
        else FAIL=$((FAIL + 1)); echo "FAIL offset after $o $f"; fi
    done
done

cd /
rm -rf "$W"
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
run_shell_cmp 'head "no such"' 'head "no such"'
run_shell_cmp 'head "a'\''b"' 'head "a'\''b"'
run_shell_cmp 'head "$(printf '\''x\ny'\'')"' 'head "$(printf '\''x\ny'\'')"'
run_shell_cmp 'head <&-' 'head <&-'
run_shell_cmp 'head -5x f' 'head -5x f'

# A failed write is worded by how much there was to write.
run_shell_cmp 'head -c 100 big >/dev/full' 'seq 5000 > big; head -c 100 big >/dev/full'
run_shell_cmp 'head -c 5000 big >/dev/full' 'seq 5000 > big; head -c 5000 big >/dev/full'
run_shell_cmp 'head -n 5000 big >/dev/full' 'seq 5000 > big; head -n 5000 big >/dev/full'
run_shell_cmp 'head big >/dev/full' 'seq 5000 > big; head big >/dev/full'

print_summary
