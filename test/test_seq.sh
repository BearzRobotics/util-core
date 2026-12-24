#!/bin/sh
# seq: differential tests against GNU seq. Reference: GNU manual "seq
# invocation" (POSIX does not specify seq).
UTIL="seq"
. "$(dirname "$0")/testlib.sh"

printf "\n[ Integers ]\n"
for a in "1" "5" "0" "-1" "-3" "3 1" "1 5" "-2 2" "5 -1 1" "1 2 10" "1 3 10" "10 -3 -10" "2 2 3" "3 -1 1" "1 1 1" "7 7" "10 1" \
         "100000 100003" "99999999999 100000000002" "-5 -1 -20" "+3" "1 +2 9" "5."  ".5" "1 .5 3"; do
    run_cmp "seq $a" $a
done

printf "\n[ Decimals: exact steps and precision ]\n"
for a in "0 0.1 0.3" "1 0.1 1.3" "0 0.1 0.7" "0.1 0.1 0.9" "0 0.1 1" "1.5 0.5 3" "0.0 0.1 0.25" "-1 -0.5 -3" "0 0.25 1" \
         "1e-2 3e-2 .1" "1e-5 1e-5 3e-5" "1e2 1e2 3e2" "1 1e1 31" "0 .001 .005" "2.50 .5 4" "0.30 0.01 0.33" "1 0.3 2.5" "10 -0.5 8" "0 1e-3 3e-3"; do
    run_cmp "seq $a" $a
done

printf "\n[ -w equal width ]\n"
for a in "-w 8 10" "-w 1 10" "-w 1 3 1000" "-w 1 1000 1002" "-w 08 10" "-w 9 11" "-w 99 100" "-w 1e1 12" "-w 5 2 3" "-w 1 -1 -3" "-w -1 1" "-w -2 2" \
         "-w 8 0.5 10" "-w 0.5 10" "-w 1.5 3" "-w 0 0.1 0.5" "-w -5 -1 -12" "--equal-width 3 6"; do
    run_cmp "seq $a" $a
done

printf "\n[ -s separator ]\n"
run_cmp "-s,"             -s, 3
run_cmp "-s ', '"         -s ', ' 4
run_cmp "-s empty"        -s '' 3
run_cmp "--separator=:"   --separator=: 3
run_cmp "-s with -w"      -w -s: 8 10
run_cmp "-s multi-char"   -s '--' 1 3
run_cmp "-s one number"   -s, 1

printf "\n[ -f format ]\n"
for f in '%g' '%f' '%e' '%E' '%G' '%.2f' '%5.1f|' '%-6.1f|' '%+f' '% f' '%08.3f' '%.0f' '%#.0f' '%10.3e' '[%g]' '%f%%' '%%%f' 'x%fy' '%Lf' '%5g' '%.10g' '%03.0f' '%.3e'; do
    run_cmp "-f '$f'" -f "$f" 1 3
done
run_cmp "-f with step"       -f '%.2f' 0 0.25 1
run_cmp "-f big"             -f '%.0f' 99999999 99999999
run_cmp "-f exp values"      -f '%g' 1e5 1e5 4e5
run_cmp "--format="          --format='%03.0f' 8 10
run_cmp "-f and -w together" -f '%.1f' -w 1 3
run_cmp "-f attached"        -f%.2f 1 2
run_cmp "-f -s together"     -f '%.1f' -s ' ' 1 3

printf "\n[ Infinity, hex, exponent ]\n"
e=$(/usr/bin/seq inf 2>/dev/null | head -3); o=$("$BIN_DIR/seq" inf | head -3)
[ "$e" = "$o" ] && { PASS=$((PASS + 1)); echo "PASS seq inf (first 3)"; } || { FAIL=$((FAIL + 1)); echo "FAIL seq inf: [$e] [$o]"; }
e=$(/usr/bin/seq 5 inf | head -3); o=$("$BIN_DIR/seq" 5 inf | head -3)
[ "$e" = "$o" ] && { PASS=$((PASS + 1)); echo "PASS seq 5 inf (first 3)"; } || { FAIL=$((FAIL + 1)); echo "FAIL seq 5 inf"; }
e=$(/usr/bin/seq -- 10 -1 -inf | head -3); o=$("$BIN_DIR/seq" -- 10 -1 -inf | head -3)
[ "$e" = "$o" ] && { PASS=$((PASS + 1)); echo "PASS seq 10 -1 -inf (first 3)"; } || { FAIL=$((FAIL + 1)); echo "FAIL seq 10 -1 -inf"; }
run_cmp "exponent last"      1e1
run_cmp "hex operands"       0x1p3 0x1p3 0x1p5
run_cmp "hex last"           0x10
run_cmp "inf with step down" 1 -1 inf

