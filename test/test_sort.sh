#!/bin/sh
# sort: differential tests against GNU sort (C locale). References: GNU manual
# "sort invocation"; POSIX.1-2024 sort. Not covered (not implemented): -R and
# --debug.
UTIL="sort"
. "$(dirname "$0")/testlib.sh"

W="$(mktemp -d)"; cd "$W"
printf 'banana\napple\ncherry\ndate\nApple\nbanana\n' > words
printf '10\n9\n100\n2\n20\n-5\n-50\n0\n-0\n007\n' > nums
printf '1.5\n1.25\n-1.5\n.5\n-.5\n1.\n10.0\n1e3\n+7\n abc\n\n   12\n1,000\n' > fnums
printf '2K\n1G\n1023M\n5\n1.5K\n-3K\n0\n10k\n1T\n3P\n\nx\n0K\n-0K\n' > human
printf 'b 2\na 10\nc 1\nb 1\na 2\n' > kv
printf 'Mar\nfeb\nJAN\njanuary\nDec\nxyz\n\n  apr\nMAY x\nsep\nOct\nnov\naug\njul\njun\n' > months
printf 'b:2:x\na:10:y\nc:1:z\nb:1:w\n::\na:2\n' > colon
printf '  lead\nlead\n\tlead\n lead  two\nz\n' > blanks
printf 'a-b\na b\nab\na_b\nA1\na1\n!x\nx!\n' > punct
printf 'zeta\nalpha\x01beta\nalpha beta\nalphabeta\n' > ctrl
printf '3\n1\n2\n1\n3\n' > dup
printf 'a\nb\nc\n' > sorted
printf 'a\0c\0b\0' > nul
printf 'no newline' > nonl
printf 'x\n' > one
: > empty
printf '0x10\n0x2\n1e2\n-inf\ninf\nnan\n5\nabc\n0x1p3\n1e-2\n 3\n+5\n-0\n0\n' > gnum
printf 'ab\nAB\naB\nba\nBA\n_a\n' > cases
printf '1.5 a\n1.50 b\n1.5 c\n01.5 d\n1.4 e\n' > ties

printf "\n[ Default and ordering options ]\n"
for o in "" -r -u -ru -f -fr -fu -d -di -i -b -s -sr -su; do
    run_cmp "words $o"        $o words
    run_cmp "punct $o"        $o punct
    run_cmp "cases $o"        $o cases
    run_cmp "ctrl $o"         $o ctrl
    run_cmp "blanks $o"       $o blanks
done
run_cmp "empty"               empty
run_cmp "single"              one
run_cmp "no trailing newline" nonl
run_cmp "two files"           words kv
run_cmp "dup -u"              -u dup
run_cmp "stdin"               -
CMP_STDIN=words run_cmp "stdin default" -
CMP_STDIN=words run_cmp "stdin implicit"
CMP_STDIN=words run_cmp "stdin and file" - dup
CMP_STDIN=words run_cmp "file and stdin" dup -
CMP_STDIN=words run_cmp "-- operand" -- words

printf "\n[ Numeric -n -g -h -M ]\n"
for o in -n -nr -nu -g -gr -gu -h -hr -hu -M -Mr -Mu; do
    run_cmp "nums $o"         $o nums
    run_cmp "fnums $o"        $o fnums
    run_cmp "human $o"        $o human
    run_cmp "months $o"       $o months
    run_cmp "gnum $o"         $o gnum
done
run_cmp "-n ties stable order"    -n ties
run_cmp "-n -s ties"              -n -s ties
run_cmp "-n -u ties"              -n -u ties
run_cmp "--numeric-sort"          --numeric-sort nums
run_cmp "--general-numeric-sort"  --general-numeric-sort gnum
run_cmp "--human-numeric-sort"    --human-numeric-sort human
run_cmp "--month-sort"            --month-sort months
run_cmp "--sort=numeric"          --sort=numeric nums
run_cmp "--sort=general"          --sort=general gnum
run_cmp "--sort=human"            --sort=human human
run_cmp "--sort=month"            --sort=month months
run_cmp "--sort=n (abbrev)"       --sort=n nums
run_cmp "--sort=bad"              --sort=bad nums

