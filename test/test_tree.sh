#!/bin/sh
# tree: differential tests against tree 2.3.1 (C locale and C.UTF-8).
UTIL="tree"
ORACLE_OK=1  # tree is not a GNU program; the reference is Steve Baker's tree 2.3.1
. "$(dirname "$0")/testlib.sh"
W="$(mktemp -d)"; cd "$W"
export TZ=UTC
# The colour variables would otherwise be whatever this machine has.
export TERM=xterm
unset LS_COLORS TREE_COLORS NO_COLOR CLICOLOR CLICOLOR_FORCE
set -f
mkdir t && cd t
mkdir -p dir1/sub .hid emptyd d2/x/y/z deep/a/b/c/d/e
printf 'abc\n' > f1.txt; printf 'x' > "sp ace"; printf 'q' > "tab	name"; printf 'q' > 'quo"te'
printf 'q' > "new
line"; printf 'q' > 'back\slash'; printf 'q' > "$(printf 'hi\351x')"; printf 'q' > "caf$(printf '\303\251').txt"
printf 'z' > dir1/sub/deep.c; printf 'y' > dir1/a.sh; chmod +x dir1/a.sh; printf 'h' > .hid/h.txt; printf 'w' > .dot
printf 'x' > d2/x/y/z/file.md; printf 'x' > d2/x/top.md; printf 'e' > deep/a/b/c/d/e/end.txt
printf '1' > A; printf '2' > B; printf 'file10' > file10; printf 'file2' > file2; printf 'file1' > file1
ln -s f1.txt lnk; ln -s nowhere dang; ln -s dir1 dlink; ln -s . self; ln -s dir1/sub sublink; mkfifo fifo
head -c 3000 /dev/zero > big; head -c 100 /dev/zero > small; head -c 100000 /dev/zero > huge
touch -d '2020-03-04 05:06:07' f1.txt; touch -d '2000-01-01' big; touch -d '2010-06-15 12:00:00' small file1 file2 file10 A B
touch -d '2001-02-03 04:05:06' huge dir1 d2; chmod 4755 dir1/a.sh 2>/dev/null; chmod 640 f1.txt; chmod 1777 d2
mkdir private && printf 'p' > private/p.txt && chmod 000 private
cd "$W/t"
trap 'chmod -R u+rwx "$W" 2>/dev/null; chmod -R u+rwx "$TEST_TMP" 2>/dev/null; rm -rf "$TEST_TMP"' EXIT
ln -s dir1 d2/loopback 2>/dev/null

td() { d="$1"; shift; CMP_STDIN=/dev/null run_cmp "$d" "$@"; }
# tree_o DESC ARG...: with -o, each writes a file of its own; the two files,
# what is printed besides, and the status must agree.
tree_o() {
    d="$1"; shift
    rm -f "$W/o.gnu" "$W/o.ours"
    exp=$(LC_ALL="$CMP_LOCALE" gnu -o "$W/o.gnu" "$@" 2>&1; echo "status $?")
    act=$(LC_ALL="$CMP_LOCALE" ours -o "$W/o.ours" "$@" 2>&1; echo "status $?")
    if [ "$exp" = "$act" ] && [ -s "$W/o.gnu" ] && cmp -s "$W/o.gnu" "$W/o.ours"; then PASS=$((PASS + 1)); printf "PASS %s\n" "$d"
    else FAIL=$((FAIL + 1)); printf "FAIL %s (%s / %s)\n" "$d" "$exp" "$act"; diff "$W/o.gnu" "$W/o.ours" | head -6; fi
}