printf "\n[ Errors ]\n"
run_cmp "no operands"
run_cmp "four operands"       1 2 3 4
run_cmp "zero increment"      1 0 3
run_cmp "zero increment 0.0"  1 0.0 3
run_cmp "not a number"        a
run_cmp "nan"                 nan
run_cmp "nan as last"         1 nan
run_cmp "bad second operand"  1 x 3
run_cmp "comma decimal"       1,5
run_cmp "invalid option"      -x 3
run_cmp "unrecognized long"   --nope 3
run_cmp "-f missing arg"      -f
run_cmp "format no directive" -f hello 3
run_cmp "format too many"     -f '%f%f' 3
run_cmp "format unknown d"    -f '%d' 3
run_cmp "format unknown i"    -f '%i' 3
run_cmp "format star"         -f '%*f' 3
run_cmp "format ends in %"    -f '%' 3
run_cmp "format %ll"          -f '%ll' 3
run_cmp "-- then number"      -- 3
run_cmp "negative via --"     -- -3 -1

printf "\n[ Large output ]\n"
e=$(/usr/bin/seq 1 200000 | cksum); o=$("$BIN_DIR/seq" 1 200000 | cksum)
[ "$e" = "$o" ] && { PASS=$((PASS + 1)); echo "PASS seq 1 200000 checksum"; } || { FAIL=$((FAIL + 1)); echo "FAIL large"; }
e=$(/usr/bin/seq -w 0.1 0.1 1000 | cksum); o=$("$BIN_DIR/seq" -w 0.1 0.1 1000 | cksum)
[ "$e" = "$o" ] && { PASS=$((PASS + 1)); echo "PASS seq -w 0.1 0.1 1000 checksum"; } || { FAIL=$((FAIL + 1)); echo "FAIL large decimals"; }

printf "\n[ Integer fast path boundaries ]\n"
run_cmp "i64 max-2 .. max"        9223372036854775805 9223372036854775807
run_cmp "i64 max-2 .. beyond"     9223372036854775805 9223372036854775810
run_cmp "i64 min .. min+2"        -9223372036854775808 -9223372036854775806
run_cmp "i64 min-1 .. min+1"      -9223372036854775809 -9223372036854775807
run_cmp "down to min"             -9223372036854775806 -1 -9223372036854775808
run_cmp "big step overflow"       9223372036854775800 5 9223372036854775807
run_cmp "big negative step"       -9223372036854775800 -5 -9223372036854775808
run_cmp "step larger than range"  1 100 50
run_cmp "single value"            5 1 5
run_cmp "empty ascending"         5 1 4
run_cmp "empty descending"        1 -1 2
run_cmp "negatives"               -5 3 5
run_cmp "powers of ten"           98 1 103
run_cmp "1e3 operands"            1e3 1e3 5e3
run_cmp "-s separator"            -s, 1 5
run_cmp "-s multi char"           -s ' | ' 8 12
run_cmp "-w small"                -w 8 12
run_cmp "-w negative"             -w -3 3
run_cmp "step 0"                  1 0 5
run_cmp "big count 100000 sum"    1 100000
r=$(ours 1 3000000 | md5sum); g=$(gnu 1 3000000 | md5sum)
[ "$r" = "$g" ] && { PASS=$((PASS+1)); echo "PASS 3000000 numbers identical"; } || { FAIL=$((FAIL+1)); echo "FAIL 3000000 numbers differ"; }
r=$(ours -s: -9999 7 99999 | md5sum); g=$(gnu -s: -9999 7 99999 | md5sum)
[ "$r" = "$g" ] && { PASS=$((PASS+1)); echo "PASS step 7 across zero identical"; } || { FAIL=$((FAIL+1)); echo "FAIL step 7 across zero differ"; }
for f in '%99999999999999999999f' '%.99999999999999999999f' 'x%.2147483647e'; do
    run_test_exit "too wide $f" -f "$f" 2
    [ -z "$(ours -f "$f" 2 2>/dev/null)" ] && { PASS=$((PASS+1)); echo "PASS no output for $f"; } || { FAIL=$((FAIL+1)); echo "FAIL output for $f"; }
done
z=0000000000
z50=$z$z$z$z$z
run_cmp "50 places"               1e-50 1e-50 3e-50
run_cmp "50 places -w"            -w 1e-50 1e-50 3e-50
run_cmp "50 places, negative -w"  -w -3e-50 1e-50 1e-50
run_cmp "151 places"              "0.$z50$z50${z50}1" "0.$z50$z50${z50}1" "0.$z50$z50${z50}3"
run_cmp "zero with 51 places"     "0.${z50}0" 1
run_cmp "zero, 51 places -w"      -w "0.${z50}0" 3
run_cmp "LAST with 50 places"     0 1 "2.$z50"
run_cmp "LAST tiny"               0 1 1e-50
run_cmp "step does not fit"       "0.${z50}0" 2 5

