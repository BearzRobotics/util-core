# SPDX-License-Identifier: GPL-2.0-or-later
# Fixture and cases shared by test_windows_wine.sh and test_windows_vm.sh.
# The caller sets TMP; `t NAME LINE` adds a case. Lines run unchanged by sh on
# Linux and by cmd.exe on Windows, so they use only double quotes, && chaining,
# | and >; no ', %VAR%, ^ outside quotes or backslashes in paths.

mkfixture() {
    rm -rf "$1"
    mkdir -p "$1/dir/sub"
    printf 'banana\napple\ncherry\napple\n10\n9\n' > "$1/a.txt"
    printf 'one two three\nfour five\n\nsix\n' > "$1/b.txt"
    printf 'x,y,z\n1,2,3\n4,5,6\n' > "$1/c.csv"
    printf 'nested\n' > "$1/dir/sub/n.txt"
    printf 'top\n' > "$1/dir/t.txt"
}

# Test lines run unchanged by sh on Linux and by cmd.exe on Windows, so they use
# only double quotes, && chaining and |.
: > "$TMP/tests"
: > "$TMP/wtests"
: > "$TMP/names"
NTESTS=0
t() {
    tw "$1" "$2" "$2"
}
# `tw NAME LINUXLINE WINDOWSLINE` is for what is written differently on Windows.
tw() {
    NTESTS=$((NTESTS + 1))
    printf '%s\n' "$1" >> "$TMP/names"
    printf '%s\n' "$2" >> "$TMP/tests"
    printf '%s\n' "$3" >> "$TMP/wtests"
}

t "cat file" 'cat a.txt'
t "cat -n two files" 'cat -n a.txt b.txt'
t "cat -A" 'cat -A b.txt'
t "cat missing" 'cat nosuchfile'
t "wc" 'wc a.txt'
t "wc -l -w -c" 'wc -l -w -c b.txt'
t "wc -L" 'wc -L b.txt'
t "sort" 'sort a.txt'
t "sort -n" 'sort -n a.txt'
t "sort -ru" 'sort -ru a.txt'
t "sort -t, -k2n" 'sort -t, -k2n c.csv'
t "ls -1" 'ls -1'
t "ls -1a dir" 'ls -1a dir'
t "ls -R" 'ls -R dir'
t "ls -1S files" 'ls -1S a.txt b.txt c.csv'
t "ls missing" 'ls nosuchfile'
t "cp file" 'cp a.txt copy.txt && cat copy.txt'
t "cp -r tree" 'cp -r dir dir2 && find dir2 -type f | sort'
t "cp into dir" 'cp a.txt dir && ls -1 dir'
t "cp missing" 'cp nosuchfile x'
t "rm file" 'rm a.txt && ls -1'
t "rm -r dir" 'rm -r dir && ls -1'
t "rm -f missing" 'rm -f nosuchfile'
t "rm missing" 'rm nosuchfile'
t "mkdir -p" 'mkdir -p x/y/z && find x | sort'
t "mkdir" 'mkdir newdir && ls -1'
t "mkdir existing" 'mkdir dir'
t "date @0" 'date -u -d @0 "+%Y-%m-%dT%H:%M:%S %A %j"'
t "date text" 'date -u -d "2024-02-29 12:34:56" "+%s %a %b %e %U"'
t "date iso" 'date -u -d @86400 --iso-8601=seconds'
t "find -name" 'find . -name "*.txt" -print | sort'
t "find -type d" 'find . -type d | sort'
t "find -maxdepth" 'find . -maxdepth 1 -type f -print | sort'
t "find -size" 'find . -type f -size -2c'
t "grep" 'grep apple a.txt'
t "grep -c" 'grep -c a a.txt'
t "grep -n -i" 'grep -n -i APPLE a.txt'
t "grep -r" 'grep -r nested .'
t "grep -E" 'grep -E "^(a|b)" a.txt'
t "grep no match" 'grep zzz a.txt'
t "sed s///" 'sed "s/apple/APPLE/" a.txt'
t "sed -n p" 'sed -n "2,3p" a.txt'
t "sed -E" 'sed -E "s/([a-z]+) ([a-z]+)/\2 \1/" b.txt'
t "sed -i" 'sed -i "s/a/A/g" a.txt && cat a.txt'
t "sed d" 'sed "/apple/d" a.txt'
t "printf" 'printf "%s %d %5.2f|%-5s|%x\n" hello 42 3.14159 ab 255'
t "printf escapes" 'printf "a\tb\101\n"'
t "test -f" 'test -f a.txt'
t "test -d" 'test -d dir'
t "test -e missing" 'test -e nosuch'
t "test -s" 'test -s a.txt'
t "test strings" 'test abc = abc -a 3 -lt 5'
t "test -w" 'test -w a.txt'
t "env -i" 'env -i FOO=bar BAZ=qux'
t "env -i two" 'env -i FOO=1 BAR=2'
t "seq" 'seq 5'
t "seq range" 'seq 2 3 14'
t "seq -s" 'seq -s, 1 5'
t "seq -w float" 'seq -w 0.5 0.5 3'
t "md5sum" 'md5sum a.txt b.txt'
t "md5sum -c" 'md5sum a.txt > sums.txt && md5sum -c sums.txt'
t "tr" 'cat a.txt | tr a-z A-Z'
t "tr -d" 'cat a.txt | tr -d a'
t "cut -d -f" 'cut -d, -f1,3 c.csv'
t "cut -c" 'cut -c1-3 a.txt'
t "uniq" 'uniq a.txt'
t "uniq -c" 'sort a.txt | uniq -c'
t "uniq -d" 'sort a.txt | uniq -d'
t "tee" 'cat a.txt | tee out.txt && cat out.txt'
t "tee -a" 'cat a.txt | tee -a b.txt > nul && cat b.txt'
t "head -n" 'head -n 2 a.txt'
t "head -c" 'head -c 7 a.txt'
t "tail -n" 'tail -n 2 a.txt'
t "tail -c" 'tail -c 5 a.txt'
t "du -b files" 'du -b a.txt b.txt'
t "stat -c" 'stat -c "%s %F %n" a.txt'
t "stat dir" 'stat -c "%F" dir'
t "basename" 'basename dir/sub/n.txt .txt'
t "readlink non-link" 'readlink a.txt'


