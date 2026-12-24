#!/bin/sh
# rm: differential tests against GNU rm 9.7 (C locale) using run_tree. Answers
# for prompts come from TREE_STDIN; without it standard input is /dev/null.
UTIL="rm"
. "$(dirname "$0")/testlib.sh"
# Both programs in one locale; test_quoting.sh covers the UTF-8 marks.
export LC_ALL=C
S='echo x > a; : > empty; echo y > b; mkdir d; echo z > d/f; mkdir d/sub; echo w > d/sub/g; mkdir e; ln -s a sl; ln -s d sd; ln -s nowhere dang; mkfifo ff; echo r > ro; chmod 444 ro; mkdir full; touch full/1 full/2 full/3; mkdir ro_dir; touch ro_dir/f; chmod 555 ro_dir; touch "sp ace"'
yes_all="$(mktemp)"; yes y | head -50 > "$yes_all"
no_all="$(mktemp)"; yes n | head -50 > "$no_all"
mixed="$(mktemp)"; printf 'y\nn\ny\nn\ny\nn\ny\nn\n' > "$mixed"

printf "\n[ Plain removal ]\n"
for f in a empty sl sd dang ff ro "sp ace" nofile e d d/f d/sub; do
    run_tree "rm $f"               "$S" "$f"
    run_tree "rm -f $f"            "$S" -f "$f"
    run_tree "rm -r $f"            "$S" -r "$f"
    run_tree "rm -rf $f"           "$S" -rf "$f"
    run_tree "rm -d $f"            "$S" -d "$f"
    run_tree "rm -v $f"            "$S" -v "$f"
    run_tree "rm -rv $f"           "$S" -rv "$f"
done
run_tree "several"                 "$S" a b empty
# One line answers one prompt, however long it is (FSOP-018).
long_answer="$(mktemp)"; { printf '%0256d' 0 | tr 0 n; printf 'y\nn\n'; } > "$long_answer"
TREE_STDIN="$long_answer" run_tree "-i a long answer line"  "$S" -i a b
{ printf 'y'; printf '%05000d\n' 0; printf 'n\n'; } > "$long_answer"
TREE_STDIN="$long_answer" run_tree "-i a long yes"          "$S" -i a b

# A -v line longer than 256 bytes once ended all later output (INFRA-012).
long=$(printf '%0200d' 0)
long_setup="mkdir $long; touch $long/$long short"
run_tree "-v long path"            "$long_setup" -v "$long/$long" short
run_tree "-rv long path"           "$long_setup" -rv "$long" short
run_tree "several with missing"    "$S" a nofile b
run_tree "several -f missing"      "$S" -f a nofile b
run_tree "-R"                      "$S" -R d
run_tree "--recursive"             "$S" --recursive d
run_tree "--force"                 "$S" --force nofile
run_tree "--dir"                   "$S" --dir e
run_tree "--verbose"               "$S" --verbose a
run_tree "-rf on missing"          "$S" -rf nofile
run_tree "-rd"                     "$S" -rd d
run_tree "-r on file"              "$S" -r a
run_tree "-r symlink to dir"       "$S" -r sd
run_tree "-r symlink to dir slash" "$S" -r sd/
run_tree "rm sd/ (no -r)"          "$S" sd/
run_tree "trailing slash on file"  "$S" a/
run_tree "trailing slash on dir"   "$S" -r d/
run_tree "double slash"            "$S" -r d//
run_tree "path with dots"          "$S" ./a
run_tree "dir/sub with dots"       "$S" -r ./d/./sub
run_tree "read-only dir contents"  "$S" -r ro_dir
run_tree "-rf read-only dir"       "$S" -rf ro_dir
run_tree "file in read-only dir"   "$S" ro_dir/f
run_tree "deep tree"               'mkdir -p t/a/b/c t/d; touch t/a/b/c/f t/a/x t/d/y t/z' -r t
run_tree "deep tree -v"            'mkdir -p t/a/b/c t/d; touch t/a/b/c/f t/a/x t/d/y t/z' -rv t
run_tree "empty dir -r"            "$S" -r e
run_tree "many files"              'mkdir t; i=0; while [ $i -lt 50 ]; do : > t/f$i; i=$((i+1)); done' -rv t