printf "\n[ Keys ]\n"
for k in -k1 -k2 -k2n -k2,2n -k2,2nr -k1,1 -k1,1r -k1.2 -k1.2,1.3 -k2.1,2.1 -k3 -k1,2 -k1n,2 -k1,1 -k1b -k2b,2b -k5 -k2.5 -k1.1,1.1; do
    run_cmp "kv $k"           $k kv
    run_cmp "kv -s $k"        -s $k kv
    run_cmp "kv -u $k"        -u $k kv
    run_cmp "blanks $k"       $k blanks
done
for t in : ' ' a '\0'; do
    for k in -k1 -k2 -k2n -k2,2 -k3 -k1,2 -k2.2 -k2,3 -k1.2,2.1; do
        run_cmp "colon -t'$t' $k"   -t "$t" $k colon
    done
done
run_cmp "two keys -k1,1 -k2n"         -k1,1 -k2n kv
run_cmp "two keys -k2n -k1"           -k2n -k1 kv
run_cmp "two keys -k1,1r -k2,2n"      -k1,1r -k2,2n kv
run_cmp "three keys"                  -k1,1 -k2,2n -k1 kv
run_cmp "global -n key inherits"      -n -k2 kv
run_cmp "global -n key own letter"    -n -k2,2 -k1,1r kv
run_cmp "global -r inherited"         -r -k2n kv
run_cmp "global -r with key r"        -r -k2nr kv
run_cmp "global -b -k"                -b -k2 blanks
run_cmp "key b modifiers"             -k2b,2b blanks
run_cmp "key letters override global" -n -k1,1f kv
run_cmp "-k 2 (separate arg)"         -k 2 kv
run_cmp "--key=2n"                    --key=2n kv
run_cmp "--key 2n"                    --key 2n kv
run_cmp "--field-separator=:"         --field-separator=: -k2n colon
run_cmp "-t: -k2n,2"                  -t: -k2n,2 colon
run_cmp "-k end before start"         -k2,1 kv
run_cmp "-k2.0 end char 0"            -k2,2.0 kv
run_cmp "-k1.3 past end"              -k1.9 kv
run_cmp "key with -f"                 -k1f cases
run_cmp "key with -d"                 -k1d punct
run_cmp "key with -i"                 -k1i ctrl
run_cmp "-M key"                      -k1M months
run_cmp "-h key"                      -k1h human
run_cmp "-g key"                      -k1g gnum

printf "\n[ Key and option errors ]\n"
for k in -k0 -kx -k1.0 -k1,0 -k1.x -k1,x -k1q -k1,2q -k -k1,2,3 -k1.2.3 "-k 1n,2q" ; do
    run_cmp "error $k"        $k kv
done
run_cmp "-nd incompatible"    -nd kv
run_cmp "-gn incompatible"    -gn kv
run_cmp "-nM incompatible"    -nM kv
run_cmp "-ni incompatible"    -ni kv
run_cmp "-k1nd incompatible"  -k1nd kv
run_cmp "-t multi char"       -t ab kv
run_cmp "-t empty"            -t '' kv
run_cmp "-t twice different"  -t: -t, kv
run_cmp "-t twice same"       -t: -t: colon
run_cmp "-x"                  -x kv
run_cmp "--bogus"             --bogus kv
run_cmp "-S abc"              -S abc kv
run_cmp "-S 10"               -S 10 kv
run_cmp "-S 1M"               -S 1M kv
run_cmp "-S 10%"              -S 10% kv
run_cmp "-S b"                -S b kv
run_cmp "--parallel=0"        --parallel=0 kv
run_cmp "--parallel=2"        --parallel=2 kv
run_cmp "--parallel=x"        --parallel=x kv
run_cmp "--batch-size=1"      --batch-size=1 kv
run_cmp "--batch-size=4"      --batch-size=4 kv
run_cmp "-T /tmp"             -T /tmp kv
run_cmp "missing file"        nonexistent
run_cmp "missing among good"  words nonexistent
run_cmp "directory"           .
run_cmp "--output= no arg"    --output
run_cmp "-o bad dir"          -o /nonexistent/x words