for loc in C C.UTF-8; do
  CMP_LOCALE=$loc
  for o in "" "-a" "-d" "-f" "-i" "-q" "-N" "-Q" "-QN" "-p" "-u" "-g" "-s" "-h" "--si" "-D" "-F" "--inodes" "--device" "-l" "-L 1" "-L 2" "-L 3" "-x" "-t" "-r" "-v" "-U" "-c" "--dirsfirst" "--filesfirst" "--dirsfirst -r" "--noreport" "-A" "-S" "-n" "-C" "--charset=utf-8" "--charset=ascii" "--charset=iso-8859-1" "--du" "-pugsD" "-pugsDF" "-P *.c" "-P *.c|*.md" "-P f*" "-P F*" "--ignore-case -P F*" "-I *.c" "-I dir1" "-I dir1|d2" "-I f* -a" "--matchdirs -P dir*" "--matchdirs -P d*" "--matchdirs -P sub" "--prune" "--prune -P *.c" "-d --prune" "-X" "-J" "-J -a" "-X -s" "-J -s -p" "-X -D -u -g" "-J -d" "-X -d" "-J --noreport" "-X --noreport" "-J -f" "-X -f" "-J -f -p" "-J -f -d" "-J -s -h" "-J -h" "-J --si -s" "-J -D" "-X -D" "-J -D --timefmt %Y-%m-%d" "-X -D --timefmt %Y-%m-%d" "-J -D --timefmt %s" "-J -pugsD" "-X -pugsD" "-J -f -s -h" "-J --du -s" "-X --du -s" "-J --du -h" "-J --du -s -d" "-J -f dir1 d2" "-J -h dir1 d2" "-a -p" "--sort=size" "--sort=size -r" "--sort=name" "--sort=version" "--sort=mtime" "--sort=ctime" "--sort=none" "--sort=bogus" "-hD" "--timefmt %Y-%m-%d -D" "--timefmt %c -D" "--filelimit 2" "--filelimit 5" "--filelimit 0" "-L 2 -d" "-C -F" "-C -a" "-C -l" "-t -r" "-d --prune" "-P *.c --prune" "-l -L 2" "-d -l" "-f -i" "-h --du" "-a --du -s" "--du -d" "--du -L 1" "--du -P *.c" "--du --prune" "--du -I dir1" "--dirsfirst --sort=size" "-tr --dirsfirst" "-f -L 1" "-f -d" "-fi" "-Qi" "-qf" "-pQ" "-sF" "-ph" "-L 0" "-L x" "-L" "-P" "-I" "--bogus" "-Z" "--filelimit x" "--timefmt" "-lL 1" "-xl" "-axl" "--inodes --device -p" "-Cp" "-CD" "-Cs"; do
    td "$loc tree $o" $o .
    td "$loc tree $o dir1 d2" $o dir1 d2
  done
  td "$loc file arg" f1.txt
  td "$loc file arg -p" -p f1.txt
  td "$loc link arg" lnk
  td "$loc link arg -l" -l dlink
  td "$loc link arg dir" dlink
  td "$loc missing" nosuch
  td "$loc missing + ok" nosuch dir1
  td "$loc unreadable" private
  td "$loc unreadable in tree" .
  td "$loc unreadable -a" -a private
  td "$loc empty dir" emptyd
  td "$loc empty dir -d" -d emptyd
  td "$loc hidden dir" .hid
  td "$loc hidden dir -a" -a .hid
  td "$loc trailing slash" dir1/
  td "$loc double slash" dir1//
  td "$loc dot slash" ./
  td "$loc dotdot" dir1/..
  td "$loc deep" deep
  td "$loc deep -L 3" -L 3 deep
  td "$loc deep -f" -f deep
  td "$loc deep -pugsD" -pugsD deep
  tree_o "$loc -o out" dir1
  td "$loc -o out missing dir" -o /nonexistent/out dir1
  td "$loc -- args" -- dir1
  version_ours "$loc --version"
  td "$loc multiple roots -J" -J dir1 d2 emptyd
  td "$loc multiple roots -X" -X dir1 d2 emptyd
  td "$loc multiple roots" dir1 d2 emptyd f1.txt
  td "$loc -J file" -J f1.txt
  td "$loc -X file" -X f1.txt
  td "$loc -J missing" -J nosuch
  td "$loc -J private" -J private
  td "$loc -l loop" -l self
  td "$loc -l loop 2" -l -L 3 d2
  td "$loc -l dlink" -l -d
  td "$loc -L1 -Q -F" -L 1 -Q -F
  td "$loc --dirsfirst -a" --dirsfirst -a
  td "$loc --filesfirst -a" --filesfirst -a
