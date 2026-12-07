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

print_summary
