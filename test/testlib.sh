#!/bin/sh
# testlib.sh - Shared helpers for all util test scripts

# Safety net: no test may write more than ~100 MB to any one file. The limit
# also stops large sparse files, so a suite whose subject is file sizes (and
# that never writes that much data) sets SPARSE_FILES=1 before sourcing this.
[ "${SPARSE_FILES:-}" = 1 ] || ulimit -f 200000 2>/dev/null

PASS=0
FAIL=0
SKIP=0

# Check if we should use colors
USE_COLOR=0
if [ -z "${NO_COLOR+x}" ] && [ -t 1 ]; then
    USE_COLOR=1
fi

# Resolve the bin dir relative to the test script location
BIN_DIR="$(cd "$(dirname "$0")/../zig-out/bin" 2>/dev/null && pwd)"

# The reference must be GNU: a different implementation (e.g. uutils) would make
# every differential comparison below meaningless.
# `test --version` is just the test "--version" (no output); `[` has the banner.
# GNU banners read "(GNU coreutils)", "(GNU grep)" and so on; GNU dd alone says
# "(coreutils)". uutils says "(uutils coreutils)" and must not match.
GNU_PROBE="$UTIL"; [ "$UTIL" = test ] && GNU_PROBE='['
if [ -z "$ORACLE_OK" ] && ! "${GNU_BIN:-/usr/bin}/$GNU_PROBE" --version 2>/dev/null | head -n 1 | grep -q '(GNU [^)]*)\|(coreutils)'; then
    echo "FATAL: ${GNU_BIN:-/usr/bin}/$UTIL is not a GNU implementation; refusing to run." >&2
    exit 2
fi

gnu() { "${GNU_BIN:-/usr/bin}/$UTIL" "$@"; }
ours() { "$BIN_DIR/$UTIL" "$@"; }

run_test() {
    description="$1"
    shift

    expected=$(gnu "$@" 2>&1)
    actual=$(ours "$@" 2>&1)

    if [ "$expected" = "$actual" ]; then
        PASS=$((PASS + 1))
        if [ "$USE_COLOR" -eq 1 ]; then
            printf "\033[0;32mPASS\033[0m %s\n" "$description"
        else
            printf "PASS %s\n" "$description"
        fi
    else
        FAIL=$((FAIL + 1))
        if [ "$USE_COLOR" -eq 1 ]; then
            printf "\033[0;31mFAIL\033[0m %s\n" "$description"
        else
            printf "FAIL %s\n" "$description"
        fi
        printf "     GNU : %s\n" "$(printf '%s' "$expected" | cat -A)"
        printf "     OURS: %s\n" "$(printf '%s' "$actual"   | cat -A)"
    fi
}

# For tests that check exit codes only
run_test_exit() {
    description="$1"
    shift

    gnu "$@" > /dev/null 2>&1
    expected_exit=$?
    ours "$@" > /dev/null 2>&1
    actual_exit=$?

    if [ "$expected_exit" = "$actual_exit" ]; then
        PASS=$((PASS + 1))
        if [ "$USE_COLOR" -eq 1 ]; then
            printf "\033[0;32mPASS\033[0m %s\n" "$description"
        else
            printf "PASS %s\n" "$description"
        fi
    else
        FAIL=$((FAIL + 1))
        if [ "$USE_COLOR" -eq 1 ]; then
            printf "\033[0;31mFAIL\033[0m %s\n" "$description"
        else
            printf "FAIL %s\n" "$description"
        fi
        printf "     GNU exit : %s\n" "$expected_exit"
        printf "     OURS exit: %s\n" "$actual_exit"
    fi
}

# For tests comparing output on files
run_test_file() {
    description="$1"
    input_file="$2"
    shift 2

    expected=$(gnu "$@" "$input_file" 2>&1)
    actual=$(ours "$@" "$input_file" 2>&1)

    if [ "$expected" = "$actual" ]; then
        PASS=$((PASS + 1))
        if [ "$USE_COLOR" -eq 1 ]; then
            printf "\033[0;32mPASS\033[0m %s\n" "$description"
        else
            printf "PASS %s\n" "$description"
        fi
    else
        FAIL=$((FAIL + 1))
        if [ "$USE_COLOR" -eq 1 ]; then
            printf "\033[0;31mFAIL\033[0m %s\n" "$description"
        else
            printf "FAIL %s\n" "$description"
        fi
        printf "     GNU : %s\n" "$(printf '%s' "$expected" | cat -A)"
        printf "     OURS: %s\n" "$(printf '%s' "$actual"   | cat -A)"
    fi
}

