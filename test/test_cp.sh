#!/bin/sh
# cp: differential tests against GNU cp 9.7 (C locale). References: GNU manual
# "cp invocation", POSIX cp. Each case runs in two fresh directories.
UTIL="cp"
. "$(dirname "$0")/testlib.sh"
# Both programs in one locale; test_quoting.sh covers the UTF-8 marks.
export LC_ALL=C
help_cmp
export TREE_CONTENT=1
export TREE_LINKS=1    # a copy must not pass for a hard link
SETUP='mkdir -p d/sub e; printf "one\n" > a; printf "two\n" > b; printf x > d/f; printf y > d/sub/g; ln -s a l; ln -s nowhere dang; ln -s d dl; ln a hard; mkfifo ff; : > empty; chmod 640 b; chmod 755 d; mkdir ro; printf z > ro/r; chmod 444 ro/r; chmod 555 ro; printf s > sp; truncate -s 100000 sp2; printf q >> sp2'

# run_tree_t: like run_tree, but every file gets the same timestamp first so
# that only the times set by cp are compared.
run_tree_t() {
    d="$1"; su="$2"; shift 2
    extra="${su#"$SETUP"}"
    run_tree "$d" "$SETUP; find . -exec touch -h -d '2000-01-01 00:00:00' {} +$extra" "$@"
}
printf "\n[ Basic file copies ]\n"
for args in "a z" "a b" "a empty" "a nosuch/z" "nosuch z" "a a" "a hard" "hard a" "l z" "dang z" "a e" "a d" "a e/" "a b e" "a b z" "a b nosuch" "a b a" "empty z" "b z" "a d/f" "ro/r z" "ro/r ro/r2" "a ro/z" "sp2 z" "l l2" "a l" "l a" "a dl" "a dl/" "d z" "dl z" "a dang"; do
    run_tree "cp $args" "$SETUP" $args
    run_tree "cp -v $args" "$SETUP" -v $args
    run_tree "cp -p $args" "$SETUP" -p $args
done
run_tree "cp -f unwritable" "$SETUP; chmod 444 b" -f a b
run_tree "cp unwritable" "$SETUP; chmod 444 b" a b
run_tree "cp -f unwritable dir" "$SETUP; chmod 555 e" -f a e
run_tree "cp into unwritable" "$SETUP; chmod 555 e" a e
run_tree "cp --remove-destination" "$SETUP; chmod 444 b" --remove-destination a b
run_tree "cp --remove-destination symlink" "$SETUP; ln -s a z" --remove-destination b z
run_tree "cp through symlink" "$SETUP; ln -s b z" a z
run_tree "cp through dangling" "$SETUP; ln -s nonex z" a z
run_tree "cp through dangling POSIXLY_CORRECT" "$SETUP; ln -s nonex z" a z
run_tree "cp -T" "$SETUP" -T a z
run_tree "cp -T dir" "$SETUP" -T a e
run_tree "cp -T extra" "$SETUP" -T a b z
run_tree "cp -t" "$SETUP" -t e a b
run_tree "cp -t missing" "$SETUP" -t nosuch a
run_tree "cp -t file" "$SETUP" -t a b
run_tree "cp -t -T" "$SETUP" -t e -T a
run_tree "cp -t twice" "$SETUP" -t e -t e a
run_tree "cp -t one dir" "$SETUP" -t e e
run_tree "cp -T trailing slash" "$SETUP" -T a z/
run_tree "cp trailing slash src" "$SETUP" a/ z
run_tree "cp --strip" "$SETUP" --strip-trailing-slashes a/ z
run_tree "cp no operand" ""
run_tree "cp one operand" "$SETUP" a
run_tree "cp dir no -r" "$SETUP" d z
run_tree "cp dir dir -r" "$SETUP" -r d e
run_tree "cp dot dir" "$SETUP" -r d/. e
run_tree "cp dotdot" "$SETUP" a ..
run_tree "cp . e" "$SETUP" a e/.

printf "\n[ Recursive ]\n"
for o in "-r" "-R" "-rv" "-rp" "-ra" "-a" "-rL" "-rH" "-rP" "-rd" "-rl" "-rs" "-rn" "-ru" "-rf" "-ri" "-rx" "-r --parents" "-r --copy-contents" "-r --no-preserve=mode" "-r --preserve=mode" "-r --preserve=timestamps" "-r --preserve=links" "-r --preserve=all" "-r --no-preserve=all" "-r --attributes-only" "-r --sparse=always" "-r --sparse=never" "-r --reflink=never" "-r --backup" "-r -b"; do
    run_tree "cp $o dir" "$SETUP" $o d z
    run_tree "cp $o dir existing" "$SETUP" $o d e
    run_tree "cp $o many" "$SETUP" $o d a l dl empty e
