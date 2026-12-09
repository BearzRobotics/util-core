#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Run the Linux differential suites against the Windows (x86_64-windows) builds
# under wine. The suites are used as they are: each command in their bin folder
# is a script that starts NAME.exe.
#
#   zig build -Dtarget=x86_64-windows -Doptimize=ReleaseSafe -Dman=false --prefix zig-out-win
#   scripts/run-suites-wine.sh [SUITE...]
#
# Without SUITE it runs every suite run-suites.sh runs (so never sync, df or rm).
#
# test/windows_expected_failures.txt lists the checks that cannot pass on
# Windows, each with the reason. The run fails on a failure that is not listed,
# on a suite that does not reach its summary, and on a listed check that no
# longer fails.
#
# Wine runs the same programs against its own copy of the Windows API. It is not
# Windows: test/test_windows_vm.sh is still needed for the file system, cmd.exe
# and PowerShell.
#
# Each suite runs in its own sandbox (bubblewrap: the file system read-only, an
# empty /tmp) under a memory limit (a systemd scope), because Windows programs
# can reach the whole file system through wine and some checks feed endless
# input.
#
# Environment:
#   WIN_BIN        NAME.exe files            (default zig-out-win/bin)
#   LOGS           logs and scratch tree     (default zig-out-win/suite-logs)
#   JOBS           suites at a time          (default 2)
#   SUITE_TIMEOUT  seconds for one suite     (default 900)
#   MEMORY         memory limit of one suite (default 4G)
#   PLAIN          1: the experiment below (default 0)
#
# Wine shows Windows programs a Linux symbolic link as the thing it points to,
# a FIFO as no FIFO, and its own idea of the permissions. One such entry in a
# suite's test tree fails every check that lists the tree. With PLAIN=1,
# "ln -s", mkfifo and chmod do nothing while the suites build their trees, so
# that GNU and the Windows programs see the same files. The one name that is not
# means nothing either way, and neither does the order find or du report in.
# In ls, stat and find the Windows group name "None" counts as the Linux one.
 A check of links, FIFOs or permissions then compares nothing: its result
# means nothing either way, and neither does the order find or du report in.
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
WIN_BIN=${WIN_BIN:-$ROOT/zig-out-win/bin}
LOGS=${LOGS:-$ROOT/zig-out-win/suite-logs}
JOBS=${JOBS:-2}
SUITE_TIMEOUT=${SUITE_TIMEOUT:-900}
MEMORY=${MEMORY:-4G}
PLAIN=${PLAIN:-0}
EXPECTED=$ROOT/test/windows_expected_failures.txt

PREFIX_MOUNT=
# The Windows programs' own PATH starts with their folder, as after init.cmd:
# xargs, env, find -exec and the like look commands up there.
WINE_PATH="Z:$(printf '%s' "$(cd "$WIN_BIN" 2>/dev/null && pwd || printf '%s' "$WIN_BIN")" | tr '/' '\\')"

# The sandbox of one command: nothing outside $LOGS and /tmp can be written, and
# there is no display, so a program that crashes cannot put a window on the
# desktop (wine's debugger still starts; what it says goes to the log).
sandbox() {
    systemd-run --user --scope -q -p MemoryMax="$MEMORY" -p MemorySwapMax=0 -- \
        bwrap --ro-bind / / --dev /dev --proc /proc --tmpfs /tmp --tmpfs "/run/user/$(id -u)" \
        --bind "$LOGS" "$LOGS" $PREFIX_MOUNT --setenv TMPDIR /tmp --setenv HOME /tmp --setenv WINEDEBUG -all \
        --setenv WINEPREFIX /tmp/wine --setenv WINEPATH "$WINE_PATH" --setenv COARSE_TIMES 1 --unshare-pid --die-with-parent \
        --unsetenv DISPLAY --unsetenv WAYLAND_DISPLAY \
        sh -c 'ulimit -c 0 2>/dev/null; exec "$@"' sh "$@"
}

# One suite (called through xargs below).
if [ "${1:-}" = --one ]; then
    name=$2
    start=$(date +%s)
    # The shared wine prefix, with this suite's changes kept in memory and
    # thrown away: copying it (over 1 GB) for every suite is far too slow.
    PREFIX_MOUNT="--overlay-src $LOGS/prefix --tmp-overlay /tmp/wine"
    # shellcheck disable=SC2016
    sandbox sh -c 'umask 022; [ "$1" = 1 ] && PATH="$2/plain:$PATH"
        case $1$5 in 1find | 1du) export ORDER_FREE=1 ;; esac
        case $1$5 in 1ls | 1stat | 1find) GROUP_ALIAS=$(id -gn) && export GROUP_ALIAS ;; esac
        exec timeout "$3" sh "$4"' \
        sh "$PLAIN" "$LOGS" "$SUITE_TIMEOUT" "$LOGS/tree/test/test_$name.sh" "$name" > "$LOGS/$name.log" 2>&1 < /dev/null
    echo "$?" > "$LOGS/$name.status"
    echo "ran $name ($(($(date +%s) - start)) s)"
    exit 0
fi

bwrap --help 2>&1 | grep -q -e --tmp-overlay || { echo "run-suites-wine: bubblewrap 0.11 or later is needed" >&2; exit 2; }
for tool in wine bwrap systemd-run; do
    command -v "$tool" >/dev/null 2>&1 || { echo "run-suites-wine: $tool is needed" >&2; exit 2; }
done
[ -f "$WIN_BIN/util-core.exe" ] || { echo "run-suites-wine: no Windows build in $WIN_BIN (see the header)" >&2; exit 2; }
[ -x /usr/bin/ls ] || { echo "run-suites-wine: the suites compare with GNU tools in /usr/bin" >&2; exit 2; }