printf "\n[ Protected names and root ]\n"
# These operands name "/" and parent directories, so the only thing between a
# broken guard and the user's files must not be the guard under test. Both
# programs run in a bwrap namespace where everything is read-only except the
# case's own directory. Without a working bwrap the cases are skipped, never run
# unprotected.
BOX="bwrap --ro-bind / / --dev /dev --proc /proc --unshare-all --die-with-parent"
if $BOX true 2>/dev/null; then
    gnu()  { $BOX --bind "$PWD" "$PWD" --chdir "$PWD" "${GNU_BIN:-/usr/bin}/$UTIL" "$@"; }
    ours() { $BOX --bind "$PWD" "$PWD" --chdir "$PWD" "$BIN_DIR/$UTIL" "$@"; }
    for f in . .. ./ ../ d/. d/.. ./. d/./ /; do
        run_tree "rm -r $f"            "$S" -r "$f"
        run_tree "rm -rf $f"           "$S" -rf "$f"
        run_tree "rm -d $f"            "$S" -d "$f"
    done
    run_tree "rm -r /."                "$S" -r /.
    run_tree "rm -r //"                "$S" -r //
    run_tree "rm -r /../"              "$S" -r /../
    run_tree "--no-preserve-root dot"  "$S" -r --no-preserve-root .
    run_tree "--preserve-root /"       "$S" -r --preserve-root /
    run_tree "--preserve-root=all /"   "$S" -r --preserve-root=all /
    run_tree "--preserve-root=bad"     "$S" -r --preserve-root=bad /
    run_tree "preserve-root, no -r"    "$S" /
    run_tree "rm /etc (no -r)"         "$S" /etc
    gnu()  { "${GNU_BIN:-/usr/bin}/$UTIL" "$@"; }
    ours() { "$BIN_DIR/$UTIL" "$@"; }
    for o in --no-preserve-roo --no-preserve --no-p --n; do
        run_tree "$o is refused"        "$S" $o a
    done
    run_tree "-r link to dir/"         "$S" -r sd/
else
    skip_test "protected names and root (needs a working bwrap)"
fi

# "/" must be recognised by what it is, not by its name, also without /proc.
# The sandbox's root is an empty tmpfs holding only rm and the case directory,
# so a broken guard can delete nothing else.
box="$TEST_TMP/minroot"; mkdir -p "$box"; echo keep > "$box/file"; ln -s / "$box/link"
minroot() { timeout 30 bwrap --unshare-all --die-with-parent --ro-bind "$BIN_DIR/rm" /rm --bind "$box" /work --chdir /work /rm "$@"; }
if minroot --help > /dev/null 2>&1; then
    for o in "-rf link/" "-rf /" "-rf //" "-rf /work/link/"; do
        err=$(minroot $o 2>&1); rc=$?
        want="rm: it is dangerous to operate recursively on '${o#-rf }' (same as '/')
rm: use --no-preserve-root to override this failsafe"
        [ "$o" != "-rf /" ] || want="rm: it is dangerous to operate recursively on '/'
rm: use --no-preserve-root to override this failsafe"
        if [ "$rc" = 1 ] && [ "$err" = "$want" ] && [ -f "$box/file" ] && [ -L "$box/link" ]; then
            PASS=$((PASS + 1)); echo "PASS without /proc: rm $o is refused"
        else
            FAIL=$((FAIL + 1)); echo "FAIL without /proc: rm $o is refused (rc=$rc)"; printf '%s\n' "$err" | head -5
            [ -f "$box/file" ] || echo keep > "$box/file"; [ -L "$box/link" ] || ln -s / "$box/link"
        fi
    done
    # The link itself is not "/".
    err=$(minroot -r link 2>&1); rc=$?
    if [ "$rc" = 0 ] && [ -z "$err" ] && [ ! -L "$box/link" ] && [ -f "$box/file" ]; then
        PASS=$((PASS + 1)); echo "PASS rm -r removes a link to /"
    else
        FAIL=$((FAIL + 1)); echo "FAIL rm -r removes a link to / (rc=$rc $err)"
    fi
else
    skip_test "/ under other names (needs a working bwrap)"
fi