done
run_tree "cp -r into self" "$SETUP" -r d d/sub
run_tree "cp -r into self 2" "$SETUP" -r e e/x
# Nothing but the destination here: what else is copied before cp meets it
# depends on the order of the inode numbers, which differs between two trees.
run_tree "cp -r . into" "mkdir e" -r . e
run_tree "cp -a hard links" "$SETUP; ln a d/h2" -a . z
run_tree "cp -r hard links" "$SETUP; ln a d/h2" -r d e
run_tree "cp -rd hard links" "$SETUP; ln a d/h2" -rd d a e
run_tree "cp -a symlink loop" "$SETUP; ln -s .. d/sub/up" -a d z
run_tree "cp -rL symlink loop" "$SETUP; ln -s .. d/sub/up" -rL d z
run_tree "cp -rL" "$SETUP" -rL dl z
run_tree "cp -rH" "$SETUP" -rH dl z
run_tree "cp -rP" "$SETUP" -rP dl z
run_tree "cp -r dl/" "$SETUP" -r dl/ z
run_tree "cp -r unreadable dir" "$SETUP; chmod 000 d/sub" -r d z
run_tree "cp -r dir onto file" "$SETUP" -r d a
run_tree "cp -r file onto dir" "$SETUP; mkdir z" -r a z
run_tree "cp -r dir onto dir" "$SETUP; mkdir z" -r d z
run_tree "cp -r ro" "$SETUP" -r ro z
run_tree "cp -r ro -p" "$SETUP" -rp ro z
run_tree "cp -r ro existing" "$SETUP" -r ro e
run_tree "cp -r mode bits" "$SETUP; chmod 4755 d; chmod 1777 d/sub" -r d z
run_tree "cp -rp mode bits" "$SETUP; chmod 4755 d; chmod 1777 d/sub" -rp d z
run_tree "cp -ra fifo" "$SETUP" -ra ff z
run_tree "cp -r fifo" "$SETUP" -r ff z
run_tree "cp -r --copy-contents fifo" "$SETUP; echo hi > e/in" -r --copy-contents e z

printf "\n[ Links ]\n"
for o in -l -s -ls -lf -sf -sv -lv "-s -f" "-l -f" "-L -l" "-P -l" "-H -l" -sL -sP; do
    run_tree "cp $o" "$SETUP" $o a z
    run_tree "cp $o existing" "$SETUP" $o a b
    run_tree "cp $o symlink" "$SETUP" $o l z
    run_tree "cp $o dir" "$SETUP" $o a b e
    run_tree "cp $o dir/" "$SETUP" $o a e/
done
run_tree "cp -s relative" "$SETUP" -s d/f z
run_tree "cp -s relative in dir" "$SETUP" -s d/f e
run_tree "cp -s absolute" "$SETUP" -s "$PWD/a" e
run_tree "cp -s relative dir" "$SETUP" -s a d/f e
run_tree "cp -l dir" "$SETUP" -l d e
run_tree "cp -lr" "$SETUP" -lr d e
run_tree "cp -l same" "$SETUP" -l a hard
run_tree "cp -l same name" "$SETUP" -l a a
run_tree "cp -l and -s" "$SETUP" -l -s a z
run_tree "cp -lf same" "$SETUP" -lf a hard
run_tree "cp -L l" "$SETUP" -L l z
run_tree "cp -P l" "$SETUP" -P l z
run_tree "cp -H l" "$SETUP" -H l z
run_tree "cp -d l" "$SETUP" -d l z
run_tree "cp -a l" "$SETUP" -a l z
run_tree "cp -P l existing" "$SETUP" -P l b
run_tree "cp -P l existing link" "$SETUP; ln -s q z" -P l z
run_tree "cp -P l -f" "$SETUP; ln -s q z" -Pf l z
run_tree "cp -P dang" "$SETUP" -P dang z
run_tree "cp -L dang" "$SETUP" -L dang z
run_tree "cp -a hard hard" "$SETUP" -a a hard z
run_tree "cp -d hard hard" "$SETUP" -d a hard z
run_tree "cp --preserve=links hard hard" "$SETUP" --preserve=links a hard z

printf "\n[ Backup, update, interactive, no-clobber ]\n"
for o in -b "--backup" "--backup=none" "--backup=off" "--backup=simple" "--backup=never" "--backup=existing" "--backup=nil" "--backup=numbered" "--backup=t" "--backup=bogus" "--backup=n" "--backup=s" "-b -S .bak" "-S .bak" "--suffix=.orig" "--suffix=" "--suffix=/x" "-bS .bak --backup=numbered" "-bv" "-bf" "-bi" "-bn" "-bu" "--backup=numbered -v" "--backup=existing -v"; do
    run_tree "cp $o" "$SETUP" $o a b
    run_tree "cp $o twice" "$SETUP; cp a b; cp b a ; cp --backup=numbered a b" $o a b
    run_tree "cp $o dir" "$SETUP" $o a b e
    run_tree "cp $o same" "$SETUP" $o a a
    run_tree "cp $o -r" "$SETUP; cp -r d e" -r $o d e
done
run_tree "cp backup existing numbered" "$SETUP; : > b.~1~; : > b.~3~" --backup=existing a b
run_tree "cp backup numbered gap" "$SETUP; : > b.~1~; : > b.~9~; : > b.~x~; : > b.~09~" --backup=numbered a b
run_tree "cp backup 99" "$SETUP; : > b.~99~" --backup=numbered a b
for last in 99999999999999999999 18446744073709551615 99999999999999999999999; do
    run_tree "cp backup after number $last" "$SETUP; : > 'b.~$last~'; : > b.~7~" --backup=numbered a b