# ---- wildcards: sh expands them on Linux; on Windows the program does, for
# cmd.exe only. Quoted ones, and arguments another program passes on, stay.
t "wildcard" 'echo *.txt'
t "wildcard question mark" 'echo ?.csv'
t "wildcard quoted" 'echo "*.txt" "?.csv"'
t "wildcard partly quoted" 'echo "a"*'
t "wildcard no match" 'echo *.zip'
t "wildcard in a directory" 'echo dir/*.txt d*/*/*.txt'
t "wildcard directories" 'echo d*/'
t "wildcard to ls" 'ls -1 *.txt'
t "wildcard to cat" 'cat dir/*.txt'
t "wildcard to grep" 'grep -c a *.txt'
t "wildcard to cp" 'cp *.txt dir && ls -1 dir'
t "wildcard to mv" 'mv dir/*.txt . && ls -1 . dir'
t "wildcard to rm" 'rm *.txt && ls -1'
t "wildcard find quoted" 'find . -name "*.txt" | sort'
t "wildcard grep quoted" 'grep "p*le" a.txt'
t "wildcard expr quoted" 'expr 6 "*" 7'
t "wildcard through env" 'env echo "*.txt"'
t "wildcard through find -exec" 'find . -name a.txt -exec echo "*.txt" ";"'
t "wildcard through xargs" 'echo x | xargs echo "*.txt"'
t "rm -f no match" 'rm -f *.zip && echo ok'
t "rm -rf no match" 'rm -rf *.o dir/*.o && ls -1 dir'
t "rm -f no match and a file" 'rm -f *.zip a.txt && ls -1'
t "rm no match" 'rm *.zip'
t "cat no match" 'cat *.zip'
t "ls no match" 'ls *.zip'
t "test no match" 'test -e *.zip'
t "realpath no match" 'realpath -e *.zip'


