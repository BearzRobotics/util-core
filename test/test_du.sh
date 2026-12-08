#!/bin/sh
# du: differential tests against GNU du 9.7 (C locale). References: GNU
# manual "du invocation", POSIX du. Both programs measure the same fixture.
UTIL="du"
. "$(dirname "$0")/testlib.sh"
HELP_SED='s/^  -A, --apparent-size /      --apparent-size /' help_cmp
W="$(mktemp -d)"; cd "$W"
export TZ=America/New_York
mkdir -p t/a/b/c t/d t/empty "t/with space" t/.hid
printf 'one\n' > t/f1; head -c 100000 /dev/zero > t/a/big; head -c 5000 /dev/urandom > t/a/b/rnd; : > t/zero
printf x > t/a/b/c/deep; printf x > "t/with space/f g"; printf x > t/.hid/h; printf x > t/d/e.log; printf x > t/d/e.txt
ln t/f1 t/hard1; ln t/f1 t/a/hard2; ln -s f1 t/lnk; ln -s a t/dlnk; ln -s nowhere t/dang; ln -s .. t/a/b/up
truncate -s 10M t/sparse; printf data >> t/sparse
mkdir t/noperm; printf x > t/noperm/x; chmod 000 t/noperm
touch -d '2001-02-03 04:05:06' t/f1 t/a; touch -d '2020-06-07 08:09:10.5' t/a/big t/d; touch -d '2030-01-01' t/zero
N=t

printf "\n[ Basic ]\n"
run_cmp "no args"
run_cmp "dir"               $N
for o in -a -s -h --si -b -k -m -c -l -S -x -L -P -H -D -0 --apparent-size --inodes -ah -sh -ch -cs -ab -bh -hS -aS "-d 0" "-d 1" "-d 2" "-d 10" -d1a --max-depth=1 --max-depth=0 --summarize --all --total --human-readable --bytes --count-links --separate-dirs --one-file-system --dereference --no-dereference --dereference-args --null "-B 1K" "-B 1M" "-B 1000" "-B KB" "-B KiB" "-B human-readable" "-B si" "-B 4096" "-B 3" --block-size=K --block-size=G "-t 1K" "-t 100K" "-t -1K" "-t 5000" "-t -5000" --threshold=1 --threshold=-1 "-t 0" "-t 1M" "-t 1T" "-t 1Q"; do
    run_cmp "$o"            $o $N
    run_cmp "$o files"      $o $N/f1 $N/a $N/hard1 $N/lnk $N/zero
done

printf "\n[ Links and arguments ]\n"
run_cmp "hard links"        $N/f1 $N/hard1 $N/a/hard2
run_cmp "hard links -l"     -l $N/f1 $N/hard1 $N/a/hard2
run_cmp "hard links -c"     -c $N/f1 $N/hard1
run_cmp "hard links -a"     -a $N
run_cmp "hard links -al"    -al $N
run_cmp "same arg twice"    $N $N
run_cmp "overlap args"      $N $N/a $N/a/b
run_cmp "overlap args rev"  $N/a/b $N/a $N
run_cmp "overlap args -c"   -c $N/a $N
run_cmp "overlap args -l"   -l $N $N/a
run_cmp "symlink arg"       $N/lnk
run_cmp "symlink arg -L"    -L $N/lnk
run_cmp "symlink arg -H"    -H $N/lnk $N/dlnk
run_cmp "symlink arg -D"    -D $N/lnk $N/dlnk
run_cmp "symlink dir arg"   $N/dlnk
run_cmp "symlink dir arg/"  $N/dlnk/
run_cmp "symlink dir -L"    -L $N/dlnk
run_cmp "dangling"          $N/dang
run_cmp "dangling -L"       -L $N/dang
run_cmp "dangling -H"       -H $N/dang
run_cmp "-L cycle"          -L $N/a
run_cmp "-L tree"           -L $N
run_cmp "-LS tree"          -LS $N
run_cmp "-P cycle"          -P $N/a
run_cmp "missing"           nosuch
run_cmp "missing and ok"    nosuch $N/f1
run_cmp "unreadable"        $N/noperm
run_cmp "unreadable tree"   $N
run_cmp "unreadable -s"     -s $N
run_cmp "unreadable -a"     -a $N/noperm
run_cmp "empty name"        ""
run_cmp "empty and ok"      "" $N/f1
run_cmp "dash"              -- $N/f1
run_cmp "trailing slash"    $N/
run_cmp "double slash"      $N//a
run_cmp "dot"               $N/./a
run_cmp "dotdot"            $N/a/..
run_cmp "root only"         -sx /proc/self
run_cmp "sparse"            -a $N/sparse
run_cmp "sparse apparent"   -a --apparent-size $N/sparse
run_cmp "sparse -b"         -ab $N/sparse
run_cmp "sparse inodes"     --inodes $N/sparse