done
for lc in 'rs=0:di=01;34:ln=01;36:ex=01;32' 'di=1;31' 'ln=target' 'or=01;31:mi=00' '*.txt=01;33:*.c=32' 'ex=' 'di=' 'fi=0' 'pi=33:so=35:bd=34:cd=33' 'su=37;41:sg=30;43:tw=30;42:ow=34;42:st=37;44' 'garbage' ''; do
  export LS_COLORS="$lc"
  for loc in C C.UTF-8; do
    CMP_LOCALE=$loc td "colors '$lc' $loc" -C
    CMP_LOCALE=$loc td "colors '$lc' $loc -F" -CF -a
    CMP_LOCALE=$loc td "colors '$lc' $loc -p" -Cpa d2
  done
done
unset LS_COLORS
CMP_LOCALE=C td 'LS_COLORS unset -C' tree -C -a
CMP_LOCALE=C td 'NO_COLOR' tree -C -n
# Short inode and device numbers are padded; sysfs has them everywhere.
if [ -d /sys/kernel ]; then
    CMP_LOCALE=C td 'short inode numbers' --inodes --device -d -L 1 /sys
    CMP_LOCALE=C td 'short inode numbers, -p' --inodes -p -d -L 1 /sys
fi

# Whether to colour and with which table, from the environment.
mkdir "$W/ext"; for e in tar gz zip jpg mp3 wav exe bat txt Tar 7z; do : > "$W/ext/f.$e"; done
ln -s nowhere "$W/ext/orphan"
for spec in '' TERM= CLICOLOR=1 CLICOLOR_FORCE=1 CLICOLOR_FORCE= 'NO_COLOR=1 CLICOLOR_FORCE=1' LS_COLORS= LS_COLORS=di=33 \
    'LS_COLORS=di=33 TREE_COLORS=di=32' 'LS_COLORS=di=33 TREE_COLORS=' LS_COLORS=no=36 LS_COLORS=no=36:mi=31; do
    for v in $spec; do export "$v"; done
    for o in -C -a '-n -C' '-C -n' -n; do CMP_LOCALE=C td "color env '$spec' $o" $o "$W/ext"; done
    unset LS_COLORS TREE_COLORS NO_COLOR CLICOLOR CLICOLOR_FORCE; export TERM=xterm
done
unset TERM
CMP_LOCALE=C td 'no TERM, -C' -C "$W/ext"
export TERM=xterm
help_cmp_tree() {
    exp=$(LC_ALL=C /usr/bin/tree --help 2>&1)
    act=$(ours --help 2>&1 | grep -v '(not in GNU)$')
    if [ "$exp" = "$act" ]; then PASS=$((PASS + 1)); printf "PASS --help text\n"
    else FAIL=$((FAIL + 1)); printf "FAIL --help text\n"; fi
}
help_cmp_tree
# Any time the file system can hold: no crash, the seconds are shown where there
# is no calendar form. (tree 2.3.1 crashes, so there is nothing to compare with.
# Skipped where the file system clamps such times.)
mkdir "$W/times"
for secs in -9223372036854775808 -100000000000000000 100000000000000000 9223372036854775807; do
    : > "$W/times/f"; touch -m -d "@$secs" "$W/times/f"
    if [ "$(stat -c %Y "$W/times/f")" != "$secs" ]; then SKIP=$((SKIP + 1)); echo "SKIP mtime $secs not stored here"; continue; fi
    for o in "-D" "-J -D" "-X -D" "-D --timefmt %Y"; do
        out=$(cd "$W" && ours $o times 2>&1); rc=$?
        if [ "$rc" = 0 ] && printf '%s\n' "$out" | grep -q -e "\\[$secs\\]" -e "\"$secs\"" -e ">$secs<"; then PASS=$((PASS + 1)); echo "PASS mtime $secs: tree $o"
        else FAIL=$((FAIL + 1)); echo "FAIL mtime $secs: tree $o (rc=$rc)"; printf '%s\n' "$out" | head -8; fi
    done
