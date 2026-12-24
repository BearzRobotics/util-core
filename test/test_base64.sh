#!/bin/sh
# base64: differential tests against GNU base64 9.7; see basetests.sh.
UTIL="base64"
. "$(dirname "$0")/testlib.sh"
ENC_OPT=""
. "$(dirname "$0")/basetests.sh"
# "1_0" is not 10: the digit separators of Zig source are refused (MISC-021).
echo x > "$TEST_TMP/us"
run_cmp "-w 1_0" -w 1_0 "$TEST_TMP/us"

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
run_shell_cmp 'base64 -w 99999999999999999999 f' 'base64 -w 99999999999999999999 f'

print_summary
