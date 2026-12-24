#!/bin/sh
# sum: differential tests against GNU sum 9.7 (C locale). Reference: GNU
# manual "sum invocation".
UTIL="sum"
. "$(dirname "$0")/testlib.sh"
H="$(mktemp -d)"; cd "$H"
printf 'hello\n' > a
printf 'world' > 'b c'
printf '' > empty
mkdir -p dir
head -c 1000000 /dev/urandom > rnd
for n in 1 255 256 511 512 513 1023 1024 1025 2047 2048 2049 65535 65536 65537; do head -c $n /dev/urandom > "len$n"; done
printf '\377\377\377\377' > ff
head -c 70000 /dev/zero | tr '\0' '\377' > manyff
for o in "" -r -s --sysv "-r -s" "-s -r" -rs -sr; do
    run_cmp "a $o"               $o a
    run_cmp "two files $o"       $o a 'b c'
    run_cmp "empty $o"           $o empty
    run_cmp "ff $o"              $o ff
    run_cmp "manyff $o"          $o manyff
    run_cmp "1 MB $o"            $o rnd
    for n in 1 255 256 511 512 513 1023 1024 1025 2047 2048 2049 65535 65536 65537; do
        run_cmp "len$n $o"       $o len$n
    done
    run_cmp "missing $o"         $o nonexistent
    run_cmp "directory $o"       $o dir
    CMP_STDIN=a run_cmp "stdin $o"          $o
    CMP_STDIN=a run_cmp "stdin - $o"        $o -
    CMP_STDIN=a run_cmp "stdin and file $o" $o - a
done
run_cmp "unknown option"         -x a
run_cmp "--bogus"                --bogus a
run_cmp "-- operand"             -- a
run_cmp "--sysv=x"               --sysv=x a
rm -rf "$H"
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
run_shell_cmp 'sum "no such"' 'sum "no such"'
run_shell_cmp 'sum "a'\''b"' 'sum "a'\''b"'
run_shell_cmp 'sum "$(printf '\''x\ny'\'')"' 'sum "$(printf '\''x\ny'\'')"'
run_shell_cmp 'sum <&-' 'sum <&-'

print_summary