# ---- paths that must not name something else. Windows takes "." and ".." out
# of a path as text; each of these lists what is left after the refusal.
t "dotdot: rm past a missing name" 'rm dir/nosuch/../t.txt || ls -R .'
t "dotdot: cp past a missing name" 'cp a.txt nosuch/../b.txt || cat b.txt'
t "dotdot: mv past a missing name" 'mv a.txt nosuch/../b.txt || cat a.txt b.txt'
t "dotdot: find -delete past a missing name" 'find dir/nosuch/.. -delete || ls -R .'
t "dotdot: redirect past a file" 'truncate -s 0 a.txt/../b.txt || cat b.txt'
t "dotdot: valid ones" 'cat dir/sub/../t.txt dir/./t.txt'
t "dotdot: mkdir -p through new names" 'mkdir -p n1/new/../other && ls -R n1'
tw "backslash: rm -rf of dir/.." 'rm -rf dir/.. || ls -R .' 'rm -rf dir\.. || ls -R .'
tw "backslash: rm -rf of dir/." 'rm -rf dir/. || ls -R .' 'rm -rf dir\. || ls -R .'
tw "backslash: rm -rf of ./" 'rm -rf ./ || ls -R .' 'rm -rf .\ || ls -R .'
tw "backslash: rm -rf of ./.." 'rm -rf ./.. || ls -R .' 'rm -rf .\.. || ls -R .'
tw "backslash: rmdir of dir/." 'mkdir e && rmdir e/. || ls -1' 'mkdir e && rmdir e\. || ls -1'
tw "backslash: mv of dir/." 'mv dir/. moved || ls -R .' 'mv dir\. moved || ls -R .'
tw "backslash: rm -r" 'rm -r ./dir/ && ls -1' 'rm -r .\dir\ && ls -1'
tw "backslash: mkdir -p" 'mkdir -p x/y/z && find x | sort' 'mkdir -p x\y\z && find x | sort'
tw "backslash: rmdir -p" 'mkdir -p x/y && rmdir -p x/y && ls -1' 'mkdir -p x\y && rmdir -p x\y && ls -1'
tw "backslash: mv into a directory" 'mv dir/t.txt dir/sub && ls -R dir' 'mv dir\t.txt dir\sub && ls -R dir'
tw "backslash: cp into a directory" 'cp dir/t.txt dir/sub && ls -R dir' 'cp dir\t.txt dir\sub && ls -R dir'
tw "backslash: numbered backups" 'cp --backup=numbered a.txt dir/t.txt && cp --backup=numbered b.txt dir/t.txt && ls -1 dir' 'cp --backup=numbered a.txt dir\t.txt && cp --backup=numbered b.txt dir\t.txt && ls -1 dir'
tw "backslash: install -D" 'install -D a.txt new/deeper/copy && ls -R new' 'install -D a.txt new\deeper\copy && ls -R new'
tw "backslash: sed -i with a suffix" 'sed -i.bak d dir/t.txt && ls -1 dir && cat dir/t.txt.bak' 'sed -i.bak d dir\t.txt && ls -1 dir && cat dir\t.txt.bak'

# The commands that take paths apart, and their own output given back.
tw "backslash: basename" 'basename dir/sub/n.txt .txt' 'basename dir\sub\n.txt .txt'
tw "backslash: dirname" 'dirname dir/sub/n.txt | tr / _' 'dirname dir\sub\n.txt | tr "\\" _'
tw "backslash: realpath --relative-to" 'realpath --relative-to=dir dir/sub/n.txt | tr / _' 'realpath --relative-to=dir dir\sub\n.txt | tr "\\" _'
t "realpath given its own output" 'realpath a.txt | xargs -d "\n" realpath -e | xargs -d "\n" basename'
t "readlink -f given its own output" 'readlink -f a.txt | xargs -d "\n" readlink -e | xargs -d "\n" cat'
tw "backslash: mktemp -t refuses a directory" 'mktemp -t dir/XXXXXX || echo refused' 'mktemp -t dir\XXXXXX || echo refused'
t "mktemp in the temporary folder" 'mktemp | xargs -d "\n" rm && echo made'
# In a full path Windows would take the dot away and read a.txt.
t "a full path ending in a dot" 'realpath a.txt | xargs -d "\n" -I{} cat "{}." || echo refused'