# For the plain trees of run-suites-wine.sh: remove what Windows cannot have
# under its name. Wine lists such a file but cannot open it, which fails every
# check that walks the tree.
# run_expect DESC INPUT OUTPUT STATUS ARGS...
# For behaviour newer than the system's GNU tools, so that there is nothing to
# compare with: ours alone, against what the newer source and its tests say.
# INPUT and OUTPUT are printf %b strings; diagnostics are not compared.
run_expect() {
    description="$1"; input="$2"; want="$3"; status="$4"; shift 4
    mkdir -p "$TMPDIR_CMP"
    printf '%b' "$input" > "$TMPDIR_CMP/expect.in"
    printf '%b' "$want" > "$TMPDIR_CMP/expect.want"
    ours "$@" < "$TMPDIR_CMP/expect.in" > "$TMPDIR_CMP/expect.out" 2> "$TMPDIR_CMP/expect.err"
    got=$?
    if [ "$got" -eq "$status" ] && cmp -s "$TMPDIR_CMP/expect.want" "$TMPDIR_CMP/expect.out"; then
        PASS=$((PASS + 1)); printf "PASS %s\n" "$description"
    else
        FAIL=$((FAIL + 1)); printf "FAIL %s\n     want rc=%s out=%s\n     got  rc=%s out=%s err=%s\n" "$description" "$status" "$(cat -A "$TMPDIR_CMP/expect.want")" "$got" "$(cat -A "$TMPDIR_CMP/expect.out")" "$(cat "$TMPDIR_CMP/expect.err")"
    fi
}

windows_names_only() {
    [ "${PLAIN:-0}" = 1 ] || return 0
    find "$1" -depth \( -name '*[<>:"|?*\\]*' -o -name '*[[:cntrl:]]*' -o -name '*.' -o -name '* ' \) \
        ! -name . ! -name .. -exec rm -r -- {} +
}