done
run_tree "cp backup existing, huge number" "$SETUP; : > 'b.~18446744073709551615~'" -b a b
run_tree "cp backup env" "$SETUP" -b a b
run_tree "cp backup symlink" "$SETUP; ln -s a z" -b b z
run_tree "cp backup dir existing" "$SETUP; mkdir z" -b -r d z
run_tree "cp backup f same" "$SETUP" -fb a a
run_tree "cp backup f same numbered" "$SETUP" -f --backup=numbered a a
run_tree "cp backup source is backup" "$SETUP; cp a a~" -b a~ a
run_tree "cp backup source is backup 2" "$SETUP; cp a a~" -b --backup=simple a a~
run_tree "cp -u newer" "$SETUP; touch -d 2001-01-01 b" -u a b
run_tree "cp -u older" "$SETUP; touch -d 2001-01-01 a" -u a b
run_tree "cp -u same" "$SETUP; touch -d 2001-01-01 a b" -u a b
run_tree "cp -u missing" "$SETUP" -u a z
run_tree "cp -u -v" "$SETUP; touch -d 2001-01-01 a" -uv a b
run_tree "cp -u -r" "$SETUP; cp -r d e; touch -d 2001-01-01 d/f" -ru d e
for u in all none none-fail older bogus a n "" ; do
    run_tree "cp --update=$u" "$SETUP; touch -d 2001-01-01 b" --update=$u a b
    run_tree "cp --update=$u new" "$SETUP" --update=$u a z
    run_tree "cp --update=$u -v" "$SETUP; touch -d 2001-01-01 b" -v --update=$u a b
    run_tree "cp --update=$u dir" "$SETUP" -r --update=$u d e
done
run_tree "cp --update" "$SETUP; touch -d 2001-01-01 b" --update a b
run_tree "cp -n" "$SETUP" -n a b
run_tree "cp -n new" "$SETUP" -n a z
run_tree "cp -nv" "$SETUP" -nv a b
run_tree "cp -n -i" "$SETUP" -n -i a b
run_tree "cp -i -n" "$SETUP" -i -n a b
run_tree "cp -nn" "$SETUP" -nn a b
run_tree "cp -n -u" "$SETUP" -n -u a b
run_tree "cp -n -r" "$SETUP" -nr d e
run_tree "cp -i yes" "$SETUP" -i a b
TREE_STDIN=/dev/null run_tree "cp -i eof" "$SETUP" -i a b
printf 'y\n' > "$TEST_TMP/yes"; printf 'n\n' > "$TEST_TMP/no"; printf 'yes please\nyes\n' > "$TEST_TMP/yes2"; printf '\n' > "$TEST_TMP/nl"; printf 'Y' > "$TEST_TMP/Y"
for r in yes no yes2 nl Y; do
    TREE_STDIN="$TEST_TMP/$r" run_tree "cp -i answer $r" "$SETUP" -i a b
    TREE_STDIN="$TEST_TMP/$r" run_tree "cp -i answer $r multi" "$SETUP" -i a b e
    TREE_STDIN="$TEST_TMP/$r" run_tree "cp -i answer $r unwritable" "$SETUP; chmod 444 b" -i a b
    TREE_STDIN="$TEST_TMP/$r" run_tree "cp -if answer $r unwritable" "$SETUP; chmod 444 b" -if a b
    TREE_STDIN="$TEST_TMP/$r" run_tree "cp -i answer $r -r" "$SETUP; cp -r d z" -ir d z
    TREE_STDIN="$TEST_TMP/$r" run_tree "cp -i answer $r new" "$SETUP" -i a z
done

printf "\n[ Preserve and attributes ]\n"
for o in -p --preserve --preserve=mode --preserve=ownership --preserve=timestamps --preserve=links --preserve=all --preserve=mode,timestamps --preserve=context --preserve=xattr --preserve=bogus --preserve=a "--preserve=mode --no-preserve=mode" --no-preserve=mode --no-preserve=all --no-preserve=timestamps --no-preserve=bogus "-p --no-preserve=ownership" -a "--attributes-only" "--attributes-only -p" "--attributes-only -r" "--attributes-only -l"; do
    run_tree "cp $o" "$SETUP; touch -d 2001-02-03 a; chmod 4750 a" $o a z
    run_tree "cp $o existing" "$SETUP; touch -d 2001-02-03 a; chmod 4750 a" $o a b
    run_tree "cp $o existing mode" "$SETUP; chmod 600 b; touch -d 2001-02-03 a" $o a b
done
TREE_TIMES=1 run_tree_t "cp -p times" "$SETUP; touch -d '2001-02-03 04:05:06.789' a" -p a z
TREE_TIMES=1 run_tree_t "cp --preserve=timestamps times" "$SETUP; touch -d '2001-02-03 04:05:06.789' a" --preserve=timestamps a z
TREE_TIMES=1 run_tree_t "cp -p times dir" "$SETUP; touch -d '2001-02-03 04:05:06.789' d d/f" -rp d z
TREE_TIMES=1 run_tree_t "cp -p symlink times" "$SETUP; touch -h -d '2001-02-03' l" -P -p l z
TREE_TIMES=1 run_tree_t "cp -a symlink times" "$SETUP; touch -h -d '2001-02-03' l" -a l z
TREE_TIMES=1 run_tree_t "cp -p times existing" "$SETUP; touch -d '2001-02-03 04:05:06.789' a" -p a b
TREE_TIMES=1 run_tree_t "cp -a times" "$SETUP; touch -d '2001-02-03 04:05:06.789' a d d/f" -a a d z
run_tree "cp umask 077" "$SETUP" a z
TREE_UMASK=077 run_tree "cp umask 077" "$SETUP" a z
TREE_UMASK=077 run_tree "cp umask 077 dir" "$SETUP" -r d z
TREE_UMASK=000 run_tree "cp umask 000 mode b" "$SETUP" b z
TREE_UMASK=077 run_tree "cp umask 077 -p" "$SETUP" -p b z
TREE_UMASK=077 run_tree "cp umask 077 --no-preserve=mode" "$SETUP" --no-preserve=mode b z
TREE_UMASK=022 run_tree "cp --no-preserve=mode dir" "$SETUP" -r --no-preserve=mode d z
TREE_UMASK=022 run_tree "cp --no-preserve=mode existing" "$SETUP; chmod 600 b" --no-preserve=mode a b
TREE_UMASK=277 run_tree "cp umask 277 dir" "$SETUP" -r d z
TREE_UMASK=277 run_tree "cp umask 277 file" "$SETUP" a z
TREE_UMASK=077 run_tree "cp umask 077 ro dir" "$SETUP" -r ro z
run_tree "cp executable" "$SETUP; chmod 755 a" a z
run_tree "cp setuid" "$SETUP; chmod 4755 a" a z
run_tree "cp setuid -p" "$SETUP; chmod 4755 a" -p a z
run_tree "cp setgid dir" "$SETUP; chmod 2755 d" -r d z
run_tree "cp sticky dir" "$SETUP; chmod 1755 d" -r d z
run_tree "cp unreadable file" "$SETUP; chmod 000 a" a z
run_tree "cp unreadable file -f" "$SETUP; chmod 000 a" -f a z
run_tree "cp unreadable file onto" "$SETUP; chmod 000 a" a b