# Devices. Windows spells the null device NUL; "/dev/null" works there too.
tw "device: NUL takes output and makes no file" 'cat a.txt | tee /dev/null | wc -l && ls -1' 'cat a.txt | tee.exe NUL | wc -l && ls -1'
t "device: /dev/null reads as empty" 'cat /dev/null a.txt | head -n 1'
t "device: cp /dev/null makes an empty file" 'cp /dev/null made && wc -c made'
t "device: cp /dev/null empties a file" 'cp /dev/null a.txt && wc -c a.txt'
t "device: cp /dev/null into a directory" 'cp /dev/null dir && ls -1 dir'
t "device: install /dev/null" 'install /dev/null inst && wc -c inst'
t "device: cp to /dev/null" 'cp a.txt /dev/null && cat a.txt | head -n 1'
t "dd from /dev/zero" 'dd if=/dev/zero bs=512 count=3 status=none | od -A d -t x1'
t "dd from /dev/urandom" 'dd if=/dev/urandom bs=100 count=1 status=none | wc -c'
t "dd oflag=sync" 'dd if=a.txt of=s.bin oflag=sync status=none && cmp a.txt s.bin && echo same'
t "dd oflag=dsync append" 'dd if=a.txt of=b.txt oflag=dsync,append conv=notrunc status=none && wc -c b.txt'

# Commands with no other case. What they say differs from system to system, or
# they cannot work on Windows: those only have to start.
t "[ file" '[ -f a.txt ] && echo yes'
t "[ false" '[ -d a.txt ] || echo no'
t "printenv through env" 'env UCVAR=2 printenv UCVAR'
t "sync a file" 'sync a.txt && echo synced'
# An empty name names nothing. The Windows build took it for the current
# directory: "rm -rf """ emptied it.
t "empty: rm -rf" 'rm -rf "" && find . -type f | sort'
t "empty: rm -r" 'rm -r "" || find . -type f | sort'
t "empty: rm -d" 'rm -d "" || echo refused'
t "empty: rm" 'rm "" || echo refused'
t "empty: rmdir" 'rmdir "" || echo refused'
t "empty: unlink" 'unlink "" || echo refused'
t "empty: find -delete" 'find "" -delete || find . -type f | sort'
# Windows only: PowerShell drops an empty argument to a program named find.exe.
tw "find: -delete wants a starting directory" 'echo refused && ls -1' 'find -name a.txt -delete || echo refused && ls -1'
tw "find: -delete alone wants one too" 'echo refused && ls -1' 'find -delete || echo refused && ls -1'
t "find: -delete with a starting directory" 'find . -name a.txt -delete && ls -1'
t "find: no starting directory without -delete" 'find -name a.txt'
t "find: -delete as a name to look for" 'find -name -delete && ls -1'
t "empty: find" 'find "" -type f || echo refused'
t "empty: mv from" 'mv "" moved || ls -1R'
t "empty: mv to" 'mv dir/t.txt "" || ls -1R'
t "empty: cp to" 'cp dir/sub/n.txt "" || ls -1R'
t "empty: cp -r from" 'cp -r "" copied || ls -1R'
t "empty: install to" 'install dir/sub/n.txt "" || ls -1R'
t "empty: ln to" 'ln dir/sub/n.txt "" || ls -1R'
t "empty: ln -s to" 'ln -s a.txt "" || ls -1R'
t "empty: ln -s from" 'ln -s "" nothing || ls -1'
t "empty: ls" 'ls "" || echo refused'
t "empty: grep -r" 'grep -r nested "" || echo refused'
t "empty: touch" 'touch "" || echo refused'
t "empty: mkdir -p" 'mkdir -p "" || echo refused'
t "empty: stat" 'stat "" || echo refused'
t "empty: cat" 'cat "" || echo refused'
t "empty: test -e" 'test -e "" || echo refused'
t "empty: env -C" 'env -C "" pwd || echo refused'

# Wine cannot make symbolic links: there the failed ones must leave nothing.
t "ln -s leaves no plain file" 'ln -s a.txt ln1 || find . -name ln1 -type f'
t "ln -s leaves no plain directory" 'ln -s dir ln2 || find . -name ln2 -type d'
for cmd in chroot hostid logname mkfifo mknod nohup stdbuf users locate updatedb; do
    t "$cmd starts" "$cmd --help | head -n 1 | wc -l"
done