# run_cmp DESCRIPTION ARG...
# Compares stdout, stderr and exit status separately. Stdin comes from the file
# named by $CMP_STDIN (default /dev/null). GNU runs with LC_ALL=C so its quotes
# are ASCII; the "Try '<program> --help'" program path is normalised because GNU
# prints the path it was invoked with.
norm_err() {
    u=$(printf '%s' "$UTIL" | sed 's/[][\.*^$/#]/\\&/g')
    sed -e "s#^[^ ]*/\([a-z0-9]*\): #\1: #" -e "s# [^ ]*/$u: # $UTIL: #g" -e "s#Try '[^']*'#Try 'PROG'#" -e "s#^Usage: [^ ]*/$u #Usage: $UTIL #"
}
run_cmp() {
    description="$1"
    shift
    in="${CMP_STDIN:-/dev/null}"
    LC_ALL="${CMP_LOCALE:-C}" gnu "$@" < "$in" > "$TMPDIR_CMP.go" 2> "$TMPDIR_CMP.ge"; gx=$?
    LC_ALL="${CMP_LOCALE:-C}" ours "$@" < "$in" > "$TMPDIR_CMP.oo" 2> "$TMPDIR_CMP.oe"; ox=$?
    norm_err < "$TMPDIR_CMP.ge" > "$TMPDIR_CMP.ge2"; norm_err < "$TMPDIR_CMP.oe" > "$TMPDIR_CMP.oe2"
    # Only for the Windows builds (run-suites-wine.sh): file times there have
    # 100 ns steps, so the last two of nine digits are dropped on both sides.
    if [ -n "${COARSE_TIMES:-}" ]; then
        sed -E -i 's/([0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{7})[0-9]{2}/\100/g' \
            "$TMPDIR_CMP.go" "$TMPDIR_CMP.oo" "$TMPDIR_CMP.ge2" "$TMPDIR_CMP.oe2"
    fi
    # Only for the Windows builds: a Windows account's group is not the Linux
    # one (a local account's is "None"). Name it as GNU does, so that the rest
    # of the line is still compared.
    if [ -n "${GROUP_ALIAS:-}" ]; then
        sed -E -i "s/\\bNone\\b/$GROUP_ALIAS/g" "$TMPDIR_CMP.oo"
    fi
    # Only for the Windows builds, for the commands that report a directory in
    # the order the system lists it, which differs: compare the lines sorted.
    if [ -n "${ORDER_FREE:-}" ]; then
        for f in "$TMPDIR_CMP.go" "$TMPDIR_CMP.oo"; do LC_ALL=C sort -o "$f" "$f"; done
    fi
    if cmp -s "$TMPDIR_CMP.go" "$TMPDIR_CMP.oo" && cmp -s "$TMPDIR_CMP.ge2" "$TMPDIR_CMP.oe2" && [ "$gx" = "$ox" ]; then
        PASS=$((PASS + 1)); printf "PASS %s\n" "$description"
    else
        FAIL=$((FAIL + 1)); printf "FAIL %s\n" "$description"
        printf "     GNU  (rc=%s) out: %s err: %s\n" "$gx" "$(cat -A "$TMPDIR_CMP.go")" "$(cat -A "$TMPDIR_CMP.ge2")"
        printf "     OURS (rc=%s) out: %s err: %s\n" "$ox" "$(cat -A "$TMPDIR_CMP.oo")" "$(cat -A "$TMPDIR_CMP.oe2")"
    fi
}
# Every temporary file or directory a test makes (mktemp -d in the scripts
# included) lives under one directory that is removed when the script ends,
# so repeated runs do not fill /tmp.
TEST_TMP="$(mktemp -d)"
TMPDIR="$TEST_TMP"; export TMPDIR
TMPDIR_CMP="$TEST_TMP/cmp"
# Tests may leave read-only directories behind; make them removable first.
# A script that stops before print_summary has not run its cases, so it must not
# report success. (A script that replaces this trap loses that check.)
SUMMARY_DONE=
testlib_exit() {
    status=$?
    chmod -R u+rwx "$TEST_TMP" 2>/dev/null; rm -rf "$TEST_TMP"
    if [ -z "$SUMMARY_DONE" ] && [ "$status" -eq 0 ]; then
        echo "FAIL the suite stopped before its summary" >&2
        status=1
    fi
    exit "$status"
}
trap testlib_exit EXIT

# Of the tree in the current directory: the link count of everything but
# directories, then one line for each set of names that are one file. Inode
# numbers differ between two trees, so they are used only to group the names.
tree_links() {
    find . ! -type d -printf '%p nlink %n\n' | sort
    find . ! -type d -links +1 -printf '%D:%i %p\n' | sort -k2 | awk '{ id = $1; name = substr($0, length(id) + 2); if (id in group) group[id] = group[id] " = " name; else { order[++n] = id; group[id] = name } } END { for (i = 1; i <= n; i++) print "same file: " group[order[i]] }'
}