all=$(sed -n '/^RUN="/,/"$/p' "$ROOT/scripts/run-suites.sh" | sed 's/^RUN=//' | tr -d '"')
names=${*:-$all}
for n in $names; do
    case " $(echo $all) " in
    *" $n "*) ;;
    *) echo "run-suites-wine: $n is not a suite that may run unattended" >&2; exit 2 ;;
    esac
done

mkdir -p "$LOGS" || exit 2
LOGS=$(cd "$LOGS" && pwd)
rm -rf "${LOGS:?}/tree" "${LOGS:?}/prefix"
rm -f "${LOGS:?}"/*.log "${LOGS:?}"/*.status
rm -rf "${LOGS:?}/plain"
mkdir -p "$LOGS/tree/zig-out/bin"
cp -R "$ROOT/test" "$LOGS/tree/test"
WIN_BIN=$(cd "$WIN_BIN" && pwd)
for exe in "$WIN_BIN"/*.exe; do
    n=${exe##*/}
    n=${n%.exe}
    printf '#!/bin/sh\nexec wine "%s" "$@"\n' "$exe" > "$LOGS/tree/zig-out/bin/$n"
    chmod +x "$LOGS/tree/zig-out/bin/$n"
done

# Make the wine prefix once; each suite starts from a copy.
# shellcheck disable=SC2016
sandbox sh -c 'wineboot -i >/dev/null 2>&1; wine reg add "HKCU\\Software\\Wine\\WineDbg" /v ShowCrashDialog /t REG_DWORD /d 0 /f >/dev/null 2>&1; wineserver_bin=$(command -v wineserver || echo /usr/lib/wine/wineserver); "$wineserver_bin" -w 2>/dev/null; cp -a /tmp/wine "$1/prefix"' sh "$LOGS" ||
    { echo "run-suites-wine: cannot make a wine prefix" >&2; exit 2; }

if [ "$PLAIN" = 1 ]; then
    mkdir -p "$LOGS/plain"
    # shellcheck disable=SC2016
    printf '#!/bin/sh\nfor a in "$@"; do case $a in --symbolic | -[!-]*s* | -s*) exit 0 ;; esac; done\nexec /usr/bin/ln "$@"\n' > "$LOGS/plain/ln"
    printf '#!/bin/sh\nexit 0\n' > "$LOGS/plain/mkfifo"
    cp "$LOGS/plain/mkfifo" "$LOGS/plain/chmod"
    chmod +x "$LOGS/plain/ln" "$LOGS/plain/mkfifo" "$LOGS/plain/chmod"
fi

export WIN_BIN LOGS SUITE_TIMEOUT MEMORY PLAIN
printf '%s\n' $names | xargs -P "$JOBS" -I{} sh "$ROOT/scripts/run-suites-wine.sh" --one {}

# ---- judge each log against the list of expected failures
total_pass=0
total_expected=0
bad=0
for n in $names; do
    log=$LOGS/$n.log
    status=$(cat "$LOGS/$n.status" 2>/dev/null || echo none)
    # The two shapes of final line: testlib.sh's and the scripts' own.
    finished=0
    grep -aqE '([0-9]+/[0-9]+ passed|[0-9]+ passed, [0-9]+ failed)' "$log" && finished=1
    # Prints: UNEXPECTED, STALE and a last line with the counts.
    awk -v suite="$n" -v finished="$finished" -v status="$status" '
        # The list: suite, check and reason, separated by tabs. A check ending
        # in "*" stands for every name that starts as it does.
        FNR == NR {
            if ($0 ~ /^#/ || $0 == "") next
            split($0, f, "\t")
            if (f[1] == suite) { want[++count] = f[2] }
            next
        }
        /^FAIL / { fail(substr($0, 6)) }
        function fail(name,   i, w) {
            failures++
            for (i = 1; i <= count; i++) {
                w = want[i]
                if (name == w || (w ~ /\*$/ && index(name, substr(w, 1, length(w) - 1)) == 1)) {
                    seen[i] = 1
                    expected++
                    return
                }
            }
            print "UNEXPECTED " suite ": " name
            unexpected++
        }
        END {
            if (!finished) fail("(the suite did not finish)")
            else if (status != 0 && failures == 0) fail("(status " status " without a failed check)")
            for (i = 1; i <= count; i++) if (!(i in seen)) { print "STALE " suite ": " want[i]; unexpected++ }
            print "COUNTS " expected + 0 " " unexpected + 0
        }
    ' "$EXPECTED" "$log" > "$LOGS/verdict"
    set -- $(sed -n 's/^COUNTS //p' "$LOGS/verdict")
    passed=$(grep -aoE '[0-9]+(/[0-9]+)? passed' "$log" | tail -n 1 | sed 's/[^0-9].*//')
    # Suites with their own summary print no line for a check that passed.
    total_pass=$((total_pass + ${passed:-0}))
    total_expected=$((total_expected + $1))
    if [ "$2" -ne 0 ]; then
        bad=$((bad + 1))
        printf 'FAIL %s: %s unexpected (%s expected, %s passed)\n' "$n" "$2" "$1" "${passed:-?}"
        grep -v '^COUNTS' "$LOGS/verdict" | head -n "${SHOW:-5}" | cut -c1-200 | sed 's/^/    /'
    else
        printf 'ok   %s (%s passed, %s expected failures)\n' "$n" "${passed:-?}" "$1"
    fi
done

echo
echo "$total_pass checks passed, $total_expected failed as expected; logs in $LOGS"
if [ "$bad" -ne 0 ]; then
    echo "run-suites-wine: $bad suites with unexpected results"
    exit 1
fi
echo "run-suites-wine: all passed"