printf "\n[ Depth, summarize, threshold ]\n"
run_cmp "-d x"              -d x $N
run_cmp "-d empty"          -d '' $N
run_cmp "-d -1"             -d -1 $N
run_cmp "-d 1 -a"           -d 1 -a $N
run_cmp "-d huge"           -d 99999999999999999999 $N
run_cmp "-s -d 0"           -s -d 0 $N
run_cmp "-s -d 1"           -s -d 1 $N
run_cmp "-s -a"             -s -a $N
run_cmp "-sc"               -sc $N $N/a
run_cmp "-sd-1"             -sd-1 $N
run_cmp "-t bad"            -t zz $N
run_cmp "-t -0"             -t -0 $N
run_cmp "-t huge"           -t 99999999999999999999999 $N
run_cmp "-t 1x"             -t 1x $N
run_cmp "-t empty"          -t '' $N
run_cmp "-B bad"            -B zz $N
run_cmp "-B 1x"             -B 1x $N
run_cmp "-B empty"          -B '' $N
run_cmp "-B 0"              -B 0 $N
run_cmp "--block-size bad"  --block-size=zz $N
run_cmp "block size past half of 64 bits" --apparent-size -B 9223372036854775808 $N
run_cmp "--threshold bad"   --threshold=zz $N
DU_BLOCK_SIZE=1M run_cmp "DU_BLOCK_SIZE=1M" $N
DU_BLOCK_SIZE=human-readable run_cmp "DU_BLOCK_SIZE=hr" $N
DU_BLOCK_SIZE=zz run_cmp "DU_BLOCK_SIZE=zz" $N
BLOCK_SIZE=1M run_cmp "BLOCK_SIZE=1M" $N
BLOCKSIZE=1M run_cmp "BLOCKSIZE=1M" $N
BLOCK_SIZE=1M DU_BLOCK_SIZE=1K run_cmp "DU wins" $N
POSIXLY_CORRECT=1 run_cmp "POSIXLY_CORRECT" $N
POSIXLY_CORRECT=1 run_cmp "POSIXLY_CORRECT -s" -s $N
run_cmp "-k -h"             -k -h $N
run_cmp "-h -k"             -h -k $N
run_cmp "-m -b"             -m -b $N
run_cmp "-b -m"             -b -m $N
run_cmp "-b -h"             -b -h $N
run_cmp "--si -h"           --si -h $N
run_cmp "-h --si"           -h --si $N
run_cmp "--inodes -h"       --inodes -h $N
run_cmp "--inodes -b"       --inodes -b $N
run_cmp "--inodes -d1 -a"   --inodes -d1 -a $N
run_cmp "--inodes -t 3"     --inodes -t 3 $N
run_cmp "--inodes -c"       --inodes -c $N $N/a

printf "\n[ Time ]\n"
for t in "" =atime =access =use =ctime =status =bogus =a =c =mtime; do
    run_cmp "--time$t files"      --time$t -a $N/f1 $N/a/big $N/zero $N/hard1
    run_cmp "--time$t dir"        --time$t -d1 $N/d
done
for st in full-iso long-iso iso '+%Y' '+%s' '+%H:%M:%S.%N' '+%a %b' '+' '+%%' bogus posix-iso posix-long-iso posix-full-iso 'locale' 'iso
x' '+a
b'; do
    run_cmp "--time-style '$st'"  --time --time-style="$st" -a $N/f1 $N/a/big $N/zero