printf "\n[ Sparse and data ]\n"
for s in never auto always bogus a n; do
    run_tree "cp --sparse=$s" "$SETUP" --sparse=$s sp2 z
    run_tree "cp --sparse=$s small" "$SETUP; printf '\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0' > zeros" --sparse=$s zeros z
    run_tree "cp --sparse=$s empty" "$SETUP" --sparse=$s empty z
    # The allocated blocks tell whether holes were kept, made or filled.
    TREE_BLOCKS=1 run_tree "cp --sparse=$s: blocks of a file with a hole" 'truncate -s 1M holes; printf q >> holes' --sparse=$s holes z
    TREE_BLOCKS=1 run_tree "cp --sparse=$s: blocks of a file of zeros" 'head -c 1048576 /dev/zero > zeros; printf q >> zeros' --sparse=$s zeros z
done
for r in auto always never bogus; do
    run_tree "cp --reflink=$r" "$SETUP" --reflink=$r a z
done
run_tree "cp --reflink" "$SETUP" --reflink a z
run_tree "cp --reflink --sparse=always" "$SETUP" --reflink --sparse=always a z
run_tree "cp --sparse=never --reflink" "$SETUP" --sparse=never --reflink=always a z
run_tree "cp large" "$SETUP; seq 1 400000 > big" big z
run_tree "cp large -r" "$SETUP; seq 1 400000 > big" -r big z
run_tree "cp /dev/null" "$SETUP" /dev/null z
run_tree "cp /dev/zero head" "$SETUP" -r /dev/null e
run_tree "cp -a /dev/null" "$SETUP" -a /dev/null z
run_tree "cp --debug" "$SETUP" --debug a z
run_tree "cp --debug sparse" "$SETUP" --debug sp2 z
run_tree "cp --debug always" "$SETUP" --debug --sparse=always a z
run_tree "cp --debug reflink never" "$SETUP" --debug --reflink=never a z
run_tree "cp --debug existing" "$SETUP" --debug a b
run_tree "cp --debug -r" "$SETUP" --debug -r d z
run_tree "cp --debug -l" "$SETUP" --debug -l a z
run_tree "cp --debug -s" "$SETUP" --debug -s a z
run_tree "cp --debug -n" "$SETUP" --debug -n a b
run_tree "cp --debug -u" "$SETUP" --debug -u a b
run_tree "cp --debug --update=none" "$SETUP" --debug --update=none a b

