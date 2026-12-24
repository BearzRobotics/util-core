#!/bin/sh
# Quoting in messages follows the locale's codeset, as in GNU (issue #8 item
# 33): ‘ and ’ and printable non-ASCII names in a UTF-8 locale, ASCII quotes and
# escapes in the C locale. One table of differential cases across commands.
UTIL="ls"
. "$(dirname "$0")/testlib.sh"

work="$(mktemp -d)" || exit 1
trap 'rm -rf "$work"' EXIT
cd "$work" || exit 1
mkdir é dd
printf 'b\na\n' > f
printf a > x
printf ab > y
printf ac > z

# Both locales: the program as GNU and as ours, output and status.
q() {
    cmd="$1"; shift
    for loc in C.UTF-8 C; do
        expected=$(LC_ALL=$loc "/usr/bin/$cmd" "$@" 2>&1 </dev/null; echo "status $?")
        actual=$(LC_ALL=$loc "$BIN_DIR/$cmd" "$@" 2>&1 </dev/null; echo "status $?")
        # The programs name themselves by the path they were run by.
        expected=$(printf '%s' "$expected" | sed "s|/usr/bin/||g")
        actual=$(printf '%s' "$actual" | sed "s|$BIN_DIR/||g")
        if [ "$expected" = "$actual" ]; then
            PASS=$((PASS + 1))
            printf 'PASS %s %s (%s)\n' "$cmd" "$*" "$loc"
        else
            FAIL=$((FAIL + 1))
            printf 'FAIL %s %s (%s)\n     GNU : %s\n     OURS: %s\n' "$cmd" "$*" "$loc" \
                "$(printf '%s' "$expected" | cat -A)" "$(printf '%s' "$actual" | cat -A)"
        fi
    done
}

q rm é
q rm --preserve-root=zz f
q rm -f --interactive=zz f
q mkdir é é
q mkdir -m zz a
q rmdir é/nn
q cp -v f é/g
q mv -v é é
q cp --preserve=é f g
q ln -sfv f é/l
q truncate -s x f
q mktemp aX
q numfmt --to=zz 1
q split -b é f
q split -n é f
q shred -n é f
q df --output=é
q du -B é
q du -d é
q ls --block-size=é
q ls -w é
q ls --color=é
q ls --quoting-style=locale é f
q ls --quoting-style=clocale é f
q stat -c %N é f
q csplit f é
q mknod a z 1 2
q fmt -w é f
q test 1 -eq é
q test a b
q '[' a
q expr 1 é
q printf '%d' é
q printf '%q\n' é 'a é'
q pr -l é f
q pr --pages=é f
q pr -e999999999999999 f
q shuf -i é
q date -d é
q sleep é
q nice -n é true
q nohup é
q timeout é true
q stdbuf -o é true
q nproc é
q factor é
q dd iflag=é
q dd é
q touch --time=é a
q od -j é f
q od -A é f
q tail -n é f
q tail --follow=é f
q head -c 1é f
q uniq f f é
q tr a b é
q tr '[:é:]' a
q comm f f é
q join f f é
q join -a é f f
q nl -b é f
q fold -w é f
q cut -f é f
q sort --sort=é f
q sort -c f é
q sort -S é f
q sort -k é f
q seq é
q cksum -a é f
q cksum -l é -a blake2b f
q cksum -a md5 -l 3 f
q pathchk -p é
q wc --total=é f
q xargs -a é/nn
q diff f f é
q cmp y z
q cmp x y
q env -C é/nn true

print_summary
