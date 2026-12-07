#!/bin/sh
# chroot: differential tests against GNU chroot 9.7 (C locale). References: GNU
# manual "chroot invocation". chroot(2) needs privilege, so unprivileged runs
# compare the diagnostics; privileged runs (root) also run commands.
UTIL="chroot"
GNU_BIN=/usr/sbin
. "$(dirname "$0")/testlib.sh"
help_cmp
run_cmp "no args"
run_cmp "missing root"         /nonexistent
run_cmp "missing root cmd"     /nonexistent true
run_cmp "file as root"         /etc/passwd true
run_cmp "unprivileged /"       / true
run_cmp "skip-chdir not /"     --skip-chdir /usr true
run_cmp "skip-chdir /"         --skip-chdir / true
run_cmp "bad option"           -x /
run_cmp "-- operand"           -- / true
run_cmp "userspec"             --userspec=nobody / true
run_cmp "groups"               --groups=0 / true

# Changing ids needs several mapped ids: a user namespace built from
# /etc/subuid. Without that these cases are skipped.
ns() { LC_ALL=C unshare --map-auto --map-root-user "$@"; }
if ns true 2>/dev/null; then
    ns_cmp() {
        description="$1"; shift
        e=$(ns "${GNU_BIN}/chroot" "$@" 2>&1 | sed 's|^[^ ]*chroot:|chroot:|; s|\x27[^\x27]*chroot --help\x27|PROG|'; echo)
        a=$(ns "$BIN_DIR/chroot" "$@" 2>&1 | sed 's|^[^ ]*chroot:|chroot:|; s|\x27[^\x27]*chroot --help\x27|PROG|'; echo)
        if [ "$e" = "$a" ]; then PASS=$((PASS + 1)); echo "PASS $description"
        else FAIL=$((FAIL + 1)); printf "FAIL %s\n     GNU : %s\n     OURS: %s\n" "$description" "$e" "$a"; fi
    }
    for u in nobody nobody: daemon:adm :adm root root: root.root 0 +0:+0 1 1: 1:5 65534 99999 99999: 99999:5 \
             nosuch nobody:nosuch :nosuch a:b:c "" :; do
        ns_cmp "--userspec=$u"          --userspec="$u" / /usr/bin/id
    done
    for g in "" ,, 0 5,sys 1,,2 100,100,7777 +5 nosuch 1,nosuch; do
        ns_cmp "--groups=$g"            --groups="$g" / /usr/bin/id
        ns_cmp "--userspec=daemon --groups=$g" --userspec=daemon --groups="$g" / /usr/bin/id
    done
    ns_cmp "pwd in new root"            / /usr/bin/pwd
    ns_cmp "exit status"                --userspec=nobody / /bin/sh -c 'exit 3'
    ns_cmp "command not found"          --userspec=nobody / nonexistent-cmd
else
    echo "SKIP id changes: no user namespace with several ids"
fi
if [ "$(id -u)" = 0 ]; then
    run_cmp "pwd in new root"  / pwd
    run_cmp "exit status"      / sh -c 'exit 3'
    run_cmp "not found"        / nonexistent-cmd
fi
print_summary
[ "$FAIL" -eq 0 ]