done
TIME_STYLE=iso run_cmp "TIME_STYLE=iso"        --time -a $N/f1 $N/a/big
TIME_STYLE=full-iso run_cmp "TIME_STYLE=full"  --time -a $N/f1 $N/a/big
TIME_STYLE=locale run_cmp "TIME_STYLE=locale"  --time -a $N/f1 $N/a/big
TIME_STYLE=posix-long-iso run_cmp "TIME_STYLE=posix-long-iso" --time -a $N/f1
TIME_STYLE=bogus run_cmp "TIME_STYLE=bogus"    --time -a $N/f1
TIME_STYLE='+%Y
junk' run_cmp "TIME_STYLE=+fmt\\nrest"         --time -a $N/f1
TIME_STYLE=iso run_cmp "TIME_STYLE no --time"  -a $N/f1
TIME_STYLE=iso run_cmp "--time-style wins"     --time --time-style=full-iso -a $N/f1
run_cmp "--time-style alone"  --time-style=iso -a $N/f1
for z in UTC Asia/Kolkata Europe/London; do
    TZ=$z run_cmp "TZ=$z" --time --time-style=full-iso -a $N/f1 $N/a/big $N/zero
done
run_cmp "--time -0"           --time -0 -a $N/f1
run_cmp "--time -c"           --time -c $N/a $N/d
run_cmp "--time --inodes"     --time --inodes $N/d
run_cmp "--time -S"           --time -S $N/a

printf "\n[ Exclude and one-file-system ]\n"
run_cmp "--exclude=*.log"     -a --exclude='*.log' $N/d
run_cmp "--exclude=e.txt"     -a --exclude=e.txt $N/d
run_cmp "--exclude=d"         -a --exclude=d $N
run_cmp "--exclude=t/d"       -a --exclude=t/d $N
run_cmp "--exclude=a/b"       -a --exclude=a/b $N
run_cmp "--exclude=*"         -a --exclude='*' $N
run_cmp "--exclude='*' arg"   --exclude='*' $N/f1
run_cmp "--exclude=t"         -a --exclude=t $N
run_cmp "--exclude=a?"        -a --exclude='[ab]' $N
run_cmp "--exclude multi"     -a --exclude='*.log' --exclude='*.txt' --exclude=zero $N
run_cmp "--exclude escaped"   -a --exclude='e\.log' $N/d
run_cmp "--exclude wildcard slash" -a --exclude='a/*' $N
run_cmp "--exclude trailing /" -a --exclude='d/' $N
run_cmp "--exclude '*'  -c"   -c --exclude='*' $N $N
printf '*.log\n\nzero  \n' > ex1; printf 'a\n' > ex2; : > ex3
run_cmp "-X file"             -a -X ex1 $N
run_cmp "-X file2"            -a -X ex2 $N
run_cmp "-X empty"            -a -X ex3 $N
run_cmp "-X missing"          -a -X nosuch $N
run_cmp "--exclude-from"      -a --exclude-from=ex1 $N
run_cmp "-X and --exclude"    -a -X ex1 --exclude=a $N
run_cmp "-x"                  -x $N
# (not /proc/self: its descriptors are the program's own, and differ)
run_cmp "-x /proc"            -x /proc/sys/kernel/random
run_cmp "-x dev"              -sx /dev/shm