# run_tree DESC SETUP_CMD ARGS...
# For commands that change the file system. SETUP_CMD (a shell snippet) runs in
# two fresh directories, then GNU and ours run the same arguments, one in each.
# Compared: stdout, normalised stderr, exit status, and the resulting tree
# (path, type, octal mode). Set TREE_UMASK to run both under a given umask,
# TREE_SIZES to compare the sizes of regular files too (and the contents of
# those up to 4 MiB, so that huge sparse files cost nothing), TREE_LINKS to
# compare link counts and which names share a file, and TREE_BLOCKS to compare
# whether regular files are mostly holes or stored in full. Not the exact block
# counts: ext4 may give one of two files written alike a block more for its own
# bookkeeping.
run_tree() {
    description="$1"; setup="$2"; shift 2
    base="$(dirname "$TMPDIR_CMP")/tree"; chmod -R u+rwx "$base" 2>/dev/null; rm -rf "$base"; mkdir -p "$base/g" "$base/o"
    for x in g o; do (cd "$base/$x" && eval "$setup"); done
    # An access time set by the command itself (install -C reads the file it
    # compares) is the wall clock of that run, so the two runs cannot match.
    # Anything this recent is shown as "now"; a copied, older time is compared.
    # The margin covers file time stamps lagging the clock by a tick.
    tree_start=$(($(date +%s) - 2))
    (umask "${TREE_UMASK:-022}"; cd "$base/g" && LC_ALL=C gnu "$@" < "${TREE_STDIN:-/dev/null}" > "$base/g.out" 2> "$base/g.err"; echo $? > "$base/g.rc")
    (umask "${TREE_UMASK:-022}"; cd "$base/o" && ours "$@" < "${TREE_STDIN:-/dev/null}" > "$base/o.out" 2> "$base/o.err"; echo $? > "$base/o.rc")
    # Trees are compared with symlink targets (%l); the two working directories
    # differ only in their last component, which is masked in the output.
    for x in g o; do
        (cd "$base/$x" && { if [ -n "$TREE_TIMES" ]; then find . -type f -printf '%p %A@ %T@\n' | sort | awk -v start="$tree_start" '$2 + 0 >= start { $2 = "now" } $1 ~ /^\.\/(z|e)(\/|$)/ { print } $1 !~ /^\.\/(z|e)(\/|$)/ { print $1, "-", $3 }'; find . -type l -printf '%p %T@\n' | sort; fi; if [ -n "$TREE_OWNER" ]; then find . -printf '%p %y %m %l %u %g\n' | sort; else find . -printf '%p %y %m %l\n' | sort; fi; [ -n "$TREE_CONTENT" ] && find . -type f -exec cksum {} + | sort -k3; [ -n "$TREE_SIZES" ] && { find . -type f -printf '%p size %s\n' | sort; find . -type f -size -4097k -exec cksum {} + | sort -k3; }; [ -n "$TREE_LINKS" ] && tree_links; [ -n "$TREE_BLOCKS" ] && find . -type f -printf '%p %s %b\n' | awk '{ print $1, "size", $2, ($3 * 512 < $2 / 2 ? "mostly holes" : "stored in full") }' | sort; true; } 2>/dev/null > "$base/$x.tree")
        rel="${base#/}"
        norm_err < "$base/$x.err" | sed "s#$base/$x#BASE#g; s#$rel/$x#BASE#g" > "$base/$x.err2"
        norm_err < "$base/$x.out" | sed "s#$base/$x#BASE#g; s#$rel/$x#BASE#g" > "$base/$x.out2"
    done
    if cmp -s "$base/g.out2" "$base/o.out2" && cmp -s "$base/g.err2" "$base/o.err2" && cmp -s "$base/g.rc" "$base/o.rc" && cmp -s "$base/g.tree" "$base/o.tree"; then
        PASS=$((PASS + 1)); printf "PASS %s\n" "$description"
    else
        FAIL=$((FAIL + 1)); printf "FAIL %s\n     GNU  rc=%s err=%s\n     OURS rc=%s err=%s\n" "$description" "$(cat "$base/g.rc")" "$(cat -A "$base/g.err2")" "$(cat "$base/o.rc")" "$(cat -A "$base/o.err2")"
        diff "$base/g.tree" "$base/o.tree" | head -6
    fi
}

skip_test() {
    SKIP=$((SKIP + 1))
    if [ "$USE_COLOR" -eq 1 ]; then
        printf "\033[0;33mSKIP\033[0m %s\n" "$1"
    else
        printf "SKIP %s\n" "$1"
    fi
}

print_summary() {
    TOTAL=$((PASS + FAIL + SKIP))
    printf "\n======================================\n"
    printf " %s: %d/%d passed" "$UTIL" "$PASS" "$TOTAL"
    if [ "$SKIP" -gt 0 ]; then
        printf " (%d skipped)" "$SKIP"
    fi
    printf "\n"
    if [ "$FAIL" -gt 0 ]; then
        if [ "$USE_COLOR" -eq 1 ]; then
            printf " \033[0;31m%d test(s) failed\033[0m\n" "$FAIL"
        else
            printf " %d test(s) failed\n" "$FAIL"
        fi
    else
        if [ "$USE_COLOR" -eq 1 ]; then
            printf " \033[0;32mAll tests passed!\033[0m\n"
        else
            printf " All tests passed!\n"
        fi
    fi
    printf "======================================\n"
    SUMMARY_DONE=1
    # The suites end with print_summary, so this is their exit status.
    [ "$FAIL" -eq 0 ]
}
# For fault injection: true when strace can trace and inject here.
can_inject() {
    strace -o /dev/null -e trace=close -e inject=close:error=EIO:when=9999 /usr/bin/true > /dev/null 2>&1
}