printf "\n[ -z, -o, --files0-from ]\n"
run_cmp "-z"                  -z nul
run_cmp "-z -r"               -z -r nul
run_cmp "-z on text"          -z words
run_cmp "--zero-terminated"   --zero-terminated nul
printf 'a\nb\0a\nc\0a\nb\0' > nulnl
run_cmp "-z newlines in records" -z nulnl
run_cmp "-z -u"               -z -u nulnl
run_cmp "-z -k2 newline fields" -z -k2 nulnl
printf 'words\0kv\0' > list0
run_cmp "--files0-from"       --files0-from=list0
printf 'words\0kv' > list0b
run_cmp "--files0-from no trailing NUL" --files0-from=list0b
printf 'words\0\0kv\0' > list0c
run_cmp "--files0-from empty name" --files0-from=list0c
: > list0d
run_cmp "--files0-from empty list" --files0-from=list0d
run_cmp "--files0-from + operand" --files0-from=list0 words
run_cmp "--files0-from missing"  --files0-from=nonexistent
CMP_STDIN=list0 run_cmp "--files0-from=-" --files0-from=-

# -o: compare the written file as well as the stream output.
for o in "" -r -u -n; do
    cp words o1; cp words o2
    LC_ALL=C gnu $o -o o1 o1; ours $o -o o2 o2
    if cmp -s o1 o2; then PASS=$((PASS+1)); printf "PASS -o in place %s\n" "$o"; else FAIL=$((FAIL+1)); printf "FAIL -o in place %s\n" "$o"; fi
done
rm -f o1 o2
LC_ALL=C gnu -o g.out words kv; ours -o o.out words kv
if cmp -s g.out o.out; then PASS=$((PASS+1)); echo "PASS -o two inputs"; else FAIL=$((FAIL+1)); echo "FAIL -o two inputs"; fi
LC_ALL=C gnu --output=g2.out words; ours --output=o2.out words
if cmp -s g2.out o2.out; then PASS=$((PASS+1)); echo "PASS --output="; else FAIL=$((FAIL+1)); echo "FAIL --output="; fi
rm -f g.out o.out g2.out o2.out

printf "\n[ Check -c -C ]\n"
for f in sorted words dup nonl empty one; do
    for o in -c -C -cu -Cu -cr -cn "-c -s"; do
        run_cmp "check $o $f"  $o $f
    done
done
run_cmp "--check"                 --check words
run_cmp "--check=quiet"           --check=quiet words
run_cmp "--check=silent"          --check=silent words
run_cmp "--check=diagnose-first"  --check=diagnose-first words
run_cmp "--check=bad"             --check=bad words
run_cmp "-c two files"            -c words kv
run_cmp "-C two files"            -C sorted kv
run_cmp "-c with -k"              -c -k2n kv
run_cmp "-c -z"                   -c -z nul
CMP_STDIN=sorted run_cmp "-c stdin sorted" -c
CMP_STDIN=words run_cmp "-c stdin unsorted" -c
CMP_STDIN=words run_cmp "-c explicit -" -c -

printf "\n[ Merge -m ]\n"
printf 'a\nc\ne\n' > m1; printf 'b\nd\nf\n' > m2; printf 'a\nb\nz\n' > m3
printf 'c\na\nb\n' > mu1; printf 'z\ny\nx\n' > mu2
printf '1\n3\n5\n' > n1; printf '2\n4\n10\n' > n2
for o in "" -u -r -s -n "-n -u" -c; do
    run_cmp "merge $o m1 m2"       -m $o m1 m2
    run_cmp "merge $o m1 m2 m3"    -m $o m1 m2 m3
    run_cmp "merge $o m3 m1 m2"    -m $o m3 m1 m2
done
run_cmp "merge n1 n2 -n"          -m -n n1 n2
run_cmp "merge n1 n2 lexical"     -m n1 n2
run_cmp "merge unsorted inputs"   -m mu1 mu2
run_cmp "merge unsorted -u"       -m -u mu1 mu2
run_cmp "merge single"            -m m1
run_cmp "merge with empty"        -m m1 empty m2
run_cmp "merge ties -s"           -m -s -k1,1 kv kv
run_cmp "merge ties keys"         -m -k1,1 m1 m3
run_cmp "--merge"                 --merge m1 m2
run_cmp "merge -z"                -m -z nul nul
CMP_STDIN=m2 run_cmp "merge stdin" -m m1 -

