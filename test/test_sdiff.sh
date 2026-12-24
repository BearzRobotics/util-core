#!/bin/sh
# sdiff: differential tests against GNU sdiff 3.12 (C locale). References: GNU
# diffutils manual "Interactive Merging with sdiff".
# NPAIRS (default 60) sets how many generated pairs are run.
UTIL="sdiff"
. "$(dirname "$0")/testlib.sh"
# Both programs in one locale; test_quoting.sh covers the UTF-8 marks.
export LC_ALL=C
. "$(dirname "$0")/difflib.sh"
[ -n "$DIFF_BIN_DIR" ] && BIN_DIR="$DIFF_BIN_DIR"

W="$(mktemp -d)"; cd "$W"
printf 'a\nb\nc\nd\ne\n' > i1; printf 'a\nX\nc\nf\ne\ng\n' > i2
printf '1\n2\n3\n4\n5\n6\n7\n8\n9\n10\n11\n12\n' > o; printf '1\n2\nx\n4\n5\n6\n7\n8\n9\n10\ny\nz\n12\n' > n
printf 'a\tb\nlonglonglonglonglonglong\n' > t1; printf 'a\tc\nlonglonglonglonglongXXXXXXXXXX\n' > t2
printf 'a  b\nc d\n' > w1; printf 'a b\nc   d\n' > w2
printf 'Hello\nWORLD\n' > c1; printf 'hello\nworld\n' > c2
printf 'a\n\nb\n\n' > s1; printf 'a\n\nc\nd\n\n' > s3
printf 'a\nb' > m1; printf 'a\nc' > m2
: > empty

