#!/bin/sh
# stat: differential tests against GNU stat 9.7 (C locale). References: GNU
# manual "stat invocation". Both programs examine the same files, so every
# field including inode, device and change time is comparable. File system
# counters that change over time are left out of the -f cases.
UTIL="stat"
. "$(dirname "$0")/testlib.sh"
help_cmp
W="$(mktemp -d)"; cd "$W"
printf 'hello\n' > file; : > empty; head -c 100000 /dev/zero > big; mkdir dir; ln -s file lnk; ln -s nowhere dangling; ln -s dir dlnk
mkfifo fifo; ln file hard; printf x > "we ird"; printf x > "q'uote"; printf x > "$(printf 'tab\tname')"; printf x > "new
line"
chmod 4755 big; chmod 2755 dir; chmod 1777 empty; chmod 000 hard 2>/dev/null; chmod 600 "we ird"
touch -d @1234567890.123456789 file; touch -d @-100.5 empty; touch -d @4102444800 big; touch -h -d @1000000000.25 lnk
readlink lnk dangling dlnk >/dev/null; sleep 0.02; readlink lnk dangling dlnk >/dev/null
python3 -c "import socket,os; s=socket.socket(socket.AF_UNIX); s.bind('sock')" 2>/dev/null || true
FILES="file empty big dir lnk dangling dlnk fifo hard /dev/null /dev/zero /dev/tty /proc /proc/self /sys /tmp ."
export TZ=UTC

printf "\n[ Default and terse ]\n"
# /proc/sys, not /proc: the link count of /proc follows the running processes.
for f in file empty big dir lnk dangling dlnk fifo hard /dev/null /dev/zero / /proc/sys sock "we ird" "q'uote"; do
    [ -e "$f" ] || [ -L "$f" ] || continue
    run_cmp "default $f"     "$f"
    run_cmp "-L $f"          -L "$f"
    run_cmp "-t $f"          -t "$f"
    run_cmp "-Lt $f"         -L -t "$f"
done
run_cmp "several"           file dir empty
run_cmp "missing"           nofile
run_cmp "missing and ok"    nofile file
run_cmp "-L dangling"       -L dangling
run_cmp "no operand"
run_cmp "dash stdin"        -
CMP_STDIN=file run_cmp "dash file stdin" -
run_cmp "unreadable dir"    dir/nofile
run_cmp "long name"         "$(printf 'a%.0s' $(seq 300))"

printf "\n[ Format directives ]\n"
for d in a A b B C d D f F g G h i m n N o s r R t T u U w W x X y Y z Z Hd Ld Hr Lr; do
    for f in file big dir lnk fifo /dev/null /dev/zero /; do
        run_cmp "%$d $f"     -c "%$d" "$f"
    done
    run_cmp "-L %$d lnk"     -L -c "%$d" lnk
done
for fl in '' '-' '0' '+' ' ' '#' "'" '10' '-10' '010' '+10' '.2' '10.2' '#o' '-#10' '3.1' '.0' '1' '40'; do
    for d in a s u g n A F N i x X Y W b h o d f w; do
        run_cmp "%$fl$d file"   -c "%$fl$d" file
    done
done
for fmt in '%' '%%' 'a%' '%5' '%5%' '%z%z' '%Q' '%k' '%-' '%10Z' 'plain text' '' '%n %s %n' '[%n]' '%0n' '%3n|' '%-30n|' '%.2n' '%5.3s' '%.0s' '%.0X' '%.3X' '%12.3Y' '%-12.3Y|' '%.12Y' '%012.3Z' '%+Z' '%,s' '%q' '%H' '%L' '%Hz' '%Ln' '%Hd %Hr'; do
    run_cmp "-c '$fmt'"       -c "$fmt" file
    run_cmp "--printf '$fmt'" --printf "$fmt" file
done
for fmt in 'a\nb' '\t|' '\\' '\"' '\a\b\e\f\r\v' '\101' '\0' '\1' '\18' '\x41' '\x4' '\xZ' '\q' '\' 'x\' '\0101' '\777' '\xFFg' '%n\n' '%s\0%s' '\\n'; do
    run_cmp "--printf '$fmt'" --printf "$fmt" file
    run_cmp "-c '$fmt'"       -c "$fmt" file
done
run_cmp "-c and --printf"   -c %n --printf '%s\n' file
run_cmp "--format="         --format=%n file
run_cmp "--format missing arg" --format
run_cmp "%N dangling"       -c %N dangling
run_cmp "%N dir lnk"        -c %N dlnk
run_cmp "%N special names"  -c %N "we ird" "q'uote" "new
line"
QUOTING_STYLE=literal run_cmp "QUOTING_STYLE=literal" -c %N lnk "we ird"
QUOTING_STYLE=shell run_cmp "QUOTING_STYLE=shell" -c %N lnk "we ird"
QUOTING_STYLE=c run_cmp "QUOTING_STYLE=c" -c %N lnk "we ird"
QUOTING_STYLE=bogus run_cmp "QUOTING_STYLE=bogus" -c %N lnk
run_cmp "%n weird"          -c %n "we ird" "q'uote" "new
line"
run_cmp "default weird"     "we ird"
run_cmp "default quote"     "q'uote"
run_cmp "default tab name"  "$(printf 'tab\tname')"
run_cmp "default newline name" "new
line"

printf "\n[ File systems ]\n"
for f in / /tmp /proc /dev /sys /dev/shm . file dir lnk; do
    [ -e "$f" ] || continue
    for d in n i l t T s S; do
        run_cmp "-f %$d $f"   -f -c "%$d" "$f"
    done
    run_cmp "-f -t type $f"   -f -c "%t %T %l %s %S" "$f"