printf "\n[ -n prefix edge cases ]\n"
# Numbers around the 15-digit exactness limit, equal values written
# differently, signs, and near-equal long decimals.
printf '%s\n' 123456789012345 123456789012346 1234567890123456 1234567890123457 \
    1234567890123456789 1234567890123456788 0.123456789012345 0.1234567890123450 \
    0.12345678901234500001 0.123456789012346 -123456789012345 -123456789012346 \
    -1234567890123456 -1234567890123457 999999999999999 1000000000000000 \
    0.000000000000001 0.0000000000000001 1e5 100000 0.1 0.10 .1 00.1 -0.1 -.1 \
    -0 0 +0 3 03 3.0 3.00 3.000000000000001 3.0000000000000001 > bign
for o in -n -nr -nu -ns -k1n "-k1,1n -k1" "-k1,1nr -k1"; do
    run_cmp "bign $o"        $o bign
done
awk 'BEGIN { srand(7); for (i = 0; i < 3000; i++) {
    n = int(rand() * 4); s = (rand() < 0.4) ? "-" : ""
    d = 1 + int(rand() * 20); x = ""
    for (j = 0; j < d; j++) x = x int(rand() * (rand() < 0.5 ? 3 : 10))
    if (rand() < 0.5) { p = int(rand() * d); x = substr(x, 1, p) "." substr(x, p + 1) }
    print s x (n == 0 ? " tail" i : "") } }' > bigrnd
for o in -n -nr -nu -ns "-k1,1n -k1,1" "-nk1,1 -k2"; do
    run_cmp "bigrnd $o"      $o bigrnd
done

printf "\n[ Transformed keys (-f -d -i) and -g on larger input ]\n"
awk 'BEGIN { srand(41); split("Alpha beta GAMMA delta-x Eps_il zeta! eta, THETA iota.k Kappa", w, " ")
    for (i = 0; i < 4000; i++) {
        n = 1 + int(rand() * 3); line = ""
        for (j = 0; j < n; j++) line = line w[1 + int(rand() * 10)] (rand() < 0.3 ? int(rand() * 100) : "") (j < n - 1 ? (rand() < 0.5 ? " " : "\t") : "")
        if (rand() < 0.1) line = " " line
        if (rand() < 0.05) line = line "\001"
        print line } }' > bigmix
awk 'BEGIN { srand(42); split("1 -1 0 -0 +0 1e3 1E-2 .5 5. 0x10 0x1p3 inf -inf nan NaN abc 12abc 1.5e+2 007 -.5e1", w, " ")
    for (i = 0; i < 4000; i++) print w[1 + int(rand() * 20)] (rand() < 0.3 ? " tail" i : "") }' > biggen
for o in -f -d -i -fd -fi -di -fdi -fr -fu -du -iu -fs "-f -k1,1" "-f -k2" "-fk1,1 -k2" "-k1,1f -k1" "-t' ' -fk2" "-df -k1,1" "-ik1,1 -k2f" -fb "-fk2b"; do
    eval run_cmp \"bigmix \$o\" $o bigmix
done
for o in -g -gr -gu -gs "-g -k1,1" "-gk1,1 -k2" "-k1,1g -k1" "-k2g"; do
    eval run_cmp \"biggen \$o\" $o biggen
done

printf "\n[ Streaming -c and -m on larger inputs ]\n"
awk 'BEGIN { srand(51); for (i = 0; i < 30000; i++) printf "key%05d %d\n", int(rand() * 20000), i }' | LC_ALL=C /usr/bin/sort > bs1
awk 'BEGIN { srand(52); for (i = 0; i < 25000; i++) printf "key%05d %d\n", int(rand() * 20000), i }' | LC_ALL=C /usr/bin/sort > bs2
awk 'BEGIN { srand(53); for (i = 0; i < 20000; i++) printf "key%05d %d\n", int(rand() * 20000), i }' | LC_ALL=C /usr/bin/sort > bs3
for o in "" -u -s -r -c; do
    run_cmp "merge big $o 2 files"   -m $o bs1 bs2
    run_cmp "merge big $o 3 files"   -m $o bs1 bs2 bs3