printf "\n[ --parents and misc ]\n"
run_tree "cp --parents" "$SETUP" --parents d/sub/g e
run_tree "cp --parents -v" "$SETUP" --parents -v d/sub/g e
run_tree "cp --parents existing" "$SETUP; mkdir -p e/d" --parents d/sub/g e
run_tree "cp --parents -p" "$SETUP; touch -d 2001-01-01 d d/sub" --parents -p d/sub/g e
run_tree "cp --parents -a" "$SETUP" --parents -a d/sub/g e
run_tree "cp --parents file" "$SETUP" --parents a e
run_tree "cp --parents dir" "$SETUP" --parents -r d/sub e
run_tree "cp --parents several" "$SETUP" --parents d/f d/sub/g a e
run_tree "cp --parents no dir" "$SETUP" --parents d/f z
run_tree "cp --parents file dest" "$SETUP" --parents a b
run_tree "cp --parents absolute" "$SETUP" --parents "$PWD/d/f" e
run_tree "cp --parents dotdot" "$SETUP" --parents ../x e
run_tree "cp --parents missing" "$SETUP" --parents nosuch/x e
run_tree "cp --parents non-dir" "$SETUP" --parents a/x e
run_tree "cp --parents -t" "$SETUP" --parents -t e d/f
run_tree "cp --parents mode" "$SETUP; chmod 500 d d/sub" --parents d/sub/g e
run_tree "cp --parents mode -p" "$SETUP; chmod 500 d d/sub" --parents -p d/sub/g e
run_tree "cp --path" "$SETUP" --path d/f e
run_tree "cp same file twice" "$SETUP" a a e
run_tree "cp same file twice ./" "$SETUP" a ./a e
run_tree "cp same file twice -b" "$SETUP" -b a a e
run_tree "cp same dest twice" "$SETUP" a d/f d/f e
run_tree "cp same base" "$SETUP; echo q > e/b" a d/f e
run_tree "cp same names" "$SETUP; mkdir x; echo q > x/a" a x/a e
run_tree "cp just-created" "$SETUP; mkdir x; echo q > x/a" a x/a e
run_tree "cp just-created -b" "$SETUP; mkdir x; echo q > x/a" -b a x/a e
run_tree "cp just-created numbered" "$SETUP; mkdir x; echo q > x/a" --backup=numbered a x/a e
run_tree "cp -v multiple" "$SETUP" -v a b l empty e
run_tree "cp -vr" "$SETUP" -vr d e
run_tree "cp -vf" "$SETUP; chmod 444 b" -vf a b
run_tree "cp -vi" "$SETUP" -vi a b
run_tree "cp bad option" "$SETUP" -z a b
run_tree "cp bad long option" "$SETUP" --bogus a b
run_tree "cp amb option" "$SETUP" --pa a b
run_tree "cp -- " "$SETUP" -- -a z
run_tree "cp file named -" "$SETUP; echo q > ./-x" -- -x z
run_tree "cp empty name" "$SETUP" "" z
run_tree "cp to empty name" "$SETUP" a ""
run_tree "cp long name" "$SETUP" a "$(printf 'n%.0s' $(seq 300))"
run_tree "cp -Z" "$SETUP" -Z a z
run_tree "cp --context" "$SETUP" --context a z
run_tree "cp --keep-directory-symlink" "$SETUP; mkdir real; ln -s real z" -r --keep-directory-symlink d z
run_tree "cp -r symlink dest dir" "$SETUP; ln -s e z" -r d z
run_tree "cp -r symlink dest dir/" "$SETUP; ln -s e z" -r d z/
run_tree "cp dir symlink to dir dest" "$SETUP" a dl
run_tree "cp onto symlink dir" "$SETUP" a dl/

# A directory that cannot be read to its end must make the copy fail (strace
# injects the read error). 3000 names need more than one read.
for when in 1 2; do
    d=$(mktemp -d); mkdir "$d/src"; (cd "$d/src" && seq 1 3000 | xargs touch)
    if can_inject; then
        (cd "$d" && strace -o /dev/null -e trace=getdents64 -e inject=getdents64:error=EIO:when=$when "$BIN_DIR/cp" -r src dst > out 2>&1); rc=$?
        if [ "$rc" -eq 1 ] && [ "$(cat "$d/out")" = "cp: cannot access 'src': Input/output error" ]; then
            PASS=$((PASS + 1)); echo "PASS cp -r reports read error $when"
        else
            FAIL=$((FAIL + 1)); echo "FAIL cp -r reports read error $when (rc=$rc: $(head -n 3 "$d/out"))"
        fi
    else
        skip_test "cp -r reports read error $when (no strace)"
    fi
done

# cp -lf to another file system fails and keeps the destination.
other=$(mktemp /dev/shm/cptest.XXXXXX 2>/dev/null)
if [ -n "$other" ] && [ "$(stat -c %d "$other")" != "$(stat -c %d "$TEST_TMP")" ]; then
    TREE_CONTENT=1 run_tree "cp -lf across devices keeps dest" "$SETUP" -lf "$other" a
else
    skip_test "cp -lf across devices (no second file system)"
fi
[ -z "$other" ] || rm -f "$other"

# --reflink=always. Where the file system cannot clone it must fail and change
# nothing (GNU empties an existing destination); where it can, GNU is the oracle.
probe=$(mktemp -d); echo x > "$probe/s"
if /usr/bin/cp --reflink=always "$probe/s" "$probe/c" 2>/dev/null; then
    echo "[ --reflink=always: this file system clones ]"
    for o in "" -f --remove-destination -b --backup=numbered -v --debug -p "--sparse=auto"; do
        TREE_CONTENT=1 run_tree "cp --reflink=always $o over a longer file" 'echo SRC > s; echo PRECIOUS-AND-LONGER > d' --reflink=always $o s d
        TREE_CONTENT=1 run_tree "cp --reflink=always $o new file" 'head -c 100000 /dev/zero > s' --reflink=always $o s d
    done
    for o in "" --debug; do
        TREE_CONTENT=1 run_tree "cp default $o clones" 'echo SRC > s; echo PRECIOUS-AND-LONGER > d' $o s d
    done
    TREE_CONTENT=1 run_tree "cp --reflink=always empty file over data" ': > s; echo data > d' --reflink=always s d
    TREE_CONTENT=1 run_tree "cp -r --reflink=always" 'mkdir t; echo a > t/a; ln -s a t/l' -r --reflink=always t u
else
    for o in "" -f --remove-destination -b --backup=numbered; do
        d=$(mktemp -d); echo SRC > "$d/s"; echo PRECIOUS > "$d/d"
        (cd "$d" && ours --reflink=always $o s d > "$TEST_TMP/reflink.out" 2>&1); rc=$?
        if [ "$rc" -eq 1 ] && [ "$(cat "$d/d")" = PRECIOUS ] && [ "$(ls "$d" | tr '\n' ' ')" = "d s " ] &&
            grep -q "^cp: failed to clone 'd' from 's': " "$TEST_TMP/reflink.out"; then
            PASS=$((PASS + 1)); echo "PASS cp --reflink=always $o keeps an existing destination"
        else
            FAIL=$((FAIL + 1)); echo "FAIL cp --reflink=always $o keeps an existing destination (rc=$rc, $(cat "$TEST_TMP/reflink.out"))"
        fi
    done
    TREE_CONTENT=1 run_tree "cp --reflink=always new file fails" 'echo SRC > s' --reflink=always s d
    TREE_CONTENT=1 run_tree "cp --reflink=auto falls back" 'echo SRC > s; echo longer-data > d' --reflink=auto s d