run_cmp "long precision %f"       -f %.30000f 3
run_cmp "long precision %e"       -f %.30000e 3

# "1_0" is not 10: the digit separators of Zig source are refused (MISC-021).
run_cmp "1_0" 1_0
run_cmp "1 1_0 20" 1 1_0 20

# A first number written -0 keeps its sign (MISC-033).
run_cmp "-0 first"               -0 1
run_cmp "-0.0 first"             -0.0 1
run_cmp "-0 with -w"             -w -0 10
run_cmp "-0.0 with -w"           -w -0.0 1 2
run_cmp "-0 counting down"       -0 -1 -2
run_cmp "-0 with -s"             -s, -0 2
run_cmp "-0 with -f"             -f '%.2f' -0.0 1
run_cmp "-0 as LAST"             1 -1 -0

printf "\n[ -f %%a, and long double precision ]\n"
for f in %a %A %.0a %.3a %.20a %#a %#.0a '%20a|' '%-20a|' %020a %+a '% a' 'x%Lay' %%%a; do
    run_cmp "seq -f $f" -f "$f" 1 1 3
done
for v in 0 -0 0.1 -1.5 255 1e300 1e-4900 1e4900 0xf.8p0 0xf.f8p0 0x8.8p0 0x9.8p0 0x1p-16445 0x1p-16390; do
    for f in %a %.0a %.1a %010a; do
        run_cmp "seq -f $f $v" -f $f -- $v 1 $v
    done
done
run_cmp "seq -f %a steps of 0.1" -f %a 0 0.1 0.5
run_cmp "seq -f %.20f 0.1"       -f %.20f 0 0.1 1
run_cmp "seq -f %.0f past 2^53"  -f %.0f 9007199254740992 1 9007199254740996
run_cmp "seq hex operands %g"    0x1p62 1 0x1p62
for a in "0x8 1 0xb" "8 0x1 11" "8 1 0xb" "0x8 11" "0x8.0 1 11" "8 0x1p0 11" "0x08 1 100" "1.5 0x1 10" "08 1 0x64" "0x1 0.25 2" "0x8.8 1 11" "1.50 1 0xa" "08 1 9" "1 009" "-05 1" "+05 1 7" ".5 1 2" "00.5 1 2" "010 1e0 11" "1. 2" "-0 2" "1.5e1 1 17" "1e-1 .1 .3" "100e-2 2" "1.250e2 1 127" "5 -1 -005"; do
    run_cmp "seq -w $a" -w $a
    run_cmp "seq $a" $a
done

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
run_shell_cmp 'seq 100000000000000000000000000000000000000000 100000000000000000000000000000000000000002 | head -5' 'seq 100000000000000000000000000000000000000000 100000000000000000000000000000000000000002 | head -5'
run_shell_cmp 'seq -w inf 1 inf | head -3' 'seq -w inf 1 inf | head -3'
run_shell_cmp 'seq 1e-5000 1 | head -c 100' 'seq 1e-5000 1 | head -c 100'
run_shell_cmp 'seq '\'' 1'\'' 2' 'seq '\'' 1'\'' 2'
run_shell_cmp 'seq 1.5' 'seq 1.5'
run_shell_cmp 'seq 1 1.5' 'seq 1 1.5'

printf "\n[ Rounding as long double does ]\n"
# Every case is cut off by head: rounding can make a sequence stand still.
for a in '1 18446744073709551616 4e19' '-w 1 18446744073709551616 4e19' '-w 18446744073709551614 18446744073709551617' \
         '100000000000000000000 -1 99999999999999999997' '-s ", " 18446744073709551615 18446744073709551618' \
         '10000000000000000000.5 1 10000000000000000003' '9223372036854775807.5 1 9223372036854775810' \
         '1e19 1 10000000000000000003' '0.000000000000000000000001 0.1 0.3' '0.1 0.1000000000000000000000001 0.5' \
         '1000000000000000000 3 1000000000000000010' '-10000000000000000000 -9999999999999999997' \
         '2725469497.7838925063 -68014958912.468283536 -4076026393.4629358473' '-1.9260434489857854073 -1.9260434489857854074' \
         '0.000003 -0.000001 0' '-72.8 2.6 -67.6' '-0.9 0.3 0.3' '-w -0.3 0.1 0.3' '-0.0 1 2' '-w -0 2' \
         '-f %.19f 0 0.000001 0.000003' '-f %.25f 0 0.000001 0.000003' '-f "<%.19f>" 0 0.000001 0.000003' \
         '-f %-25.19f 0 0.000001 0.000003' '-f %25.19f 0 0.000001 0.000003' '-f %.0f 0 0.6 1' '-f %a 0.1 0.1 0.5' \
         '-f %a 18.635120457652505159 18.635120457652505159'; do
    run_shell_cmp "seq $a" "seq $a | head -c 2000"
done

print_summary