done
run_cmp "merge big -k1,1"            -m -k1,1 bs1 bs2 bs3
run_cmp "merge big -s -k1,1"         -m -s -k1,1 bs1 bs2 bs3
run_cmp "merge same file thrice"     -m bs1 bs1 bs1
run_cmp "merge -u same file thrice"  -m -u bs1 bs1 bs1
run_cmp "merge with missing input"   -m bs1 nonexistent bs2
run_cmp "merge a directory"          -m bs1 .
CMP_STDIN=bs2 run_cmp "merge stdin and file" -m bs1 -
# Two "-" operands share one descriptor; GNU interleaves buffer-sized blocks
# between them for large input, which is not reproduced. Small input is stable:
printf "k1\nk2\nk3\n" > small3
CMP_STDIN=small3 run_cmp "merge two dashes (small)" -m - -
CMP_STDIN=small3 run_cmp "merge dash dash file (small)" -m - - small3
for o in -m "-m -u" "-m -r"; do
    cp bs1 mo_g; cp bs1 mo_o
    LC_ALL=C gnu $o -o mo_g bs1 bs2; ours $o -o mo_o bs1 bs2
    if cmp -s mo_g mo_o; then PASS=$((PASS+1)); echo "PASS merge -o $o"; else FAIL=$((FAIL+1)); echo "FAIL merge -o $o"; fi
done
rm -f mo_g mo_o
# -c: disorder far into a file, and on the very last line.
{ cat bs1; printf 'aaa first-out-of-order\n'; cat bs2; } > cdis
{ cat bs1; printf 'aaa last\n'; } > clast
{ cat bs1; printf 'zzzzz no newline at the end'; } > cnonl
{ cat bs1; tail -n 1 bs1; } > cdup
for f in cdis clast cnonl cdup bs1; do
    for o in -c -C -cu -cs; do
        run_cmp "check $f $o"        $o $f
    done
done
CMP_STDIN=cdis run_cmp "check stdin disorder" -c
CMP_STDIN=bs1 run_cmp "check stdin sorted"    -c
run_cmp "check missing"              -c nonexistent
run_cmp "check directory"            -c .

printf "\n[ Randomised differential runs ]\n"
# Deterministic pseudo-random inputs: lines of 1-4 fields drawn from a small
# vocabulary so that ties, blanks, signs, units and months all occur often.
gen() {
    awk -v seed="$1" -v n="$2" 'BEGIN {
        srand(seed)
        split("a b B apple Apple 10 9 -3 0 -0 1.5 .5 2K 1G 5M x Jan feb DEC 007 _ -", v, " ")
        nv = 24
        sepc[1] = " "; sepc[2] = "  "; sepc[3] = "\t"; sepc[4] = ":"; sepc[5] = ","
        for (i = 0; i < n; i++) {
            nf = 1 + int(rand() * 4); line = ""
            if (rand() < 0.2) line = " "
            for (f = 0; f < nf; f++) {
                line = line v[1 + int(rand() * nv)]
                if (f < nf - 1) line = line sepc[1 + int(rand() * 5)]
            }
            print line
        }
    }'
}
r=0
while [ $r -lt 12 ]; do
    gen $r 60 > rnd
    for o in "" -r -u -s -n -nr -g -h -M -f -d -i -b "-k2" "-k2,2" "-k2n" "-k1,1 -k2n" "-k2,3r" "-k1.2,1.3" "-k2b,2" "-t: -k2" "-t: -k2n" "-t, -k1,2" "-nk2" "-n -k1 -k2" "-fk1,1 -k2n" "-ur -k2,2" "-su -k1,1" "-hr" "-Mk1" "-gk2" "-fd" "-fi" "-dfk2" "-gr" "-fu" "-iu" "-gk2,2 -k1" "-fk2,2 -k1,1" "-bk2n" "-dk2" "-ik1"; do
        eval run_cmp \"rnd\$r \$o\" $o rnd
    done
    TAB="$(printf '\t')"
    run_cmp "rnd$r -t TAB -k2"   -t "$TAB" -k2 rnd
    run_cmp "rnd$r -t TAB -k2n,2 -k1" -t "$TAB" -k2n,2 -k1 rnd
    r=$((r+1))
done
printf "\n[ Version sort -V ]\n"
cat > vers <<'EOT'
file1.txt
file10.txt
file2.txt
file02.txt
file1.10.txt
file1.9.txt
1.0
1.0.0
1.0~rc1
1.0-1
1.0a
1.0.1
.hidden
..
.
..a
.a
a.tar.gz
a.tar
a.tar.bz2
a1
a01
a001
a
A
~tilde
~~
x~
x
10
9
009
 sp
