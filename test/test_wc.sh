#!/bin/sh
UTIL="wc"
. "$(dirname "$0")/testlib.sh"

W="$(mktemp -d)"
printf "hello world\nfoo bar baz\nline three\n" > "$W/text"
printf 'a\tbb\t\tc\n12345678\t9\nx\rlonger than that\ry\nff\fnext\fz\nbs\bover\nctl\001\002\033[1m\177 end\n' > "$W/layout"

printf "\n[ Basic counts ]\n"
for o in "" -l -w -c -m -L; do
    run_cmp "text ${o:-default}"     $o "$W/text"
done
for o in "" -w -m -L -lwmcL; do
    run_cmp "tabs and control bytes ${o:-default}" $o "$W/layout"
done

printf "\n[ Multiple files ]\n"
run_cmp "multiple files with total"  "$W/text" "$W/text"

printf "\n[ Column width (GNU compute_number_width) ]\n"
head -c 123456 /dev/zero > "$W/zeros"
CMP_STDIN="$W/zeros" run_cmp "stdin is a regular file (width 6)"
CMP_STDIN="$W/zeros" run_cmp "'-' operand plus file"          - "$W/text"
CMP_STDIN="$W/zeros" run_cmp "/dev/null forces width 7"       "$W/text" /dev/null
CMP_STDIN="$W/zeros" run_cmp "missing file ignored for width" "$W/nonexistent" "$W/text"
e=$(cat "$W/zeros" | LC_ALL=C gnu 2>&1; echo "rc=$?"); a=$(cat "$W/zeros" | LC_ALL=C ours 2>&1; echo "rc=$?")
[ "$e" = "$a" ] && { PASS=$((PASS + 1)); echo "PASS pipe stdin width 7"; } || { FAIL=$((FAIL + 1)); printf "FAIL pipe stdin\n     GNU : %s\n     OURS: %s\n" "$e" "$a"; }

printf "\n[ Fast paths: -l, -lc, -c ]\n"
awk 'BEGIN { for (i = 0; i < 20000; i++) print "line " i " \t of text" }' > "$W/big"
printf 'no newline at end' > "$W/nonl"
printf '\n\n\n' > "$W/blank"
printf 'a\r\nb\rc\fd\0e\n' > "$W/ctl"
head -c 100003 /dev/urandom > "$W/rand"
: > "$W/empty"
for f in big nonl blank ctl empty; do
    for o in -l -c -lc -cl -lw -lm -lL --lines --bytes; do
        run_cmp "$f $o"      $o "$W/$f"
    done
done
# Random bytes: -w and -m differ from GNU's C locale by design (see wc.zig).
for o in -l -c -lc --lines --bytes; do
    run_cmp "rand $o"        $o "$W/rand"
done
run_cmp "-l several files"   -l "$W/big" "$W/nonl" "$W/blank"
run_cmp "-c several files"   -c "$W/big" "$W/nonl" "$W/empty"
run_cmp "-lc missing file"   -lc "$W/nonexistent" "$W/big"
run_cmp "-c a directory"     -c "$W"
run_cmp "wc a directory"     "$W"
run_cmp "-l dir and file"    -l "$W" "$W/big"
run_cmp "-c /proc file"      -c /proc/self/status
CMP_STDIN="$W/big" run_cmp "-l stdin file"   -l
CMP_STDIN="$W/big" run_cmp "-c stdin file"   -c
CMP_STDIN="$W/big" run_cmp "-c explicit -"   -c -
# Counting must not depend on where the 64 KiB read chunks split the data.
for n in 65535 65536 65537 131072 131073; do
    head -c $n /dev/zero | tr '\0' '\n' > "$W/split$n"
    run_cmp "newlines only, $n bytes -l" -l "$W/split$n"
    run_cmp "newlines only, $n bytes -lc" -lc "$W/split$n"
done
printf "\n[ --total ]\n"
printf 'ccc ddd eee\nf\n' > "$W/two"
for t in auto always only never al on bogus a ""; do
    run_cmp "--total=$t two files"  "--total=$t" "$W/text" "$W/two"
    run_cmp "--total=$t one file"   "--total=$t" "$W/text"
done
run_cmp "--total separate argument"  --total always -l "$W/text"
run_cmp "--tot=only"                 --tot=only -c "$W/text" "$W/two"
run_cmp "--total=only missing file"  --total=only "$W/text" "$W/nonexistent"
CMP_STDIN="$W/two" run_cmp "--total=always stdin"  --total=always