done
# Past PATH_MAX the listing stops where tree's does. The tree is walked a
# directory at a time from open descriptors, which could go further.
mkdir "$W/deep" && ( cd "$W/deep" && i=0; while [ $i -lt 2100 ]; do mkdir a && cd -P a || exit 1; i=$((i + 1)); done ) 2>/dev/null
for o in -d -J; do
    exp=$(cd "$W" && ulimit -s 8192 && LC_ALL=C gnu $o deep 2>&1 | cksum; echo)
    act=$(cd "$W" && ulimit -s 8192 && LC_ALL=C timeout 120 "$BIN_DIR/tree" $o deep 2>&1 | cksum; echo)
    if [ "$exp" = "$act" ]; then PASS=$((PASS + 1)); echo "PASS past PATH_MAX $o"
    else FAIL=$((FAIL + 1)); echo "FAIL past PATH_MAX $o: GNU $exp, ours $act"; fi
done
/usr/bin/rm -rf "$W/deep"

# Link loops end in every output mode, not only in the text listing. (With a
# timeout: without loop detection these never finish.)
mkdir -p "$W/loops/two/d" "$W/loops/up/a/b/c" "$W/loops/cross/one" "$W/loops/cross/other"
ln -s . "$W/loops/two/d/s1"; ln -s . "$W/loops/two/d/s2"
ln -s ../.. "$W/loops/up/a/b/c/back"; ln -s a "$W/loops/up/q"; echo z > "$W/loops/up/a/b/c/z"
ln -s ../other "$W/loops/cross/one/over"; ln -s ../one "$W/loops/cross/other/back"; echo y > "$W/loops/cross/other/y"
cd "$W/loops"
ours() { timeout 20 "$BIN_DIR/$UTIL" "$@"; }
for o in "-l" "-J -l" "-X -l" "--du -l" "--du -l -h" "-J --du -l" "-X --du -l" "-J -l -s" "-X -l -s" "-J --du -l -s" "-J -l --noreport" "-J -l -d" "-J -l -a"; do
    for t in two up cross; do
        case $o in
        *--du*)
            # Under --du tree walks in the order the file system returns the
            # names, and that decides which link of a loop it follows. Ours
            # walks in sorted order; compare where the two are the same.
            if [ "$t" != two ] && [ "$(/usr/bin/ls -U "$t")" != "$(LC_ALL=C /usr/bin/ls "$t")" ]; then
                if ours $o $t > /dev/null 2>&1; then PASS=$((PASS + 1)); echo "PASS loop $o $t ends"
                else FAIL=$((FAIL + 1)); echo "FAIL loop $o $t ends"; fi
                continue
            fi ;;
        esac
        td "loop $o $t" $o $t
    done
done
td "loop -J -l two roots" -J -l two cross
ours() { "$BIN_DIR/$UTIL" "$@"; }
# Characters that are not printable are escaped in a UTF-8 locale too, the C1
# controls (U+009B starts a control sequence) among them.
mkdir -p "$W/c1/d"; cd "$W/c1"
: > "d/$(printf 'a\302\2332Jb')"; : > "d/$(printf 'b\302\200\302\205\302\237')"; : > "d/$(printf 'c\315\270\342\200\250\357\277\276')"
: > "d/$(printf 'd\303\251\302\240\342\200\213\360\237\230\200\356\200\200')"; ln -s "$(printf 't\302\233q')" d/link
for o in "" "-q" "-N" "-Q" "-f" "-F" "-p" "-qQ"; do
    CMP_LOCALE=C.UTF-8 td "unprintable characters $o" $o --noreport d
    CMP_LOCALE=C td "unprintable characters, C locale $o" $o --noreport d
done
# Entries that cannot be examined leave nothing behind on standard error (FIND-031).
mkdir -p "$W/nostat/sub" && touch "$W/nostat/sub/a" "$W/nostat/sub/b" && chmod 600 "$W/nostat/sub"
CMP_LOCALE=C td 'a directory without search permission' "$W/nostat"
chmod 700 "$W/nostat/sub"