-dash
_u
foo.5
foo.5.gz
foo.50.gz
foo.6
glibc-2.31
glibc-2.4
glibc-2.31.tar.xz
glibc-2.4.tar.xz
12345678901234567890123
12345678901234567891
a.b
a.B
a..b
a.
.b.c
EOT
printf 'x 1.10\nx 1.9\ny 1.2\nx 1.9\n' > vkv
for o in -V -Vr -Vu -Vs -Vf -Vd -Vi -Vb -Vc -VC -Vm "--sort=version" "--sort=v" "-k1,1V" "-k2V" "-k2,2V -k1,1" "-k2Vr" "-Vk2" "-nV" "-gV" "-hV" "-MV" "-Vn" "-t. -k2V" "-z -V"; do
    eval run_cmp \"vers \$o\" $o vers
done
run_cmp "vkv -k2V" -k2V vkv
run_cmp "vkv -V -k2" -V -k2 vkv
run_cmp "vkv -k2,2V -u" -k2,2V -u vkv
r=0
while [ $r -lt 10 ]; do
    awk -v seed=$r 'BEGIN{srand(seed+7); a="ab01.~-_9Z"; for(i=0;i<300;i++){n=int(rand()*9); l=""; for(j=0;j<n;j++) l=l substr(a,int(rand()*10)+1,1); print l}}' > vrnd
    for o in -V -Vr -Vu -Vf -Vd -Vi "-Vs -r"; do eval run_cmp \"vrnd$r \$o\" $o vrnd; done
    r=$((r+1))
done

printf "\n[ Random sort -R with --random-source ]\n"
head -c 64 /dev/urandom > rseed
head -c 9 /dev/urandom > rshort
for o in -R -Rr -Ru -Rs -Rf -Rd -Ri -Rb -Rm -RV -VR --sort=random --sort=r "-k1,1R" "-k2R" "-k2,2R -k1,1" "-k2R -r" "-t: -k2R" "-Rn" "-Rg" "-Rh" "-RM" "-n -k1R" "-u -k1,1R" "-Rz"; do
    eval run_cmp \"rnd0 \$o\" $o --random-source=rseed rnd0
    eval run_cmp \"words \$o\" $o --random-source=rseed words
done
run_cmp "R short source"  -R --random-source=rshort words
run_cmp "R empty source"  -R --random-source=empty words
run_cmp "R missing source" -R --random-source=nosuch words
run_cmp "R two sources"   -R --random-source=rseed --random-source=rshort words
run_cmp "R same source twice" -R --random-source=rseed --random-source=rseed words
run_cmp "source without R" --random-source=nosuch words
run_cmp "R dups"          -R --random-source=rseed dup
run_cmp "R empty input"   -R --random-source=rseed empty

printf "\n[ --debug ]\n"
printf 'a\tb 12.5x\n  -3,4 z\n\tjan 1e3 junk\nxx  0x1F abc\n\nb 2k\nc 3K\nd 4m 1e5\ne 5G -inf\nf 6Q nan(x)\ng 7x\ncaf\303\251 \001ctl\n' > dbg
printf 'one two\nTwo  three\n  three four\nfour\n' > dbg2
for f in dbg dbg2 kv nums fnums human months colon blanks ties; do
    for o in "" -n -g -h -M -r -b -d -f -i -V -u -s -z -k1 -k2 -k1,1 -k2,2 -k2n -k2,2n -k2b -k2,2b -k1.2 -k1.2,1.3 -k2.2,3.1 "-k1,1 -k2,2n" "-k2 -k1" -k3 -k9 -k2,1 "-t, -k1" "-t: -k2" "-t: -k2n" "-t' ' -k2" -nk2 -gk2 -hk2 -Mk2 -k2M -k2g -k2h -k2V "-n -k1,1f" "-r -s -k1,1f" "-fn -k1,1M" "-nr -k1,1f" "-g -k2n" "-d -k1,1f" "-bn -k1,1f -k2" "-rn -k2" "-u -k1,1" "-s -k1,1" -us +1 "+1 -2" "+0 -1" "+1.2 -3.4" +1n "+1 -2n" "-n +1" "-k1,1b -k2n" "-k2 -u" "-k2 -s" -c -C "-o /dev/null" "-k1 -k2 -k3 -r" "-k2,2 -k1,1r"; do
        eval run_cmp \"debug \$f \$o\" --debug $o $f
    done