printf "\n[ Interactive ]\n"
for f in a empty sl ff ro d dang; do
    TREE_STDIN="$yes_all" run_tree "-i yes $f"     "$S" -i "$f"
    TREE_STDIN="$no_all"  run_tree "-i no $f"      "$S" -i "$f"
    TREE_STDIN="$yes_all" run_tree "-ri yes $f"    "$S" -ri "$f"
    TREE_STDIN="$no_all"  run_tree "-ri no $f"     "$S" -ri "$f"
    TREE_STDIN="$mixed"   run_tree "-ri mixed $f"  "$S" -ri "$f"
    TREE_STDIN="$mixed"   run_tree "-rvi mixed $f" "$S" -rvi "$f"
done
TREE_STDIN="$yes_all" run_tree "-i several"        "$S" -i a b empty
TREE_STDIN="$mixed"   run_tree "-i several mixed"  "$S" -i a b empty nofile
TREE_STDIN="$yes_all" run_tree "-i nonexistent"    "$S" -i nofile
TREE_STDIN="$yes_all" run_tree "-if (force wins)"  "$S" -if a
TREE_STDIN="$yes_all" run_tree "-fi (interactive wins)" "$S" -fi a
TREE_STDIN="$yes_all" run_tree "--interactive"     "$S" --interactive a
TREE_STDIN="$yes_all" run_tree "--interactive=always" "$S" --interactive=always a
TREE_STDIN="$no_all"  run_tree "--interactive=never" "$S" --interactive=never a
TREE_STDIN="$yes_all" run_tree "--interactive=bogus" "$S" --interactive=bogus a
TREE_STDIN="$yes_all" run_tree "--interactive=n"   "$S" --interactive=n a
TREE_STDIN="$yes_all" run_tree "-i answer Y"       "$S" -i a
printf 'Y\n' > "$TMPDIR/ansY"; TREE_STDIN="$TMPDIR/ansY" run_tree "-i capital Y" "$S" -i a
printf 'yes\n' > "$TMPDIR/ansyes"; TREE_STDIN="$TMPDIR/ansyes" run_tree "-i word yes" "$S" -i a
printf 'nope\n' > "$TMPDIR/ansnope"; TREE_STDIN="$TMPDIR/ansnope" run_tree "-i word nope" "$S" -i a
printf '\n' > "$TMPDIR/ansnl"; TREE_STDIN="$TMPDIR/ansnl" run_tree "-i empty answer" "$S" -i a
printf 'y' > "$TMPDIR/ansnonl"; TREE_STDIN="$TMPDIR/ansnonl" run_tree "-i y without newline" "$S" -i a

printf "\n[ -I and --interactive=once ]\n"
for n in 1 2 3 4 5; do
    files="f1"; i=2; while [ $i -le $n ]; do files="$files f$i"; i=$((i+1)); done
    setup='for x in f1 f2 f3 f4 f5; do echo $x > $x; done; mkdir dd; touch dd/x'
    TREE_STDIN="$yes_all" run_tree "-I $n files yes"      "$setup" -I $files
    TREE_STDIN="$no_all"  run_tree "-I $n files no"       "$setup" -I $files
    TREE_STDIN="$yes_all" run_tree "-Ir $n files yes"     "$setup" -Ir $files
    TREE_STDIN="$no_all"  run_tree "-Ir $n files no"      "$setup" -Ir $files
    TREE_STDIN="$yes_all" run_tree "--interactive=once $n" "$setup" --interactive=once $files
done
TREE_STDIN="$yes_all" run_tree "-I dir without -r"  'mkdir dd; touch dd/x' -I dd dd dd dd
TREE_STDIN="$yes_all" run_tree "-Ir dir"            'mkdir dd; touch dd/x' -Ir dd
TREE_STDIN="$no_all"  run_tree "-Ir dir no"         'mkdir dd; touch dd/x' -Ir dd
TREE_STDIN="$yes_all" run_tree "-I then -i"         "$S" -I -i a
TREE_STDIN="$yes_all" run_tree "-i then -I"         "$S" -i -I a b
TREE_STDIN="$yes_all" run_tree "-If"                "$S" -If a b empty ro

