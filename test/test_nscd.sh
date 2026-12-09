#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# test_nscd.sh - accounts that only the name service cache daemon knows
# (decision 0010). A stand-in daemon runs in a sandbox, where the system's
# programs and ours must give the same answers. Needs python3 and bwrap.
ROOT=$(cd "$(dirname "$0")/.." && pwd)
BIN="${OURS_DIR:-$ROOT/zig-out/bin}"
pass=0; fail=0
ok()  { pass=$((pass + 1)); echo "PASS $1"; }
bad() { fail=$((fail + 1)); echo "FAIL $1"; }

# /run is a scratch file system in the sandbox, so the socket is ours
sandbox() {
    timeout 60 bwrap --ro-bind / / --tmpfs /run --dir /run/nscd --tmpfs /tmp --dev /dev --proc /proc \
        --unshare-all --uid 70001 --gid 70002 --die-with-parent --setenv TMPDIR /tmp "$@"
}
command -v python3 > /dev/null 2>&1 && sandbox true 2>/dev/null ||
    { echo "SKIP nscd (python3 and bwrap needed)"; exit 0; }
# the sandbox has its own /tmp: nothing under test may come from the host's
case $ROOT$BIN in /tmp/*) echo "SKIP nscd (the build is under /tmp)"; exit 0 ;; esac
daemon() { sandbox python3 -I "$ROOT/test/nscd_mock.py" /run/nscd/socket "$@"; }

system=$(daemon env PROGS=/usr/bin sh "$ROOT/test/nscd_cases.sh" 2>&1)
ours=$(daemon env PROGS="$BIN" sh "$ROOT/test/nscd_cases.sh" 2>&1)
# other programs print differently, and may not ask the daemon at all
/usr/bin/stat --version 2>/dev/null | grep -q GNU && ldd /usr/bin/stat 2>/dev/null | grep -q 'libc\.so\.6' || system=
case $system in
*'remote:netgrp 70001:70002'*)
    if [ "$system" = "$ours" ]; then
        ok "whoami, ls, stat and find answer as the system's do"
    else
        bad "whoami, ls, stat and find differ from the system's (system, then ours):"
        printf '%s\n--\n%s\n' "$system" "$ours"
    fi
    ;;
*) echo "SKIP nscd comparison (no glibc programs that ask the daemon here)" ;;
esac
got=$(daemon sh -c ': > /tmp/f && "$0" -c %U:%G /tmp/f' "$BIN/stat" 2>&1)
[ "$got" = remote:netgrp ] && ok "names from the daemon" || bad "names from the daemon: $got"
got=$(sandbox sh -c ': > /tmp/f && "$0" -c %U:%G /tmp/f' "$BIN/stat" 2>&1)
[ "$got" = UNKNOWN:UNKNOWN ] && ok "no daemon, no names" || bad "no daemon: $got"

echo "nscd: $pass/$((pass + fail)) passed"
[ "$fail" -eq 0 ]