printf "\n[ Listing ]\n"
for p in i1,i2 o,n t1,t2 w1,w2 c1,c2 s1,s3 m1,m2 empty,o o,empty empty,empty i1,i1 o,o; do
    a=${p%,*}; b=${p#*,}
    for f in "" -s -l "-s -l" -t "-w 40" "-w 20" "-w 31" "-w 130 -t" "-w 5" "-i" "-b" "-W" "-E" "-Z" "-B" "-d" "-H" "--tabsize=4" "--tabsize=4 -w 50" "--width=60" "--left-column" "--suppress-common-lines" "--ignore-case" "--strip-trailing-cr" "-a" "-I 1" "-I '^a'" "--expand-tabs --tabsize=3 -w 41"; do
        eval run_cmp \"sdiff $f $a $b\" $f $a $b
    done
done

printf "\n[ Option handling and errors ]\n"
for args in "i1" "i1 i2 o" "-x i1 i2" "-w 0 i1 i2" "-w x i1 i2" "--tabsize=0 i1 i2" "--tabsize=x i1 i2" "nonex i2" "i1 nonex" "--bogus" "--diff-program=nonexist i1 i2"; do
    eval run_cmp \"sdiff $args\" $args
done
CMP_STDIN="$W/i1"
run_cmp "stdin first" - i2
run_cmp "stdin second" i2 -
unset CMP_STDIN

printf "\n[ Interactive merge (-o) ]\n"
SETUP="printf 'a\nb\nc\nd\ne\n' > i1; printf 'a\nX\nc\nf\ne\ng\n' > i2; printf '1\n2\n3\n' > p; printf '1\n9\n3\n' > q"
mkans() { printf "$1" > "$W/ans"; TREE_STDIN="$W/ans"; TREE_CONTENT=1; export TREE_CONTENT; }
for ans in 'l\nl\nl\n' 'r\nr\nr\n' 'l\nr\nl\n' 'r\nl\nr\n' 'q\n' 'l\nq\n' 'x\nl\nl\nl\n' 's\nl\nl\nr\n' 'v\nl\nl\nl\n' '  l\nl\nl\n' 'll\nl\nl\nl\n' '1\n2\n1\n' 'l\n' '' 's\nv\nl\nr\nl\n' 'l\n\nr\nl\n' 'S\nl\nl\nl\n' 'L\nl\nl\nl\n'; do
    mkans "$ans"
    run_tree "sdiff -o answers [$(printf "$ans" | tr '\n' ' ')]" "$SETUP" -o out i1 i2
    run_tree "sdiff -o -s answers [$(printf "$ans" | tr '\n' ' ')]" "$SETUP" -s -o out i1 i2
done
mkans 'l\n'
run_tree "sdiff -o identical" "$SETUP" -o out i1 i1
run_tree "sdiff -o one hunk" "$SETUP" -o out p q
mkans 'r\n'
run_tree "sdiff -o one hunk right" "$SETUP" -o out p q
mkans 'el\n'
EDSETUP="$SETUP; printf '#!/bin/sh\nsed s/^/E:/ \"\$1\" > \"\$1.n\" && mv \"\$1.n\" \"\$1\"\n' > ed.sh; chmod +x ed.sh"
for e in el er eb e ed e1 e2; do
    mkans "$e\nl\nl\nl\n"
    EDITOR="$W/edit.sh"
    printf '#!/bin/sh\nsed s/^/E:/ "$1" > "$1.n" && mv "$1.n" "$1"\n' > "$W/edit.sh"; chmod +x "$W/edit.sh"
    export EDITOR
    run_tree "sdiff -o EDITOR $e" "$SETUP" -o out i1 i2
    unset EDITOR
done
unset TREE_STDIN TREE_CONTENT

printf "\n[ Interactive merge: multi-line and empty ranges ]\n"
SETUP2="printf 'a\nb\nc\nd\ne\n' > p1; printf 'a\nX\nY\nZ\nd\ne\n' > p2; printf 'a\nd\ne\n' > q2; printf 'a\nb\nc' > s1; printf 'a\nX\nc' > s2; printf 'x\ny\n' > u1; printf 'x\nY\ny\nz\n' > u2"
printf '#!/bin/sh\nsed s/^/E:/ "$1" > "$1.n" && mv "$1.n" "$1"\n' > "$W/edit.sh"; chmod +x "$W/edit.sh"
EDITOR="$W/edit.sh"; export EDITOR
for pr in "p1 p2" "p1 q2" "q2 p1" "s1 s2" "u1 u2"; do
    for e in ed eb el er e e1 e2 'e d' 'e  l' 'ed\ned\ned' 'l' 'er' 'q'; do
        mkans "$e\nl\nr\nl\n"
        run_tree "sdiff -o [$e] $pr" "$SETUP2" -o out $pr
    done
done
unset EDITOR TREE_STDIN TREE_CONTENT

printf "\n[ --diff-program ]\n"
printf '#!/bin/sh\nexec /usr/bin/diff "$@"\n' > wrapdiff; chmod +x wrapdiff
printf '#!/bin/sh\necho "ARGS: $*"; exit 1\n' > argsprog; chmod +x argsprog
for args in "--diff-program=./wrapdiff i1 i2" "--diff-program=./wrapdiff -s -l -w 50 i1 i2" "--diff-program=./argsprog -i -w 40 -s -B -I x -t --tabsize=4 -Z -E -W -b -a -d -H --strip-trailing-cr i1 i2" "--diff-program=./nonexistent i1 i2" "--diff-program=diff i1 i2"; do
    eval run_cmp \"sdiff $args\" $args
done
mkans 'l\nr\nl\n'
run_tree "sdiff -o --diff-program" "$SETUP" --diff-program=/usr/bin/diff -o out i1 i2
run_tree "sdiff -o --diff-program missing" "$SETUP" --diff-program=/nonexistent -o out i1 i2
unset TREE_STDIN TREE_CONTENT

printf "\n[ Help ]\n"
help_cmp_diffutils

printf "\n[ Generated pairs ]\n"
NPAIRS="${NPAIRS:-60}"
START=$PASS; F0=$FAIL
i=0
while [ $i -lt "$NPAIRS" ]; do
    i=$((i + 1))
    awk -v seed=$i 'BEGIN { srand(seed); n = int(rand() * 40); pe = 0.05 + rand() * 0.25;
        for (k = 0; k < n; k++) a[k] = "line" int(rand() * 6) (rand() < 0.1 ? "\twith tab" : "");
        m = 0;
        for (k = 0; k < n; k++) { r = rand(); if (r < pe / 3) continue; if (r < 2 * pe / 3) b[m++] = "new" int(rand() * 4); if (r < pe) { b[m++] = "chg" int(rand() * 4); continue; } b[m++] = a[k]; }
        for (k = 0; k < n; k++) printf "%s\n", a[k] > "g1";
        for (k = 0; k < m; k++) printf "%s\n", b[k] > "g2"; close("g1"); close("g2") }'
    [ -f g1 ] || : > g1
    [ -f g2 ] || : > g2
    for f in "" -s -l -t "-w 60" "-w 41 -l" "-b" "-i" "-B"; do
        run_cmp "gen $i sdiff $f" $f g1 g2
    done
    rm -f g1 g2