fi
rm -rf "$probe"
run_tree "cp --reflink=always -n existing" "$SETUP" -n --reflink=always a b
run_tree "cp --reflink=always --attributes-only" "$SETUP" --attributes-only --reflink=always a b
# -a and --preserve=xattr take the extended attributes along, files and
# directories alike; without them nothing is carried over.
xa="$TEST_TMP/xattr"; mkdir -p "$xa/src/sub"; echo data > "$xa/src/f"
xattr_set() { python3 -I -c 'import os,sys; os.setxattr(sys.argv[1], "user.t", sys.argv[2].encode())' "$1" "$2" 2>/dev/null; }
xattr_get() { python3 -I -c 'import os,sys; print(os.getxattr(sys.argv[1], "user.t").decode())' "$1" 2>/dev/null; }
if command -v python3 > /dev/null 2>&1 && xattr_set "$xa/src/f" one && xattr_set "$xa/src/sub" two; then
    for mode in "-a" "-r --preserve=xattr"; do
        rm -rf "$xa/out"
        # shellcheck disable=SC2086
        "$BIN_DIR/cp" $mode "$xa/src" "$xa/out" > /dev/null 2>&1
        if [ "$(xattr_get "$xa/out/f")" = one ] && [ "$(xattr_get "$xa/out/sub")" = two ]; then
            PASS=$((PASS + 1)); echo "PASS cp $mode keeps extended attributes"
        else
            FAIL=$((FAIL + 1)); echo "FAIL cp $mode keeps extended attributes"
        fi
    done
    rm -rf "$xa/out"; "$BIN_DIR/cp" -r "$xa/src" "$xa/out" > /dev/null 2>&1
    if [ -z "$(xattr_get "$xa/out/f")" ]; then
        PASS=$((PASS + 1)); echo "PASS cp -r leaves extended attributes behind"
    else
        FAIL=$((FAIL + 1)); echo "FAIL cp -r leaves extended attributes behind"
    fi
else
    skip_test "cp extended attributes (needs python3 and user xattrs)"
fi

# --preserve=mode takes the POSIX ACLs along. Without them the group bits of a
# file with an ACL (the mask) would go to its owning group.
mkdir -p "$TEST_TMP/aclprobe"; : > "$TEST_TMP/aclprobe/f"
if setfacl -m u:nobody:rw "$TEST_TMP/aclprobe/f" 2>/dev/null; then
    ACL='echo s > secret; chmod 600 secret; setfacl -m u:nobody:rw secret; echo p > plain; chmod 640 plain
         mkdir tree; setfacl -d -m u:nobody:rx tree; setfacl -m u:daemon:rx tree; echo f > tree/f
         mkdir bare; echo b > bare/f; mkdir dflt; setfacl -d -m u:nobody:rwx dflt
         echo q > old; chmod 600 old; setfacl -m u:daemon:rwx old; mkfifo ff; setfacl -m u:nobody:rw ff
         mkdir -p par/in out; setfacl -m u:nobody:rx par/in; echo x > par/in/f'
    acl_cmp() {
        description="$1"; shift
        base="$TEST_TMP/acl"; rm -rf "$base"; mkdir -p "$base/g" "$base/o"
        for x in g o; do (cd "$base/$x" && eval "$ACL"); done
        (cd "$base/g" && LC_ALL=C gnu "$@" > ../g.out 2>&1; echo $? > ../g.rc)
        (cd "$base/o" && LC_ALL=C ours "$@" > ../o.out 2>&1; echo $? > ../o.rc)
        for x in g o; do (cd "$base/$x" && find . | sort | xargs -d '\n' getfacl -n -P) > "$base/$x.acl" 2>&1; done
        if cmp -s "$base/g.out" "$base/o.out" && cmp -s "$base/g.rc" "$base/o.rc" && cmp -s "$base/g.acl" "$base/o.acl"; then
            PASS=$((PASS + 1)); echo "PASS $description"
        else
            FAIL=$((FAIL + 1)); echo "FAIL $description"; diff "$base/g.acl" "$base/o.acl" | head -12
        fi
    }
    for o in -p -a --preserve=mode -dR "-R --preserve=mode" --attributes-only "-p --attributes-only" ""; do
        acl_cmp "acl: cp $o file"                 $o -r secret copy
        acl_cmp "acl: cp $o over a file with one" $o -r plain old
        acl_cmp "acl: cp $o tree"                 $o -r tree copy
        acl_cmp "acl: cp $o into a default ACL"   $o -r plain dflt/x
        acl_cmp "acl: cp $o onto a default ACL"   $o -r bare/. dflt/
    done
    acl_cmp "acl: cp -a fifo" -a ff copy
    acl_cmp "acl: cp -p --parents" -rp --parents par/in/f out
    # A destination that cannot store ACLs: said, and no wider than before.
    if strace -o /dev/null -e trace=fsetxattr -e inject=fsetxattr:error=EOPNOTSUPP true 2>/dev/null; then
        base="$TEST_TMP/aclfail"; mkdir -p "$base"
        (cd "$base" && echo s > secret && chmod 600 secret && setfacl -m u:nobody:rw secret &&
            strace -f -o trace -e trace=fsetxattr -e inject=fsetxattr:error=EOPNOTSUPP "$BIN_DIR/cp" -p secret out 2> err)
        rc=$?
        if [ "$rc" = 1 ] && [ "$(stat -c %a "$base/out")" = 600 ] && [ "$(cat "$base/err")" = "cp: preserving permissions for 'out': Operation not supported" ]; then
            PASS=$((PASS + 1)); echo "PASS acl: a lost ACL gives the group nothing it did not have"
        else
            FAIL=$((FAIL + 1)); echo "FAIL acl: a lost ACL (rc=$rc mode $(stat -c %a "$base/out"))"; cat "$base/err"
        fi
    else
        skip_test "acl: lost ACL (no usable strace)"
    fi
