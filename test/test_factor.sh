#!/bin/sh
# factor: differential tests against GNU factor 9.7 (C locale). Reference:
# GNU manual "factor invocation".
UTIL="factor"
. "$(dirname "$0")/testlib.sh"
W="$(mktemp -d)"; cd "$W"

printf "\n[ Small numbers ]\n"
n=0
while [ $n -le 300 ]; do run_cmp "factor $n" $n; n=$((n + 1)); done
run_cmp "-h small"          -h 360 1024 7 1 0 12
run_cmp "--exponents"       --exponents 360 2 4 8 9 27 100
run_cmp "several operands"  10 20 30 40 50
run_cmp "-- operands"       -- 12
run_cmp "-h no operand stdin" -h

printf "\n[ Word and 128-bit boundaries ]\n"
for v in 255 256 257 65535 65536 65537 4294967295 4294967296 4294967297 4294967311 \
         18446744073709551557 18446744073709551559 18446744073709551615 18446744073709551616 18446744073709551617 \
         9223372036854775807 9223372036854775808 9223372036854775783 \
         170141183460469231731687303715884105727 170141183460469231731687303715884105728 \
         340282366920938463463374607431768211455 340282366920938463463374607431768211454 \
         340282366920938463463374607431768211456 \
         340282366920938463463374607431768211297 ; do
    run_cmp "factor $v"     $v
    run_cmp "factor -h $v"  -h $v
done

printf "\n[ Products of primes ]\n"
for v in 1000000007 998244353 \
         998244353000000007 1000000007998244353 \
         1000003000009 1000033000289 \
         99999999977 99999999977999999999 \
         1000000007000000007 1000000007998244353000000007 \
         12345678901234567890123456789012345678 \
         123456789123456789123456789123456789 \
         2305843009213693951 4611686014132420609 \
         1180591620717411303424 1180591620717411303423 1180591620717411303425 \
         6766034201497653127 \
         36893488147419103232 36893488147419103231 \
         257 65537 6700417 67280421310721 \
         1000000016000000063 100000000000000000039; do
    run_cmp "factor $v"     $v
done
run_cmp "squares of primes" 1000000014000000049 9999999800000001 4294967311 18446744065119617025
run_cmp "cubes"             1000000021 8 27 125 343 1000000000000000000000000000
run_cmp "powers of two"     1 2 4 8 16 4294967296 18446744073709551616 170141183460469231731687303715884105728

printf "\n[ Beyond 128 bits ]\n"
for v in 99999999999999999999999999999999999999999 \
         123456789012345678901234567890 \
         1000000000000000000000000000000000000000 \
         2000000000000000000000000000000000000001 \
         115792089237316195423570985008687907853269984665640564039457584007913129639936 \
         100000000000000000000000000000000000000000000000000000000000000000000000000000; do
    run_cmp "factor $v"     $v
done

printf "\n[ Input forms ]\n"
for v in '+5' ' 7' '7 ' '00012' '000' '+0' '+' '-' '-3' '0x10' '1e3' '3.5' '' ' ' '12abc' 'abc' '1 2' '٣' '12-' '--' '١٢'; do
    run_cmp "operand '$v'"  -- "$v"
done
run_cmp "valid and invalid"    12 abc 15 -3 21
printf '10 20\n30\n' > in1;                 CMP_STDIN=in1 run_cmp "stdin lines"
printf '1 2  3\t4\n' > in2;                 CMP_STDIN=in2 run_cmp "stdin blanks"
printf '12\n\nx\n 6 \n' > in3;              CMP_STDIN=in3 run_cmp "stdin with bad token"
printf '' > in4;                            CMP_STDIN=in4 run_cmp "empty stdin"
printf '  \n\n  \n' > in5;                  CMP_STDIN=in5 run_cmp "blank stdin"
printf '77' > in6;                          CMP_STDIN=in6 run_cmp "stdin no newline"
printf '18446744073709551616 99999999999999999999999999999999999999999\n' > in7; CMP_STDIN=in7 run_cmp "stdin big"
printf '1\r\n2\r\n' > in8;                  CMP_STDIN=in8 run_cmp "stdin CRLF"
printf '+7 -7 7+\n' > in9;                  CMP_STDIN=in9 run_cmp "stdin signs"
seq 1 2000 > in10;                          CMP_STDIN=in10 run_cmp "stdin 1..2000"
CMP_STDIN=in1 run_cmp "operand beats stdin"  5
run_cmp "unknown option"       --bogus 5
run_cmp "-x"                   -x 5
run_cmp "-h attached"          -h5