printf "\n[ Option forms and errors ]\n"
run_tree "no operand"              "$S"
run_tree "-f no operand"           "$S" -f
run_tree "-x"                      "$S" -x a
run_tree "--bogus"                 "$S" --bogus a
run_tree "--"                      'echo x > ./-a' -- -a
run_tree "-a (not an option)"      'echo x > ./-a' -a
run_tree "--force=x"               "$S" --force=x a
run_tree "empty name"              "$S" ''
run_tree "empty name -f"           "$S" -f ''
run_tree "name with newline"       'touch "a
b"' "a
b"
run_tree "name with quote"         "touch \"it's\"" "it's"
run_tree "unreadable dir -r"       'mkdir -p t/u; touch t/u/f; chmod 000 t/u' -r t
run_tree "unreadable dir -rf"      'mkdir -p t/u; touch t/u/f; chmod 000 t/u' -rf t
run_tree "dir without exec -r"     'mkdir -p t/u; touch t/u/f; chmod 600 t/u' -r t
run_tree "file in unwritable dir"  'mkdir t; touch t/f; chmod 555 t' t/f
run_tree "file in unwritable dir -f" 'mkdir t; touch t/f; chmod 555 t' -f t/f
run_tree "-v several types"        "$S" -v a empty sl dang ff
run_tree "-v dangling and dir"     "$S" -rv dang d sd
run_tree "twice the same file"     "$S" a a
run_tree "-f twice"                "$S" -f a a
run_tree "dir that is a symlink loop" 'ln -s l l' l

printf "\n[ --one-file-system (needs unshare -rm) ]\n"
if unshare -rm true 2>/dev/null; then
    OW="$(mktemp -d)"
    ofs() { # DESC ARGS...: tree with a tmpfs mounted at d/m; compare output, status and what is left
        d="$1"; shift
        for t in gnu ours; do
            if [ $t = gnu ]; then bin=/usr/bin/rm; else bin="$BIN_DIR/rm"; fi
            rm -rf "$OW/$t"; mkdir -p "$OW/$t/d/m/deep" "$OW/$t/d/n" "$OW/$t/e"; : > "$OW/$t/d/f"; : > "$OW/$t/d/n/g"; : > "$OW/$t/e/h"
            ( cd "$OW/$t" && unshare -rm sh -c "mount -t tmpfs t d/m && mkdir d/m/deep && : > d/m/x && : > d/m/deep/y && LC_ALL=C $bin \"\$@\" > out 2> err </dev/null; echo \$? > rc; find . -not -path ./out -not -path ./err -not -path ./rc -not -path ./left | sort > left" sh "$@" )
            sed "s#$bin#rm#g" "$OW/$t/err" > "$OW/$t/err2"
        done
        for f in rc err2 left out; do cmp -s "$OW/gnu/$f" "$OW/ours/$f" || { FAIL=$((FAIL + 1)); echo "FAIL $d ($f)"; diff "$OW/gnu/$f" "$OW/ours/$f" | head -5; return; }; done
        PASS=$((PASS + 1)); echo "PASS $d"
    }
    ofs "-r --one-file-system"      -r --one-file-system d
    ofs "-rf --one-file-system"     -rf --one-file-system d
    ofs "-rv --one-file-system"     -rv --one-file-system d
    ofs "-r --one-file-system two"  -r --one-file-system d e
    ofs "-r --one-file-system mnt"  -r --one-file-system d/m
    ofs "-r without option"         -r d
    ofs "-rd --one-file-system"     -rd --one-file-system d/n
    rm -rf "$OW"
else
    echo "SKIP: unshare -rm is not available"
fi
# A directory that cannot be listed is reported with the read error, and rm
# fails. The case only ever names its own temporary directory.
d=$(mktemp -d); mkdir "$d/src"; : > "$d/src/a"
if can_inject; then
    (cd "$d" && strace -o /dev/null -e trace=getdents64 -e inject=getdents64:error=EIO:when=1 "$BIN_DIR/rm" -r src > out 2>&1); rc=$?
    if [ "$rc" -eq 1 ] && [ -f "$d/src/a" ] && [ "$(cat "$d/out")" = "rm: cannot remove 'src': Input/output error" ]; then
        PASS=$((PASS + 1)); echo "PASS rm -r reports a read error"
    else
        FAIL=$((FAIL + 1)); echo "FAIL rm -r reports a read error (rc=$rc: $(head -n 3 "$d/out"))"
    fi