done
run_cmp "debug two files"  --debug -k2 dbg dbg2
run_cmp "debug -m"         --debug -m dbg2 dbg2
run_cmp "debug -m -u"      --debug -m -u -k1,1 dbg2 dbg2
run_cmp "debug -z records" --debug -z -k2 nul
run_cmp "debug empty"      --debug empty
CMP_STDIN=dbg2 run_cmp "debug stdin" --debug -k2

# Merging many inputs costs the logarithm of their number per line (a time
# limit: comparing every input for every line takes far longer). Equal lines
# keep the order of the inputs.
mkdir many; ( cd many
awk 'BEGIN { for (i = 0; i < 20000; i++) { f = sprintf("f%05d", i); for (j = 0; j < 10; j++) printf "%06d %d\n", j * 1000 + i % 997, i > f; close(f); printf "%s%c", f, 0 } }' > list )
for o in "" "-s -k1,1" "-u -k1,1"; do
    exp=$(cd many && LC_ALL=C timeout 60 /usr/bin/sort -m $o --files0-from=list | cksum)
    act=$(cd many && LC_ALL=C timeout 10 "$BIN_DIR/sort" -m $o --files0-from=list | cksum)
    if [ "$exp" = "$act" ]; then PASS=$((PASS + 1)); echo "PASS merge of 20000 files $o"
    else FAIL=$((FAIL + 1)); echo "FAIL merge of 20000 files $o"; fi
done
rm -rf many

# A hexadecimal zero is zero whatever its exponent.
printf '1\n0x0p99999\n-1\n0x.0p100000\n-0x0p5000\n0\n0x1p-99999\n' > hexzero
run_cmp "-g hex zero, large exponent" -g -s hexzero
printf '0x0p99999\n1\n' > hexzero2
run_cmp "-g hex zero before one" -g hexzero2

# Options that cannot be combined, or given twice with different values.
printf 'b\na\n' > confl
for o in "-c -o cout" "-C -o cout" "-c -C" "-C -c" "-c -c" "-C -C" "--check=quiet -c" "--check --check=silent" "--check=quiet -C" "-o o1 -o o2" "-o o1 --output=o2" "-c -n -h -o cout"; do
    run_cmp "conflict $o" $o confl
done
run_cmp "the same -o twice" -o same -o same confl

# The disorder report is longer than 256 bytes here (INFRA-012).
long=$(printf '%0200d' 0); mkdir "$long"; printf 'b\na\n' > "$long/$long"
run_cmp "-c long file name" -c "$long/$long"

# Key positions beyond any line, in the obsolete syntax too.
printf 'b 2\na 1\n' > hugekey; N=99999999999999999999
for a in "+0 -$N.1" "+$N" "+0.$N" "+0 -1.$N" "+0 -$N" "-k$N" "-k1.$N,$N.$N"; do run_cmp "huge key $a" $a hugekey; done
for a in "--debug +$N" "--debug +0 -$N.1"; do
    if "$BIN_DIR/sort" $a hugekey >/dev/null 2>&1; then PASS=$((PASS + 1)); echo "PASS huge key $a"
    else FAIL=$((FAIL + 1)); echo "FAIL huge key $a"; fi
done

# More input than -S allows goes through temporary files.
awk 'BEGIN { for (i = 0; i < 30000; i++) print (i * 7919) % 1009, (i % 3 ? "aa" : "Bb"), i }' > spill
mkdir t1 t2
for a in "" -n -u "-s -k1,1n" "-u -k2,2f" "-r -k2 -k1n"; do
    run_cmp "spill $a" $a -S 20K spill nonl