printf "\n[ files0-from and usage ]\n"
printf '%s\0%s\0' "$N/f1" "$N/a" > f0; printf '%s\0' "$N/f1" > f0b; printf '%s' "$N/f1" > f0c; : > f0e; printf '\0' > f0z; printf 'a\0\0b\0' > f0m; printf '%s\0nosuch\0%s\0' "$N/f1" "$N/d" > f0n; printf -- '-\0' > f0dash
run_cmp "--files0-from"       --files0-from=f0
run_cmp "--files0-from one"   --files0-from=f0b
run_cmp "--files0-from no NUL" --files0-from=f0c
run_cmp "--files0-from empty" --files0-from=f0e
run_cmp "--files0-from zero"  --files0-from=f0z
run_cmp "--files0-from mixed" --files0-from=f0m
run_cmp "--files0-from missing name" --files0-from=f0n
run_cmp "--files0-from missing" --files0-from=nosuch
run_cmp "--files0-from + arg" --files0-from=f0 $N
CMP_STDIN=f0 run_cmp "--files0-from -" --files0-from=-
CMP_STDIN=f0dash run_cmp "--files0-from - dash" --files0-from=-
run_cmp "--files0-from -c"    -c --files0-from=f0
run_cmp "--files0-from -s"    -s --files0-from=f0
run_cmp "no such option"      -z
run_cmp "no such long"        --bogus
run_cmp "amb option"          --s $N
run_cmp "amb option2"         --b $N
run_cmp "-- only"             --
run_cmp "bad arg"             --all=1 $N
run_cmp "missing arg"         -d

printf "\n[ Deep trees and a changing tree ]\n"
# Paths longer than PATH_MAX (4096), with more levels than directories are
# kept open for.
( mkdir long && cd long || exit 1
  name=$(printf 'd%.0s' $(seq 100)); i=0
  while [ $i -lt 50 ]; do mkdir "$name" && cd -P "$name" || exit 1; i=$((i + 1)); done
  head -c 1000000 /dev/urandom > leaf; ln -s leaf link; ln leaf hard )
for o in -s -a -c -x -aS "-d 3" --inodes -ab; do
    run_cmp "past PATH_MAX $o"    $o long
done
run_cmp "past PATH_MAX operand slash" -s long/
# (GNU itself stops with "File name too long" here under -L.)
act=$(ours -sL long 2>&1); exp=$(gnu -s long)
if [ "$act" = "$exp" ]; then
    PASS=$((PASS + 1)); echo "PASS past PATH_MAX -L"
else
    FAIL=$((FAIL + 1)); echo "FAIL past PATH_MAX -L" | cut -c1-200
fi
# Many short levels, with little stack and few descriptors to spare.
( mkdir chain && cd chain || exit 1
  i=0; while [ $i -lt 1500 ]; do mkdir a b && cd -P a || exit 1; i=$((i + 1)); done; echo x > leaf )
run_cmp "1500 levels"             -s chain
run_cmp "1500 levels -a"          -a chain
act=$(ulimit -n 64; ours -s chain 2>&1); exp=$(gnu -s chain)
if [ "$act" = "$exp" ]; then
    PASS=$((PASS + 1)); echo "PASS 1500 levels with 64 descriptors"
else
    FAIL=$((FAIL + 1)); echo "FAIL 1500 levels with 64 descriptors: $act"
fi
/usr/bin/rm -rf long chain
# The walk has a limit (64 KiB of path); reaching it must be said.
( mkdir huge && cd huge || exit 1
  name=$(printf 'd%.0s' $(seq 200)); i=0
  while [ $i -lt 340 ]; do mkdir "$name" && cd -P "$name" || exit 1; i=$((i + 1)); done )
ours -s huge > huge.out 2> huge.err; rc=$?
if [ "$rc" = 1 ] && grep -q "^du: cannot read directory 'huge/d.*': File name too long\$" huge.err; then
    PASS=$((PASS + 1)); echo "PASS the depth limit is reported"
else
    FAIL=$((FAIL + 1)); echo "FAIL the depth limit is reported (rc=$rc, $(wc -c < huge.err) bytes of messages)"
fi
/usr/bin/rm -rf huge
# An error while a directory is being listed is not taken for its end.
if can_inject; then
    mkdir -p listing/sub; echo x > listing/sub/a
    for when in 1 3; do
        exp=$(LC_ALL=C strace -o /dev/null -e trace=getdents64 -e inject=getdents64:error=EIO:when=$when /usr/bin/du -a listing 2>&1; echo "rc=$?")
        act=$(strace -o /dev/null -e trace=getdents64 -e inject=getdents64:error=EIO:when=$when "$BIN_DIR/du" -a listing 2>&1; echo "rc=$?")
        if [ "$act" = "$exp" ]; then
            PASS=$((PASS + 1)); echo "PASS a directory read error is reported (getdents $when)"
        else
            FAIL=$((FAIL + 1)); echo "FAIL a directory read error is reported (getdents $when)"; printf '%s\n--\n%s\n' "$exp" "$act"
        fi
    done
    /usr/bin/rm -rf listing
