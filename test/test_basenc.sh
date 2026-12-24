#!/bin/sh
# basenc: differential tests against GNU basenc 9.7, once per encoding; see basetests.sh.
UTIL="basenc"
TD="$(cd "$(dirname "$0")" && pwd)"
. "$TD/testlib.sh"
for ENC_OPT in --base64 --base64url --base32 --base32hex --base16 --base2msbf --base2lsbf --z85; do
    printf "\n##### basenc %s #####\n" "$ENC_OPT"
    . "$TD/basetests.sh"
done
printf "\n[ basenc option errors ]\n"
run_cmp "no encoding"          /dev/null
run_cmp "no encoding -d"       -d /dev/null
run_cmp "two encodings"        --base64 --base32 /dev/null
printf "\n[ --base58 (coreutils 9.12) ]\n"
run_expect "encode"                'Hello World!'                  '2NEpo7TZRRrLZSi2U\n' 0 --base58
run_expect "decode"                '2NEpo7TZRRrLZSi2U'             'Hello World!'        0 --base58 -d
run_expect "decode ignoring junk"  '&2NEpo7TZRRrLZSi2U\n'          'Hello World!'        0 --base58 -d -i
run_expect "decode junk"           '&2NEpo7TZRRrLZSi2U'            ''                    1 --base58 -d
run_expect "leading zero bytes"    '\0000\0000\0050\0177\0264\0315' '11233QC4\n'         0 --base58
run_expect "leading ones"          '11233QC4'                      '\0000\0000\0050\0177\0264\0315' 0 --base58 -d
run_expect "one zero byte"         '\0000'                         '1\n'                 0 --base58
run_expect "a one"                 '1'                             '\0000'               0 --base58 -d
run_expect "trailing zero byte"    '1\0000'                        '4jH\n'               0 --base58
run_expect "decode trailing zero"  '4jH\n'                         '1\0000'              0 --base58 -d
run_expect "empty"                 ''                              ''                    0 --base58
run_expect "empty decode"          ''                              ''                    0 --base58 -d
run_expect "wrap"                  'Hello World!'                  '2NEpo7TZ\nRRrLZSi2\nU\n' 0 --base58 -w8
run_expect "no wrap"               'Hello World!'                  '2NEpo7TZRRrLZSi2U'   0 --base58 -w0
head -c 3000 /dev/urandom > "$TEST_TMP/r"
if [ "$(ours --base58 "$TEST_TMP/r" | ours --base58 -d | cksum)" = "$(cksum < "$TEST_TMP/r")" ]; then
    PASS=$((PASS + 1)); echo "PASS base58 round trip of 3000 random bytes"
else
    FAIL=$((FAIL + 1)); echo "FAIL base58 round trip of 3000 random bytes"
fi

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
run_shell_cmp 'basenc --base16 -w 99999999999999999999 f' 'basenc --base16 -w 99999999999999999999 f'

print_summary