else
    skip_test "rm -r reports a read error (no strace)"
fi
# Trees whose paths are longer than PATH_MAX (4096) can be removed.
d=$(mktemp -d)
(
    cd "$d" && mkdir deep && cd deep || exit 1
    name=$(printf 'd%.0s' $(seq 200)); i=0
    while [ $i -lt 30 ]; do mkdir "$name" && cd -P "$name" || exit 1; i=$((i + 1)); done
    : > leaf
)
out=$(cd "$d" && "$BIN_DIR/rm" -rf deep 2>&1); rc=$?
if [ "$rc" -eq 0 ] && [ -z "$out" ] && [ ! -e "$d/deep" ]; then
    PASS=$((PASS + 1)); echo "PASS rm -rf of a tree deeper than PATH_MAX"
else
    FAIL=$((FAIL + 1)); echo "FAIL rm -rf of a tree deeper than PATH_MAX (rc=$rc: $(printf %.200s "$out"))"
fi
"${GNU_BIN:-/usr/bin}/rm" -rf "$d"

# A directory replaced by a symbolic link while rm is working must not lead it
# outside the tree. The -i prompts hold rm still between examining 'tree/sub'
# and opening it. Everything, the "victim" included, is in a new directory.
d=$(mktemp -d); mkdir -p "$d/tree/sub" "$d/victim"; echo keep > "$d/victim/precious"; echo y > "$d/tree/sub/inner"
mkfifo "$d/answers"
(cd "$d" && exec timeout 30 "$BIN_DIR/rm" -ri tree < answers > out 2> err) & rm_pid=$!
exec 7> "$d/answers"
wait_for_prompt() {
    tries=0
    while ! grep -qF "$1" "$d/err" 2>/dev/null && [ "$tries" -lt 100 ]; do sleep 0.1; tries=$((tries + 1)); done
}
wait_for_prompt "descend into directory 'tree'?"
echo y >&7
wait_for_prompt "descend into directory 'tree/sub'?"
mv "$d/tree/sub" "$d/sub.orig"; ln -s ../victim "$d/tree/sub"
printf 'y\ny\ny\ny\ny\ny\n' >&7
exec 7>&-
wait "$rm_pid"; rc=$?
if [ -f "$d/victim/precious" ] && [ "$rc" -eq 1 ] && ! grep -qF "tree/sub/precious" "$d/err"; then
    PASS=$((PASS + 1)); echo "PASS rm -r does not follow a link that replaced a directory"
else
    FAIL=$((FAIL + 1)); echo "FAIL rm -r does not follow a link that replaced a directory (rc=$rc)"; cat "$d/err"; echo
fi
rm -rf "$d"
# A directory that cannot be read goes if it is empty, but not with -i
# (FSOP-017).
unread='mkdir -p e/empty; chmod 000 e/empty'
run_tree "-rf unreadable empty"    "$unread" -rf e
run_tree "-r unreadable empty"     "$unread" -r e
run_tree "-rv unreadable empty"    "$unread" -rv e
run_tree "-d unreadable empty"     "$unread" -d e/empty
TREE_STDIN="$yes_all" run_tree "-ri unreadable empty" "$unread" -ri e