printf "\n[ Random numbers ]\n"
# Seeded products of 1 to 5 random factors; awk keeps the values within 2^53,
# so larger products are composed from several smaller random numbers.
awk 'BEGIN { srand(61); for (i = 0; i < 150; i++) { n = 1 + int(rand() * 9007199254740991 / (1 + int(rand() * 1000000))); print n } }' > rnd1
for v in $(cat rnd1); do run_cmp "random $v" $v; done
awk 'BEGIN { srand(62); for (i = 0; i < 40; i++) { s = ""; l = 20 + int(rand() * 18); s = int(1 + rand() * 9); for (j = 1; j < l; j++) s = s int(rand() * 10); print s } }' > rnd2
for v in $(cat rnd2); do run_cmp "random digits $v" $v; done
rm -rf "$W"
printf "\n[ Hard numbers (elliptic curves) ]\n"
# GNU takes 1 to 10 seconds on these.
run_cmp "two primes of 56 bits"   3730307336511302782048693538225473
run_cmp "two primes of 60 bits"   878168027408054123292619920241879153
run_cmp "three primes of 52 bits" 29340773719600948574473222327944400201470347381
# GNU needs about a minute for 2^128+1 and does not finish the others.
run_expect "2^128+1" "340282366920938463463374607431768211457\n" "340282366920938463463374607431768211457: 59649589127497217 5704689200685129054721\n" 0 
run_expect "two primes of 64 bits" "290878740308766966138031022258981072429\n" "290878740308766966138031022258981072429: 16789950873655392269 17324573639174612641\n" 0
run_expect "two primes of 72 bits" "13099535057681391465538809086504178623186693\n" "13099535057681391465538809086504178623186693: 2858235753949610497217 4583084176866794172229\n" 0
run_expect "2^256+1" "115792089237316195423570985008687907853269984665640564039457584007913129639937\n" "115792089237316195423570985008687907853269984665640564039457584007913129639937: 1238926361552897 93461639715357977769163558199606896584051237541638188580280321\n" 0
run_expect "square of a 64-bit prime" "340282366920938461286658806734041124249\n" "340282366920938461286658806734041124249: 18446744073709551557 18446744073709551557\n" 0
run_expect "square of an 89-bit prime" "383123885216472214589586755549637256619304505646776321\n" "383123885216472214589586755549637256619304505646776321: 618970019642690137449562111 618970019642690137449562111\n" 0
run_expect "cube of a 64-bit prime" "6277101735386680703605810478201558575724398290789908405693\n" "6277101735386680703605810478201558575724398290789908405693: 18446744073709551557 18446744073709551557 18446744073709551557\n" 0

# Input is worked through as it arrives, in little memory.
n=$(yes '12' | (ulimit -v 200000; timeout 60 "$BIN_DIR/factor"  2>&1) | head -n 200000 | cksum)
g=$(yes '12' | LC_ALL=C timeout 60 "${GNU_BIN:-/usr/bin}/factor"  2>&1 | head -n 200000 | cksum)
if [ "$n" = "$g" ]; then PASS=$((PASS + 1)); echo "PASS endless input"; else FAIL=$((FAIL + 1)); echo "FAIL endless input: GNU $g, ours $n"; fi
first=$( (echo '12'; sleep 3) | timeout 2 "$BIN_DIR/factor"  2>/dev/null | head -n 1)
if [ -n "$first" ]; then PASS=$((PASS + 1)); echo "PASS a line is answered before the input ends"; else FAIL=$((FAIL + 1)); echo "FAIL no output before the end of input"; fi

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
run_shell_cmp 'factor <&-' 'factor <&-'
run_shell_cmp 'printf '\''12\0 13\t14'\'' | factor' 'printf '\''12\0 13\t14'\'' | factor'

print_summary