else
    skip_test "ACL preservation (needs setfacl and a file system with ACLs)"
fi
# A directory of the source replaced by a link while cp runs is not followed.
# strace holds cp before the call that matches PATTERN while the test swaps
# tree/a/sub for a link to a directory outside the tree.
swap_race() { # DESC SYSCALL PATTERN ARGS...
    description="$1"; call="$2"; pattern="$3"; shift 3
    base="$TEST_TMP/swap"
    swap_setup() {
        chmod -R u+rwx "$base" 2>/dev/null; rm -rf "$base"; mkdir -p "$base/tree/a/sub" "$base/victim"
        echo mine > "$base/tree/a/sub/data"; echo VICTIM > "$base/victim/data"; echo VICTIM > "$base/victim/other"
    }
    swap_setup
    (cd "$base" && strace -o trace -e trace="$call" "$BIN_DIR/cp" "$@" > /dev/null 2>&1)
    n=$(grep "^$call(" "$base/trace" | grep -n -e "$pattern" | head -n 1 | cut -d: -f1)
    swap_setup
    (cd "$base" && exec timeout 30 strace -o trace -e trace="$call" -e inject="$call":delay_enter=3000000:when="${n:-1}" "$BIN_DIR/cp" "$@" > out 2>&1) & cp_pid=$!
    tries=0
    while [ "$(cat "$base/trace" 2>/dev/null | grep -c "^$call(")" -lt $((${n:-1} - 1)) ] && [ $tries -lt 200 ]; do sleep 0.05; tries=$((tries + 1)); done
    sleep 1
    mv "$base/tree/a/sub" "$base/moved"; ln -s "$base/victim" "$base/tree/a/sub"
    wait $cp_pid
    if [ -n "$n" ] && ! grep -r -q VICTIM "$base/copy" 2>/dev/null && [ "$(cat "$base/victim/data")" = VICTIM ]; then
        PASS=$((PASS + 1)); echo "PASS $description"
    else
        FAIL=$((FAIL + 1)); echo "FAIL $description (call $n)"; cat "$base/out"; (cd "$base" && find copy | head)
    fi
}
if can_inject; then
    swap_race "cp -r: directory swapped before a file is examined" statx '[/"]data", AT_' -r tree copy
    swap_race "cp -r: directory swapped before it is listed" openat '[/"]sub", .*O_DIRECTORY' -r tree copy
    swap_race "cp -r: directory swapped before a file is read" openat '[/"]data", O_RDONLY' -r tree copy
    swap_race "cp -a: directory swapped before a file is read" openat '[/"]data", O_RDONLY' -a tree copy
    # cp -al makes hard links to the source files.
    swap_race "cp -al: directory swapped before a file is linked" linkat '[/"]data", ' -al tree copy
else
    skip_test "cp source swap races (no usable strace)"
fi
# The same for the destination: a directory of the copy replaced by a link to
# "victim" while cp runs must leave victim as it was. strace holds cp before
# the call that matches PATTERN while the test swaps SWAP.
dest_race() { # DESC SYSCALL PATTERN SWAP ARGS...
    description="$1"; call="$2"; pattern="$3"; swap="$4"; shift 4
    base="$TEST_TMP/destswap"
    dest_setup() {
        chmod -R u+rwx "$base" 2>/dev/null; rm -rf "$base"; mkdir -p "$base/tree/a/sub" "$base/victim" "$base/out"
        echo mine > "$base/tree/a/sub/data"; echo VICTIM > "$base/victim/other"
        chmod 777 "$base/tree/a/sub"; chmod 700 "$base/victim"; chmod 600 "$base/victim/other"
        touch -d '2001-01-01 00:00:00' "$base/victim/other" "$base/victim"
    }
    victim_state() { find "$base/victim" -printf '%P %m %T@ %s\n' | sort; cat "$base/victim/other"; }
    dest_setup
    (cd "$base" && strace -o trace -e trace="$call" "$BIN_DIR/cp" "$@" > /dev/null 2>&1)
    n=$(grep "^$call(" "$base/trace" | grep -n -e "$pattern" | head -n 1 | cut -d: -f1)
    dest_setup
    before=$(victim_state)
    (cd "$base" && exec timeout 30 strace -o trace -e trace="$call" -e inject="$call":delay_enter=3000000:when="${n:-1}" "$BIN_DIR/cp" "$@" > msgs 2>&1) & cp_pid=$!
    tries=0
    while [ "$(cat "$base/trace" 2>/dev/null | grep -c "^$call(")" -lt $((${n:-1} - 1)) ] && [ $tries -lt 200 ]; do sleep 0.05; tries=$((tries + 1)); done
    sleep 1
    swapped=no
    mv "$base/$swap" "$base/moved" && ln -s "$base/victim" "$base/$swap" && swapped=yes
    wait $cp_pid
    if [ -n "$n" ] && [ "$swapped" = yes ] && [ "$(victim_state)" = "$before" ]; then
        PASS=$((PASS + 1)); echo "PASS $description"
    else
        FAIL=$((FAIL + 1)); echo "FAIL $description (call $n, swapped $swapped)"; cat "$base/msgs"; victim_state
    fi
}
if can_inject; then
    dest_race "cp -r: destination directory swapped before a file is created" openat '[/"]data", O_WRONLY' copy/a/sub -r tree copy
    dest_race "cp -a: destination directory swapped before its times and mode are set" utimensat '[/"]sub", \[' copy/a/sub -a tree copy
    dest_race "cp --parents: destination directory swapped before a file is created" openat '[/"]data", O_WRONLY' out/tree/a/sub -a --parents tree/a/sub/data out
else
    skip_test "cp destination swap races (no usable strace)"
fi
# A copy deeper than PATH_MAX can be written.
d="$TEST_TMP/deepdst"; mkdir -p "$d"
name=$(printf 'n%.0s' $(seq 200))
long=$(i=0; while [ $i -lt 19 ]; do printf '%s/' "$name"; i=$((i + 1)); done)in
( cd "$d" && mkdir -p "src/$name/$name" && echo deep > "src/$name/$name/file" && ln -s file "src/$name/$name/link" && mkfifo "src/$name/$name/pipe" &&
  i=0; while [ $i -lt 19 ]; do mkdir "$name" && cd -P "$name" || exit 1; i=$((i + 1)); done )
if (cd "$d" && ours -a src "$long" > out 2>&1) &&
    (cd "$d" && i=0; while [ $i -lt 19 ]; do cd -P "$name" || exit 1; i=$((i + 1)); done
     cd -P "in/$name/$name" && [ "$(cat file)" = deep ] && [ "$(readlink link)" = file ] && [ -p pipe ] &&
     [ "$(stat -c %y .)" = "$(stat -c %y "$d/src/$name/$name")" ]); then
    PASS=$((PASS + 1)); echo "PASS cp -a writes destinations past PATH_MAX"
else
    FAIL=$((FAIL + 1)); echo "FAIL cp -a writes destinations past PATH_MAX"; head -c 300 "$d/out"; echo
fi
/usr/bin/rm -rf "$d"
# Destinations that go through symbolic links do so as in GNU.
LINKED='mkdir -p src/dir out real; echo new > src/f; echo x > src/dir/inner; echo old > out/target; ln -s ../out/target dst_f; mkdir dst; ln -s ../out/target dst/f; ln -s ../out dst/dir; ln -s real lk; chmod 750 src'
run_tree "cp -r onto a file link in the destination" "$LINKED" -r src/. dst
run_tree "cp -a onto a file link in the destination" "$LINKED" -a src/. dst
run_tree "cp -rp -T a directory link with a slash" "$LINKED" -rpT src lk/
run_tree "cp -r --copy-contents --keep-directory-symlink" "$LINKED; rm dst/f" -r --copy-contents --keep-directory-symlink --preserve=mode src/. dst
run_tree "cp -rp --parents through a directory link" "$LINKED; mkdir -p out/src; ln -s ../out/src real/src" -rp --parents src/dir real
run_tree "cp -rb into an existing tree" "$LINKED; rm dst/dir; mkdir -p dst/dir; echo y > dst/dir/inner" -rbv src/. dst

# A source deeper than PATH_MAX is copied when the copy's names are shorter.
d="$TEST_TMP/deepsrc"; mkdir -p "$d"
name=$(printf 'n%.0s' $(seq 200))
( cd "$d" && i=0; while [ $i -lt 19 ]; do mkdir "$name" && cd -P "$name" || exit 1; i=$((i + 1)); done
  mkdir -p "in/$name/$name" && cd -P "in/$name/$name" && mkdir sub && echo deep > sub/file && ln -s file sub/link )
prefix=$(i=0; while [ $i -lt 19 ]; do printf '%s/' "$name"; i=$((i + 1)); done)
# (the operand is just short enough; the files below it are not)
long="$prefix"in
if (cd "$d" && ours -r "$long" got > out 2>&1) && [ "$(cat "$d/got/$name/$name/sub/file")" = deep ] && [ "$(readlink "$d/got/$name/$name/sub/link")" = file ]; then
    PASS=$((PASS + 1)); echo "PASS cp -r reads sources past PATH_MAX"
else
    FAIL=$((FAIL + 1)); echo "FAIL cp -r reads sources past PATH_MAX"; head -c 300 "$d/out"; echo
fi
/usr/bin/rm -rf "$d"

# sysfs reports a size of 4096 for files that hold a few bytes.
d=$(mktemp -d); f=/sys/devices/system/cpu/online
if [ -r "$f" ]; then
    if ours "$f" "$d/got" > "$d/out" 2>&1 && cat "$f" | cmp -s - "$d/got"; then
        PASS=$((PASS + 1)); echo "PASS cp of a sysfs file copies what it holds"
    else
        FAIL=$((FAIL + 1)); echo "FAIL cp of a sysfs file: $(wc -c < "$d/got") bytes"
    fi
else
    skip_test "cp of a sysfs file (no sysfs)"
fi
/usr/bin/rm -rf "$d"
run_tree "--p leaves out the --path alias"  ':' --p

cd /; print_summary