done
GENPASS=$((PASS - START)); GENFAILS=$((FAIL - F0))
printf "\nGenerated pairs: %d/%d agree with GNU sdiff\n" "$GENPASS" "$((GENPASS + GENFAILS))"

# The copy given to the editor is private, and a signal does not leave it
# behind (VIEW-016). Interrupt is the editor's: sdiff goes on, as GNU does.
mkdir "$TEST_TMP/ed"; printf 'a\n' > "$TEST_TMP/s1"; printf 'b\n' > "$TEST_TMP/s2"
for sig in none INT HUP QUIT TERM; do
    cat > "$TEST_TMP/editor.sh" <<EOT
#!/bin/sh
stat -c %a "\$1" > "$TEST_TMP/mode"
[ $sig = none ] || kill -$sig \$PPID
EOT
    chmod +x "$TEST_TMP/editor.sh"
    for who in gnu ours; do
        rm -f "$TEST_TMP/mode"
        # (In a subshell: its report of a death by signal is not wanted.)
        (printf 'eb\nq\n' | (umask 022; EDITOR="$TEST_TMP/editor.sh" TMPDIR="$TEST_TMP/ed" $who -o "$TEST_TMP/merged" "$TEST_TMP/s1" "$TEST_TMP/s2")) >/dev/null 2>&1
        eval "got_$who=\"status $? mode $(cat "$TEST_TMP/mode") left $(ls "$TEST_TMP/ed" | wc -l)\""
        rm -f "$TEST_TMP/ed/"*
    done
    if [ "$got_gnu" = "$got_ours" ]; then PASS=$((PASS + 1)); echo "PASS editor copy, signal $sig"
    else FAIL=$((FAIL + 1)); echo "FAIL editor copy, signal $sig: GNU $got_gnu, ours $got_ours"; fi
done

# A tab size past any size is refused, as GNU refuses it (VIEW-015).
printf 'a\nb\n' > "$TEST_TMP/big1"; printf 'a\nc\n' > "$TEST_TMP/big2"
for o in "--tabsize=99999999999999999999" "-s --tabsize=99999999999999999999" "--tabsize=9223372036854775807"; do
    run_cmp "huge $o" $o "$TEST_TMP/big1" "$TEST_TMP/big2"
done

# A directory stands for the file of the same name in it, without -o too
# (VIEW-017).
mkdir sddir; cp i1 sddir/i2
run_cmp "DIR FILE"               sddir i2
run_cmp "FILE DIR"               i2 sddir

# `-` named twice, and every missing operand is reported (issue 7, H29, E15).
I=$(mktemp -d); printf 'a\nb\n' > "$I/in"; printf 'a\nc\n' > "$I/y"; : > "$I/ok"
for args in '- -' '-s - -' '-o out - -' 'n1 n2'; do
    for how in pipe file; do
        if [ $how = pipe ]; then
            exp=$( cd "$I" && cat in | { LC_ALL=C gnu $args 2>&1; echo "status $?"; } )
            act=$( cd "$I" && cat in | { LC_ALL=C ours $args 2>&1; echo "status $?"; } )
        else
            exp=$( cd "$I" && { LC_ALL=C gnu $args 2>&1; echo "status $?"; } < in )
            act=$( cd "$I" && { LC_ALL=C ours $args 2>&1; echo "status $?"; } < in )
        fi
        exp=$(printf '%s' "$exp" | sed "s#${GNU_BIN:-/usr/bin}/##g")
        if [ "$exp" = "$act" ]; then PASS=$((PASS + 1)); echo "PASS stdin $how: $args"
        else FAIL=$((FAIL + 1)); echo "FAIL stdin $how: $args"; echo "     GNU : $exp"; echo "     OURS: $act"; fi
    done
done
rm -rf "$I"

print_summary
[ "$FAIL" -eq 0 ]