printf "\n[ --files0-from ]\n"
printf '%s\0%s\0' "$W/text" "$W/two"            > "$W/l"
printf '%s\0%s' "$W/text" "$W/two"              > "$W/l.noend"
printf '%s\0\0%s\0\0' "$W/text" "$W/two"        > "$W/l.empty-name"
printf '\0'                                     > "$W/l.only-empty"
printf '%s\0' "$W/text"                         > "$W/l.one"
printf '%s\0%s\0' "$W/nonexistent" "$W/text"    > "$W/l.missing"
printf -- '-\0%s\0' "$W/text"                   > "$W/l.dash"
printf '%s\0%s\0' "$W" "$W/text"                > "$W/l.dir"
: > "$W/l.none"
for l in l l.noend l.empty-name l.only-empty l.one l.missing l.dir l.none; do
    run_cmp "list $l"             --files0-from="$W/$l"
    run_cmp "list $l -l"          -l --files0-from="$W/$l"
    run_cmp "list $l --total=only" --total=only --files0-from="$W/$l"
    CMP_STDIN="$W/$l" run_cmp "list $l on stdin"  --files0-from=-
done
CMP_STDIN="$W/two" run_cmp "'-' in a list file reads stdin"  --files0-from="$W/l.dash"
CMP_STDIN="$W/l.dash" run_cmp "'-' in a list from stdin"     --files0-from=-
run_cmp "list that is missing"      --files0-from="$W/nonexistent"
run_cmp "list that is a directory"  --files0-from="$W"
run_cmp "list and an operand"       --files0-from="$W/l" "$W/text"
for l in l l.empty-name l.dash; do
    e=$(cat "$W/$l" | LC_ALL=C gnu --files0-from=- 2>&1 | sed 's/^[^ ]*wc:/wc:/'; echo)
    a=$(cat "$W/$l" | LC_ALL=C ours --files0-from=- 2>&1 | sed 's/^[^ ]*wc:/wc:/'; echo)
    [ "$e" = "$a" ] && { PASS=$((PASS + 1)); echo "PASS list $l through a pipe"; } || { FAIL=$((FAIL + 1)); printf "FAIL list %s through a pipe\n     GNU : %s\n     OURS: %s\n" "$l" "$e" "$a"; }
done

printf "\n[ Names and ordering ]\n"
printf 'x y\n' > "$W/new
line"
run_cmp "newline in a name"     "$W/new
line"
run_cmp "empty name"            ""
run_cmp "empty name and file"   "" "$W/text"
e=$(LC_ALL=C gnu "$W/text" "$W/nonexistent" "$W/two" 2>&1 | sed 's/^[^ ]*wc:/wc:/'); a=$(LC_ALL=C ours "$W/text" "$W/nonexistent" "$W/two" 2>&1 | sed 's/^[^ ]*wc:/wc:/')
[ "$e" = "$a" ] && { PASS=$((PASS + 1)); echo "PASS diagnostics stay in input order"; } || { FAIL=$((FAIL + 1)); printf "FAIL order\n     GNU : %s\n     OURS: %s\n" "$e" "$a"; }
rm -rf "$W"

# sysfs says one page for a file holding a few bytes.
for f in /sys/kernel/mm/transparent_hugepage/enabled /sys/devices/system/cpu/online; do
    [ -r "$f" ] && run_cmp "-c $f" -c "$f"
done

# A UTF-8 locale: words, characters and widths; and bytes in the C locale.
n=0
for text in 'a\377b' '\377' 'a \001 b' 'a\302\205b' 'a\302\240b' 'a\342\201\240b' 'a\342\200\213b' \
    'a\343\200\200b' 'e\314\201' '\360\237\230\200' '\355\240\200' '\346\227\245\346\234\254 \303\251\n' 'a\240b' 'ab\rcdef' '\303'; do
    n=$((n + 1))
    printf "$text" > "$TEST_TMP/utf$n"
    CMP_LOCALE=C.UTF-8 run_cmp "UTF-8 $text" -lwmcL "$TEST_TMP/utf$n"
    run_cmp "C locale $text" -lwmcL "$TEST_TMP/utf$n"
done
# characters cut by the end of a read
awk 'BEGIN { for (i = 0; i < 60000; i++) printf "\346\227\245\303\251 " }' > "$TEST_TMP/long"
CMP_LOCALE=C.UTF-8 run_cmp "UTF-8 across reads" -lwmcL "$TEST_TMP/long"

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
run_shell_cmp 'wc "no such"' 'wc "no such"'
run_shell_cmp 'wc "a'\''b"' 'wc "a'\''b"'
run_shell_cmp 'wc "$(printf '\''x\ny'\'')"' 'wc "$(printf '\''x\ny'\'')"'
run_shell_cmp 'wc <&-' 'wc <&-'
run_shell_cmp 'wc - <&-' 'wc - <&-'
run_shell_cmp 'wc f >/dev/full' 'wc f >/dev/full'
run_shell_cmp 'wc f >&-' 'wc f >&-'
run_shell_cmp 'wc sub' 'wc sub'

print_summary