else
    skip_test "directory read errors (no usable strace)"
fi
# A directory replaced by a link after du has examined it is not followed.
# strace holds du just before it opens the directory.
if can_inject; then
    mkdir -p swap/tree/sub swap/victim; echo mine > swap/tree/sub/own
    head -c 3000000 /dev/zero > swap/victim/other
    (cd swap && strace -o trace -e trace=openat "$BIN_DIR/du" -a tree > /dev/null 2>&1)
    n=$(grep '^openat(' swap/trace | grep -n '[/"]sub",' | head -n 1 | cut -d: -f1)
    (cd swap && exec timeout 30 strace -o trace -e trace=openat -e inject=openat:delay_enter=3000000:when="$n" "$BIN_DIR/du" -a tree > out 2>&1) & du_pid=$!
    tries=0
    while ! grep -q '[/"]tree",' swap/trace 2>/dev/null && [ $tries -lt 200 ]; do sleep 0.05; tries=$((tries + 1)); done
    sleep 1
    mv swap/tree/sub swap/moved; ln -s ../victim swap/tree/sub
    wait $du_pid; rc=$?
    if [ -n "$n" ] && [ "$rc" = 1 ] && ! grep -q other swap/out && grep -q "cannot read directory 'tree/sub'" swap/out; then
        PASS=$((PASS + 1)); echo "PASS a directory swapped for a link is not followed"
    else
        FAIL=$((FAIL + 1)); echo "FAIL a directory swapped for a link is not followed (rc=$rc n=$n)"; cat swap/out
    fi
else
    skip_test "swapped directory (no usable strace)"
fi

# The smallest threshold cannot be negated (DISK-023).
cd "$TEST_TMP" && printf 'hello\n' > thr
for t in -8E -9223372036854775808 -9223372036854775807 8E 9223372036854775807 -9223372036854775809 -1 -4K -5K; do
    run_cmp "threshold $t" -t $t thr
done

# -X - reads the patterns from standard input (DISK-024).
printf 'f1\n' > "$TEST_TMP/patterns"
CMP_STDIN="$TEST_TMP/patterns" run_cmp "-X - from stdin" -X - -a $N

# Wildcard exclusions: which trailing part of a path they match (DISK-038).
for pat in 'a*' '*a' 'd*f1' 'a*/*' 'a/*' '*/f?' '?*1' '[ab]*' 'a?*b'; do
    run_cmp "exclude wildcard $pat" -a --exclude="$pat" $N
done

cd /; d=$(mktemp -d); printf 12345 > "$d/f"
run_expect "-A is --apparent-size" '' "5\t$d/f\n" 0 -A -B1 "$d/f"
rm -rf "$d"

# --chart (not in GNU): the biggest entries, upwards to the start.
mkdir -p "$TEST_TMP/chart/r/d"; head -c 6000 /dev/zero > "$TEST_TMP/chart/r/d/big"; head -c 10 /dev/zero > "$TEST_TMP/chart/r/d/tiny"; head -c 3000 /dev/zero > "$TEST_TMP/chart/r/f"
chart=$(cd "$TEST_TMP/chart" && COLUMNS=40 LC_ALL=C "$BIN_DIR/du" -b --chart=4 r | sed 's/ *|[ #-]*|//')

case $chart in
*"3000 +-- f "*"6000 | +-- big "*"+-+ d"*"+-+ r"*"100%") PASS=$((PASS + 1)); echo "PASS --chart" ;;
*) FAIL=$((FAIL + 1)); echo "FAIL --chart:"; echo "$chart" ;;
esac
if "$BIN_DIR/du" --chart --json >/dev/null 2>&1; then FAIL=$((FAIL + 1)); echo "FAIL --chart --json refused"
else PASS=$((PASS + 1)); echo "PASS --chart --json refused"; fi

print_summary