# Output that cannot be written is not a success, unlike in tree (FIND-030).
if [ -c /dev/full ]; then
    for how in -o redirect; do
        if [ $how = -o ]; then out=$("$BIN_DIR/tree" -o /dev/full "$W/t/dir1" 2>&1); st=$?
        else out=$("$BIN_DIR/tree" "$W/t/dir1" 2>&1 >/dev/full); st=$?; fi
        if [ "$st" = 1 ] && [ "$out" = "tree: write error: No space left on device" ]; then PASS=$((PASS + 1)); echo "PASS full disk, $how"
        else FAIL=$((FAIL + 1)); echo "FAIL full disk, $how: $st $out"; fi
    done
fi

# -H, --gitignore, --info and --fromfile.
mkdir -p "$W/n/p/sub/deep" "$W/n/p/skip" "$W/n/p/.git/info" "$W/n/inf/d/e" && cd "$W/n"
touch p/a.o p/b.c p/keep.o p/sub/x.o p/sub/y.log p/sub/deep/z.c p/skip/s 'p/sp ace' inf/d/e/f inf/d/g inf/one inf/two
ln -s b.c p/ln; ln -s sub p/dl
printf '# c\n*.o\n!keep.o\nskip/\n' > p/.gitignore; printf '*.log\n' > p/sub/.gitignore; echo deep > p/.git/info/exclude
printf 'one\ntwo\n\tboth\n\nd/*\n\tin d\n*/e/f\n\tdeeper\n' > inf/.info; printf 'g\n\t1 <&">\n\t2\n\t3\n\t4\n' > inf/d/.info
printf 'z/b\nz/a/c\n./y\nw/\nx\n/abs/q\n' > list; printf 'a\n\tb\n\t\tc\n\td\ne\n' > tab
for CMP_LOCALE in C C.UTF-8; do
    for o in "" -a -J -X -i -s; do
        td "--gitignore $o ($CMP_LOCALE)" --gitignore $o p
        td "--info $o ($CMP_LOCALE)" --info $o inf inf/d inf/d/e
    done
    td "--gitignore below the top ($CMP_LOCALE)" --gitignore -a p/sub
    td "--gitfile ($CMP_LOCALE)" --gitfile=p/.gitignore p
    td "--infofile ($CMP_LOCALE)" --infofile=inf/.info inf
    td "--info -A ($CMP_LOCALE)" --info -A inf
    for o in "" -s -f -d "-L 1" --dirsfirst "-P b" "--filelimit 1"; do
        td "--fromfile $o ($CMP_LOCALE)" --fromfile $o list
    done
    td "--fromtabfile ($CMP_LOCALE)" --fromtabfile tab
    td "--fromfile, no such file ($CMP_LOCALE)" --fromfile nothing
    for o in "" -s -i -d -C "-L 1" --du "--filelimit 1" --noreport; do
        td "-H $o ($CMP_LOCALE)" -H base $o p/sub p/skip
    done
    td "-H, base without the start ($CMP_LOCALE)" -H -http://h/x p/sub
    td "-H --nolinks -T ($CMP_LOCALE)" -H . --nolinks -T 'A title' p/sub
    td "-H --info ($CMP_LOCALE)" -H . --info inf
    td "-H --fromfile ($CMP_LOCALE)" -H . --fromfile list
    td "-H, no such directory ($CMP_LOCALE)" -H . nothing
    td "-H --hintro --houtro ($CMP_LOCALE)" -H . --hintro=list --houtro=tab p/skip
done
CMP_LOCALE=C
check_out() { # DESC EXPECTED ARG...: our output holds EXPECTED
    d="$1"; want="$2"; shift 2
    if "$BIN_DIR/tree" "$@" </dev/null 2>/dev/null | grep -qF -- "$want"; then PASS=$((PASS + 1)); echo "PASS $d"
    else FAIL=$((FAIL + 1)); echo "FAIL $d"; fi
}
# Deviations: names cannot end an attribute, and rules mean what git means.
mkdir -p q/'a"><b>' g/a/b; touch g/x g/a/x g/a/b/x
check_out "-H encodes a quote in a link" 'href=".q/a%22%3E%3Cb%3E/"' -H . q
printf '/x\na/**/x\n' > g/.gitignore
check_out "--gitignore: anchored and ** patterns" '3 directories, 0 files' --gitignore g