done
run_cmp "spill, two at a time"     -S 20K --batch-size=2 spill
run_cmp "spill, two directories"   -S 20K -T t1 -T t2 spill
run_cmp "spill, compressed"        -S 20K --compress-program=gzip spill
run_cmp "spill, no directory"      -S 1b -T /nonexistent spill
run_cmp "--parallel"               --parallel=4 spill
split -n l/40 spill part.
for f in part.*; do LC_ALL=C /usr/bin/sort -o "$f" "$f"; done
run_cmp "-m many inputs"           -m part.*
run_cmp "-m in small batches"      -m --batch-size=3 part.*
run_cmp "-m -u in small batches"   -m -u --batch-size=2 part.*
run_cmp "bad --batch-size"         --batch-size=1 spill
run_cmp "bad -S"                   -S 1X spill
check() { # DESC COMMAND
    if sh -c "$2" >/dev/null 2>&1; then PASS=$((PASS + 1)); echo "PASS $1"
    else FAIL=$((FAIL + 1)); echo "FAIL $1"; fi
}
S="$BIN_DIR/sort"
check "spill with few descriptors" "ulimit -n 16; $S -S 20K spill | cmp - spill.sorted 2>/dev/null || { LC_ALL=C /usr/bin/sort spill > spill.sorted; $S -S 20K spill | cmp - spill.sorted; }"
check "temporaries are removed"    "$S -S 20K -T t1 spill >/dev/null && [ -z \"\$(ls t1)\" ]"
check "spill onto the input"       "cp spill self && $S -S 20K -o self self && cmp self spill.sorted"
check "-m onto an input"           "cp part.aa keep && $S -m -o part.aa part.aa part.ab && LC_ALL=C /usr/bin/sort -m keep part.ab | cmp - part.aa"
for p in /nonexistent false; do
    check "--compress-program=$p fails" "timeout 60 $S -S 20K --compress-program=$p spill >/dev/null; [ \$? -eq 2 ]"
done

# numbers and months as the locale writes them
printf '%s\n' '1,000' 999 '1.500' 2 '-1,5' ',5' '1,,0' .5 '-1.000' '1.000.000' 0,001 5K 1,5K 2K 1.2M 1e3 1,5e2 x '' > "$TEST_TMP/locnum"
printf '%s\n' Mar Jan Mär mai May ' apr' avr. févr. janv. déc. Dez DEC foo > "$TEST_TMP/locmon"
if make_locales en_US de_DE fr_FR; then
    for l in en_US de_DE fr_FR; do
        for o in -n -g -h -nr; do
            CMP_LOCALE=$l.UTF-8 run_cmp "$l sort -s $o" -s $o "$TEST_TMP/locnum"
        done
        CMP_LOCALE=$l.UTF-8 run_cmp "$l sort -M" -s -M "$TEST_TMP/locmon"
    done
    drop_locales
fi

# A close that fails is where a delayed write error shows (a full quota, a
# network file system): the command must fail, not exit 0.
CW=$(mktemp -d)
if can_inject; then
    (cd "$CW" && seq 5 | strace -f -o /dev/null -e trace=close -e inject=close:error=EIO:when=1+ -e inject=sync,syncfs:retval=0 "$BIN_DIR/sort" -o o) > "$CW/out" 2>&1; rc=$?
    if [ "$rc" -ne 0 ]; then
        PASS=$((PASS + 1)); echo "PASS sort -o fails when the output cannot be closed"
    else
        FAIL=$((FAIL + 1)); echo "FAIL sort -o fails when the output cannot be closed (rc=$rc)"
    fi
else
    skip_test "sort -o with a failing close (needs strace)"
fi
rm -rf "$CW"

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
run_shell_cmp 'sort "no such"' 'sort "no such"'
run_shell_cmp 'sort "a'\''b"' 'sort "a'\''b"'
run_shell_cmp 'sort "$(printf '\''x\ny'\'')"' 'sort "$(printf '\''x\ny'\'')"'
run_shell_cmp 'sort <&-' 'sort <&-'
run_shell_cmp 'sort -y f' 'sort -y f'
run_shell_cmp 'sort -c -o out f f' 'sort -c -o out f f'
run_shell_cmp 'sort --compress-program=false -S 32b f' 'sort --compress-program=false -S 32b f'
run_shell_cmp 'printf '\''1e-400\n0\n1.00000000000000000001\n1\n'\'' | sort -g' 'printf '\''1e-400\n0\n1.00000000000000000001\n1\n'\'' | sort -g'
run_shell_cmp 'sort --s f' 'sort --s f'

# GNU sort names the call that failed: fflush for what it still held.
run_shell_cmp 'sort small >/dev/full' 'printf "b\na\n" | sort >/dev/full'
run_shell_cmp 'sort large >/dev/full' 'seq 5000 | sort >/dev/full'
run_shell_cmp 'sort -o /dev/full' 'printf "b\na\n" | sort -o /dev/full'

print_summary