printf "\n[ Prompts with a terminal (---presume-input-tty, issue #3) ]\n"
# A declined "descend" must leave everything below alone: rm once removed the
# files under a write-protected directory without asking.
wp='mkdir -p sub/deep; : > sub/a; : > sub/deep/b; chmod 500 sub'
TREE_STDIN="$no_all"  run_tree "-rv write-protected dir, no"    "$wp" ---presume-input-tty -rv sub
TREE_STDIN="$yes_all" run_tree "-rv write-protected dir, yes"   "$wp" ---presume-input-tty -rv sub
TREE_STDIN="$no_all"  run_tree "nested write-protected dir, no" 'mkdir -p a/b; : > a/b/f; : > a/g; chmod 500 a/b' ---presume-input-tty -rv a
printf 'y\ny\nn\ny\ny\n' > "$TMPDIR/ans3"
printf 'y\ny\ny\nn\ny\n' > "$TMPDIR/ans4"
printf 'y\nn\ny\ny\n' > "$TMPDIR/ans2"
for a in "$TMPDIR/ans2" "$TMPDIR/ans3" "$TMPDIR/ans4"; do
    n=${a##*/}
    TREE_STDIN="$a" run_tree "-ri declined file in a tree ($n)"  'mkdir -p z/y; : > z/y/q' -ri z
    TREE_STDIN="$a" run_tree "-ri declined empty dir ($n)"       'mkdir -p z/y; : > z/g' -ri z
done
TREE_STDIN="$yes_all" run_tree "-ri empty dir asks once"         'mkdir d' -ri d
TREE_STDIN="$no_all"  run_tree "declined write-protected file"   'mkdir z; : > z/q; : > z/r; chmod 400 z/q' ---presume-input-tty -rv z
for m in 700 500 300 100 000 600 400 200; do
    for s in "mkdir d; chmod $m d" "mkdir d; : > d/f; chmod $m d"; do
        for a in -r -ri -rd -d -di -rf -df; do
            TREE_STDIN="$yes_all" run_tree "$a mode $m ($s) yes" "$s" ---presume-input-tty $a d
            TREE_STDIN="$no_all"  run_tree "$a mode $m ($s) no"  "$s" ---presume-input-tty $a d
        done
    done
done
TREE_STDIN="$no_all" run_tree "-I still asks about write-protected" ': > f; chmod 400 f' ---presume-input-tty -I f
run_tree "--interactive=never does not ask"     ': > f; chmod 400 f' ---presume-input-tty --interactive=never f

printf "\n[ -f and names that cannot exist ]\n"
slash='echo a > f; ln -s f link; mkdir sub; : > sub/x; ln -s sub ld; mkdir e; ln -s e le; ln -s nowhere dang'
for a in "-f f/" "f/" "-rf link/" "-rf ld/" "-f ld/" "-r ld/" "-rf le/" "-r le/" "-d le/" "-f dang/" "dang/" "-f f/x" "f/x" "-d f/"; do
    run_tree "rm $a" "$slash" $a
done
run_tree "--interactive= is ambiguous" "$S" --interactive= a
run_tree "---presume-input-tty alone"  "$S" ---presume-input-tty a

# --preserve-root=all leaves an operand on another device than its parent.
if unshare -rm true 2>/dev/null; then
    OW="$(mktemp -d)"
    pra() { # DESC ARGS...
        d="$1"; shift
        for t in gnu ours; do
            if [ $t = gnu ]; then bin=/usr/bin/rm; else bin="$BIN_DIR/rm"; fi
            rm -rf "$OW/$t"; mkdir -p "$OW/$t/d/m"; ln -s d/m "$OW/$t/l"
            ( cd "$OW/$t" && unshare -rm sh -c "mount -t tmpfs t d/m && : > d/m/x && mkdir d/m/s && { LC_ALL=C $bin \"\$@\" > ../$t.out 2> ../$t.err; echo \$? > ../$t.rc; find d/m | sort >> ../$t.out; }" sh "$@" )
            sed "s#$bin#rm#g" "$OW/$t.err" > "$OW/$t.err2"
        done
        if cmp -s "$OW/gnu.out" "$OW/ours.out" && cmp -s "$OW/gnu.err2" "$OW/ours.err2" && cmp -s "$OW/gnu.rc" "$OW/ours.rc"; then
            PASS=$((PASS + 1)); echo "PASS $d"
        else
            FAIL=$((FAIL + 1)); echo "FAIL $d"; head -n 4 "$OW/gnu.err2" "$OW/ours.err2"
        fi
    }
    pra "--preserve-root=all mount point"      -rv --preserve-root=all d/m/
    pra "--preserve-root=all below the mount"  -rv --preserve-root=all d/m/s
    pra "--preserve-root=all link to mount"    -rf --preserve-root=all l/
    pra "--preserve-root=all -d"               -dv --preserve-root=all d/m
    rm -rf "$OW"
else
    skip_test "--preserve-root=all (needs unshare -rm)"
fi

print_summary