done
run_cmp "-f missing"        -f nofile
run_cmp "-f dash"           -f -
run_cmp "-f -L lnk"         -f -L -c %n lnk
run_cmp "-f %Q"             -f -c %Q /
run_cmp "-f %%"             -f -c '%%' /
run_cmp "-f bad dir"        -f -c %n nodir/x
run_cmp "-f several"        -f -c %n / /tmp nofile

printf "\n[ Options ]\n"
run_cmp "--cached=always"   --cached=always file
run_cmp "--cached=never"    --cached=never file
run_cmp "--cached=default"  --cached=default file
run_cmp "--cached=bad"      --cached=bad file
run_cmp "--cached=a"        --cached=a file
run_cmp "--cached missing"  --cached
run_cmp "bad option"        -z file
run_cmp "long abbrev"       --deref lnk
run_cmp "ambiguous"         --f file
run_cmp "-- file"           -- file
run_cmp "-c -- file"        -c %n -- file
run_cmp "--dereference"     --dereference lnk
run_cmp "--file-system"     --file-system -c %T file
run_cmp "--terse"           --terse file
for tzv in America/New_York Asia/Kolkata; do
    TZ=$tzv run_cmp "default $tzv"   file empty big
    TZ=$tzv run_cmp "%x %y %z %w $tzv" -c '%x|%y|%z|%w' file empty
done

printf "\n[ Mount points of links ]\n"
# Without -L it is the link that is asked about, not what it points to.
ln -s /proc/version proclink; ln -s /proc procdir; mkdir -p sub2; ln -s /proc/version sub2/deep; ln -s sub2 sub2link
for f in proclink procdir dangling sub2/deep sub2link/deep "$PWD/proclink" dlnk; do
    run_cmp "%m $f"          -c '%m %n' "$f"
done
for f in procdir dangling dlnk; do
    run_cmp "-L %m $f"       -L -c '%m %n' "$f"
done
run_cmp "-L %m of a link to a file"  -L -c '%m %n' proclink
run_cmp "%m trailing slash"  -c '%m' procdir/
rm -f proclink procdir sub2/deep sub2link; rmdir sub2

printf "\n[ Long quoted names ]\n"
# Quoted, such a name is several times longer than a path may be.
seg=$(head -c 250 /dev/zero | tr '\0' '\001'); long=long
mkdir long; i=0
while [ $i -lt 12 ]; do long="$long/$seg"; mkdir "$long"; i=$((i + 1)); done
ln -s "$long" longlink
for style in shell-escape-always c escape shell literal; do
    QUOTING_STYLE=$style run_cmp "%N long name $style" -c '%N|END' "$long"
    QUOTING_STYLE=$style run_cmp "%N long link target $style" --printf '%N|END\n' longlink
done
/usr/bin/rm -rf long longlink
# %N in every quoting style, as GNU; no style but literal and shell may pass a
# control character on (DISK-030). C locale: the quoting knows no other.
mkdir "$TEST_TMP/quoting"
for n in a 'a b' "it's" 'q"q' "$(printf 'a\033]0;pwn\007b')" "$(printf 'n\nl')" 'back\slash' '#h' '{' 'a{b}' 'x:y' "'" "$(printf "b|\033'![")"; do : > "$TEST_TMP/quoting/$n"; done
for qs in literal shell shell-always shell-escape shell-escape-always c c-maybe escape locale clocale; do
    exp=$(cd "$TEST_TMP/quoting" && LC_ALL=C QUOTING_STYLE=$qs gnu -c %N -- * | od -c)
    act=$(cd "$TEST_TMP/quoting" && LC_ALL=C QUOTING_STYLE=$qs ours -c %N -- * | od -c)
    if [ "$exp" = "$act" ]; then PASS=$((PASS + 1)); echo "PASS %N QUOTING_STYLE=$qs"
    else FAIL=$((FAIL + 1)); echo "FAIL %N QUOTING_STYLE=$qs"; fi
done

# Widths and precisions past INT_MAX: the directive prints nothing, as GNU's
# printf fails; they used to crash (DISK-028).
N=99999999999999999999
for f in "%${N}n" "%.${N}n" "%-${N}s|" "%${N}Y|" "[%.2147483648n]" "%0${N}a|" "[%.${N}A]" "%+${N}i|" "%.100000Y" "%100000.3X|" "%100000n|" "%-100000s|" "%0100000a|"; do
    run_cmp "huge field $f" -c "$f" file
done
run_cmp "huge field, -f" -f -c "%${N}b|" .

# A year that struct tm cannot hold is shown as seconds (DISK-041).
touch -d @-100000000000000000 ancient 2>/dev/null && run_cmp "year out of range" -c '%y|%Y' ancient

# %N keeps printable characters in a UTF-8 locale
touch 'é 日本' "$(printf 'bad\377é')"
CMP_LOCALE=C.UTF-8 run_cmp "UTF-8 %N" -c %N 'é 日本' "$(printf 'bad\377é')"

printf "\n[ %%m with -L on a link ]\n"
run_tree "-L %m of a link to a file elsewhere"  'ln -s /proc/version pv; ln -s pv pvv; ln -s /dev/null nl' -L -c '%n %m' pv pvv nl
run_tree "-L %m of a link to a directory"       'ln -s /proc pd' -L -c '%n %m' pd
run_tree "-L %m of /proc/self/exe"              ':' -L -c %m /proc/self/exe

print_summary
[ "$FAIL" -eq 0 ]