# help_cmp: ours --help must equal GNU's --help minus the "GNU coreutils online
# help" footer (that footer names the GNU project, which we are not).
help_cmp() {
    exp=$(PATH="${GNU_BIN:-/usr/bin}:/usr/bin" LC_ALL=C env "$UTIL" --help | awk '/^GNU coreutils online help/ { exit } { lines[n++] = $0 } END { while (n > 0 && lines[n-1] == "") n--; for (i = 0; i < n; i++) print lines[i] }' | without_gnu_footer)
    # The --json lines are our documented extension (decision 0003, 0005); GNU has none.
    # HELP_SED undoes, for this comparison, the lines for options newer than the
    # system's GNU tools.
    act=$(ours --help | sed -e "${HELP_SED:-}" | grep -v -e '^ *--json ' -e '^Actions (not in GNU):' -e '(not in GNU)$')
    if [ "$exp" = "$act" ]; then PASS=$((PASS + 1)); printf "PASS --help text\n"
    else FAIL=$((FAIL + 1)); printf "FAIL --help text\n"; fi
}

# version_ours DESC [ARG...]: ours must name util-core and its license, never
# claim to be the program it follows. Default argument: --version.
version_ours() {
    _d=$1; shift
    [ $# -gt 0 ] || set -- --version
    _v=$(ours "$@" 2>&1)
    _rc=$?
    if [ $_rc = 0 ] && printf '%s\n' "$_v" | head -n 1 | grep -q ' (util-core) [0-9]' &&
        printf '%s\n' "$_v" | grep -q '^License GPL-3\.0-or-later ' &&
        ! printf '%s\n' "$_v" | grep -q 'Free Software Foundation\|GPLv3\|Written by'; then
        PASS=$((PASS + 1)); printf "PASS %s\n" "$_d"
    else FAIL=$((FAIL + 1)); printf "FAIL %s\n" "$_d"; fi
}

# without_gnu_footer: drop a help text's trailing lines that point at GNU.
without_gnu_footer() {
    awk '/^(Please see also the documentation|GNU coreutils online help:|Report bugs to:|GNU [a-z]+ home page:|Report \(and track|You can report)/ { exit } { lines[n++] = $0 } END { while (n > 0 && lines[n-1] == "") n--; for (i = 0; i < n; i++) print lines[i] }'
}

# usage_cmp DESC ARG...: for cases that print the whole usage text; all must
# agree but GNU's footer.
usage_cmp() {
    _d=$1; shift
    _e=$(PATH="${GNU_BIN:-/usr/bin}:/usr/bin" LC_ALL=C "$UTIL" "$@" 2>&1 </dev/null)
    _er=$?
    _a=$(ours "$@" 2>&1 </dev/null)
    _ar=$?
    _e=$(printf '%s\n' "$_e" | sed "s#${GNU_BIN:-/usr/bin}/##g" | without_gnu_footer)
    _a=$(printf '%s\n' "$_a" | sed "s#$BIN_DIR/##g" | without_gnu_footer)
    if [ "$_er" = "$_ar" ] && [ "$_e" = "$_a" ]; then PASS=$((PASS + 1)); printf "PASS %s\n" "$_d"
    else FAIL=$((FAIL + 1)); printf "FAIL %s (%s / %s)\n" "$_d" "$_er" "$_ar"; fi
}

# Build the locales named (as in /usr/share/i18n/locales) and point LOCPATH at
# them; false where that cannot be done. `drop_locales` undoes it.
make_locales() {
    command -v localedef > /dev/null || return 1
    LOCALES_DIR=$(mktemp -d) || return 1
    for _l in "$@"; do
        [ -e "/usr/share/i18n/locales/$_l" ] || { rm -rf "$LOCALES_DIR"; return 1; }
        localedef -i "$_l" -f UTF-8 --no-archive "$LOCALES_DIR/$_l.utf8" > /dev/null 2>&1
        [ -f "$LOCALES_DIR/$_l.utf8/LC_TIME" ] || { rm -rf "$LOCALES_DIR"; return 1; }
    done
    LOCPATH=$LOCALES_DIR
    export LOCPATH
}

drop_locales() {
    unset LOCPATH
    rm -rf "$LOCALES_DIR"
}