cd /; # --compress, --condense, --hyperlink, --acl, --opt-toggle, -i and -L in
# XML and JSON (issue 7, M11).
N=$(mktemp -d); ( cd "$N"; mkdir -p c/d1/d2 c/only/f1dir k/a/b/c k2/a k3/a/b k4/a/.h k4/a/b/c i m
  : > c/d1/d2/a; : > c/d1/d2/b; : > c/only/f1dir/z; ln -s d1 c/dl; : > k/a/b/c/f; chmod 700 k/a
  ln -s ../../k k2/a/l; : > k4/a/b/c/x; : > k4/a/b/y; : > i/f; printf 'f\n\tline one\n\tline two\n' > i/.info
  : > m/.h; : > m/f; : > 'm/q#? &'; command -v setfacl >/dev/null 2>&1 && setfacl -m u:nobody:r m/f 2>/dev/null; true )
cd "$N"
for loc in C C.UTF-8; do
  CMP_LOCALE=$loc
  for n in 1 2 3 4 0 -1 -2 -3 -4 x; do
    for f in "" -A -S --charset=iso-8859-1 "-H ." -J -X --info -p; do td "$loc tree --compress $n $f" --compress $n $f c i; done
  done
  for o in "" -f -d -p -J -X "--du -s" "-L 1" "-L 2" -F --prune -a --dirsfirst "-I y" "-P x --prune" "-H ." "-J -p" "-J -L 2" "-X -L 2" -pD -i; do
    td "$loc tree --condense $o" --condense $o c k k2 k3 k4
  done
  for o in "-i -J" "-i -X" "-i -J --noreport" "-i -X --du" "-J -L 1" "-J -L 2" "-X -L 3"; do td "$loc tree $o" $o c nope; done
  for o in --acl "--acl -s" "--acl -J" "--acl -p" "--opt-toggle -a -a" "-a --opt-toggle -a" "--opt-toggle -d -d" "--opt-toggle -p -p" "--opt-toggle -F -F" "--opt-toggle -h -h" "--opt-toggle -s -h" "--opt-toggle --du --du" "--opt-toggle --noreport --noreport"; do
    td "$loc tree $o" $o m
  done
  for o in "" -f -C "-C -F" "--scheme x" "--scheme x://" --scheme=abc: -J -p -l --condense; do
    td "$loc tree --hyperlink $o" --hyperlink --authority A $o m c
  done
  td "$loc tree --hyperlink default authority" --hyperlink c
done
# GNU tree --condense -l follows a link back to a listed directory on tmpfs
# and not on other file systems, so this is checked alone.
check_out "--condense -l does not follow a link back" 'dl -> d1  [recursive, not followed]' --condense -l c
cd "$W/t"; rm -rf "$N"

# Start operands that are links, files or missing, one and several.
N=$(mktemp -d); ( cd "$N"; mkdir a b; : > a/f; printf 12345 > g; ln -s g lg; ln -s a la; ln -s g lf; ln -s nowhere dang )
cd "$N"; CMP_LOCALE=C
for o in "" -s -p "--du" "--du -s" "-H ." -F "-C -F" -J -X "-J -s" "-J --du" "-J -l" "-f"; do
    for s in "a b" "a nope b" "nope nope" la "la a" g lg lf dang "dang a" "a/" "g a"; do
        td "tree $o $s" $o $s
    done
done
cd "$W/t"; rm -rf "$N"

# A missing option value is said without the whole usage (issue 7, E16).
for o in -L -P -I -o -T -H --filelimit --sort --charset --timefmt --compress --scheme --gitfile; do
    exp=$(LC_ALL=C gnu $o 2>&1; echo "status $?"); act=$(LC_ALL=C ours $o 2>&1; echo "status $?")
    if [ "$exp" = "$act" ]; then PASS=$((PASS + 1)); printf "PASS missing value of %s\n" "$o"
    else FAIL=$((FAIL + 1)); printf "FAIL missing value of %s\n" "$o"; fi
done

print_summary
