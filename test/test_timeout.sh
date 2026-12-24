#!/bin/sh
# timeout: differential tests against GNU timeout 9.7 (C locale). References:
# GNU manual "timeout invocation". Durations are short (0.1-0.3 s).
UTIL="timeout"
. "$(dirname "$0")/testlib.sh"
help_cmp
run_cmp "no args"
run_cmp "duration only"        1
run_cmp "bad duration"         abc true
run_cmp "bad suffix"           1x true
run_cmp "negative duration"    -- -1 true
run_cmp "empty duration"       '' true
run_cmp "suffix only"          s true
run_cmp "plus sign"            +1 true
run_cmp "nan"                  nan true
run_cmp "inf"                  inf true
run_cmp "fast command"         5 true
run_cmp "fast false"           5 false
run_cmp "exit status passes"   5 sh -c 'exit 3'
run_cmp "output passes"        5 echo hello
run_cmp "stdin passes"         5 cat
run_cmp "zero means none"      0 true
run_cmp "0s"                   0s true
run_cmp "0.0"                  0.0 true
run_cmp "1s suffix"            1s true
run_cmp "1m suffix"            1m true
run_cmp "1h suffix"            1h true
run_cmp "1d suffix"            1d true
run_cmp "fraction suffix"      .5s true
run_cmp "1e0"                  1e0 true
run_cmp "timeout 124"          0.2 sleep 5
run_cmp "timeout via suffix"   0.2s sleep 5
run_cmp "-s KILL"              -s KILL 0.2 sleep 5
run_cmp "-s 9"                 -s 9 0.2 sleep 5
run_cmp "-s HUP"               -s HUP 0.2 sleep 5
run_cmp "-sINT"                -sINT 0.2 sleep 5
run_cmp "--signal=KILL"        --signal=KILL 0.2 sleep 5
run_cmp "-s SIGTERM"           -s SIGTERM 0.2 sleep 5
run_cmp "-s lower"             -s term 0.2 sleep 5
run_cmp "-s bad"               -s FOO 1 true
run_cmp "-s needs arg"         -s
run_cmp "--preserve-status"    --preserve-status 0.2 sleep 5
run_cmp "-p with exit"         -p 5 sh -c 'exit 4'
run_cmp "-p -s KILL"           -p -s KILL 0.2 sleep 5
run_cmp "-v"                   -v 0.2 sleep 5
run_cmp "-v KILL"              -v -s KILL 0.2 sleep 5
run_cmp "-v long cmd"          -v 0.2 sleep 5.0
run_cmp "ignores TERM"         -k 0.2 0.2 sh -c 'trap "" TERM; sleep 5'
run_cmp "kill-after verbose"   -v -k 0.2 0.2 sh -c 'trap "" TERM; sleep 5'
run_cmp "--kill-after="        --kill-after=0.2 0.2 sh -c 'trap "" TERM; sleep 5'
run_cmp "-k bad"               -k abc 1 true
run_cmp "-k not needed"        -k 1 5 true
run_cmp "-f"                   -f 0.2 sleep 5
run_cmp "--foreground"         --foreground 5 true
run_cmp "child killed by sig"  5 sh -c 'kill -9 $$'
run_cmp "child TERM itself"    5 sh -c 'kill -TERM $$'
run_cmp "child HUP itself"     5 sh -c 'kill -HUP $$'
run_cmp "timeout then signaled" 0.2 sh -c 'sleep 5'
run_cmp "not found"            1 nonexistent-cmd
run_cmp "directory"            1 /etc
run_cmp "not executable"       1 /etc/passwd
run_cmp "options after cmd"    5 true --help
run_cmp "-- before command"    1 -- true
run_cmp "dash command"         1 --
run_cmp "bad option"           -x 1 true
run_cmp "long abbrev"          --pres 5 true
run_cmp "ambiguous"            --k 5 true
run_cmp "group kill"           0.2 sh -c 'sleep 5 & wait'
run_cmp "ignore TERM -s KILL"  -s KILL 0.2 sh -c 'trap "" TERM; sleep 5'
run_cmp "continues stopped"    -s TERM 0.3 sh -c 'kill -STOP $$'
# A command that reads the terminal while timeout is not in the foreground
# group (here: run by a shell) is stopped; timeout must keep running and end
# it at the limit. Each case runs a shell as the leader of a new session on a
# pty. Whatever is left after 10 s counts as a failure and is killed.
tty_run() { # SHELL-SCRIPT: prints the output, then "left=N" stray processes
    LC_ALL=C timeout 30 python3 -I - "$1" <<'PY'
import os, pty, select, signal, sys, time
pid, fd = pty.fork()
if pid == 0:
    os.execv("/bin/sh", ["sh", "-c", sys.argv[1]])
def session():
    found = []
    for d in os.listdir("/proc"):
        if d.isdigit() and int(d) != pid:
            try:
                fields = open("/proc/%s/stat" % d).read().rpartition(")")[2].split()
            except OSError:
                continue
            if int(fields[3]) == pid and fields[0] != "Z":
                found.append(int(d))
    return found
out, done, end = b"", False, time.time() + 10
while not done and time.time() < end:
    if select.select([fd], [], [], 0.1)[0]:
        try:
            out += os.read(fd, 4096)
        except OSError:
            time.sleep(0.05)
    done = os.waitpid(pid, os.WNOHANG)[0] != 0
while done and select.select([fd], [], [], 0.2)[0]:
    try:
        chunk = os.read(fd, 4096)
    except OSError:
        break
    if not chunk:
        break
    out += chunk
time.sleep(0.3)
left = session()
for p in left + ([] if done else [pid]):
    try:
        os.kill(p, signal.SIGKILL)
    except OSError:
        pass
sys.stdout.write(out.decode(errors="replace").replace("\r", ""))
print("left=%d" % len(left))
PY
}
tty_case() { # DESC EXPECTED SHELL-SCRIPT
    got=$(tty_run "$3")
    if [ "$got" = "$2" ]; then
        PASS=$((PASS + 1)); echo "PASS $1"
    else
        FAIL=$((FAIL + 1)); echo "FAIL $1"; printf '%s\n' "$got" | head -n 8
    fi
}
if command -v python3 > /dev/null; then
    tty_case "limit enforced on a command reading the terminal" "rc=124
left=0" "\"$BIN_DIR/timeout\" 1 cat; echo rc=\$?"
    tty_case "limit enforced when a grandchild reads the terminal" "rc=124
left=0" "\"$BIN_DIR/timeout\" 1 sh -c 'cat; :'; echo rc=\$?"
    tty_case "-v writes under stty tostop from the background" "timeout: sending signal TERM to command 'cat'
rc=124
left=0" "stty tostop; \"$BIN_DIR/timeout\" -v 1 cat 2>&1 | /bin/cat; \"$BIN_DIR/timeout\" 1 cat; echo rc=\$?"
else
    skip_test "timeout on a terminal (needs python3)"
fi
# The command gets the default actions of the terminal stop signals.
got=$(sh -c 'trap "" TTIN TTOU; "$1" 5 grep SigIgn /proc/self/status' sh "$BIN_DIR/timeout")
ref=$(sh -c 'trap "" TTIN TTOU; "$1" 5 grep SigIgn /proc/self/status' sh "${GNU_BIN:-/usr/bin}/timeout")
if [ -n "$got" ] && [ "$got" = "$ref" ]; then
    PASS=$((PASS + 1)); echo "PASS command does not inherit ignored terminal stops"
else
    FAIL=$((FAIL + 1)); echo "FAIL command does not inherit ignored terminal stops ($got, GNU $ref)"
fi
# -k 0 is no follow-up KILL at all.
for k in 0 0s; do
    got=$("$BIN_DIR/timeout" -k $k 0.3 sh -c 'trap "" TERM; sleep 1; echo survived'; echo "rc=$?")
    if [ "$got" = "survived
rc=124" ]; then PASS=$((PASS + 1)); echo "PASS -k $k sends no KILL"
    else FAIL=$((FAIL + 1)); echo "FAIL -k $k sends no KILL: $got"; fi
done
# Any duration that is not zero is a limit, however small.
for d in 1e-10 0.0000000001s 1e-400; do run_cmp "tiny duration $d" "$d" sleep 3; done
for d in 0 0.0 0e5; do run_cmp "no limit $d" "$d" sleep 0.2; done
# Signals sent to timeout reach the command, the --signal one too; ALRM
# makes the limit expire at once.
sent() { # BINARY SIGNAL-TO-SEND TIMEOUT-ARGS...
    t=$1; sig=$2; shift 2
    "$t" "$@" sh -c 'for s in USR1 HUP TERM; do trap "echo child-got-$s; exit 3" $s; done; sleep 2 & wait; echo untouched' > "$TEST_TMP/sent" 2>/dev/null &
    p=$!; sleep 0.5; kill -$sig $p; wait $p; echo "status $?"; cat "$TEST_TMP/sent"
}
for c in "USR1 -s USR1 3" "TERM -s USR2 3" "ALRM 3" "ALRM -s USR1 3" "ALRM --preserve-status -s USR1 3" "USR1 --foreground -s USR1 3" "HUP -s USR1 3" "ALRM 0"; do
    exp=$(sent "${GNU_BIN:-/usr/bin}/timeout" $c); act=$(sent "$BIN_DIR/timeout" $c)
    if [ "$exp" = "$act" ]; then PASS=$((PASS + 1)); echo "PASS signal $c"
    else FAIL=$((FAIL + 1)); echo "FAIL signal $c: GNU [$exp] ours [$act]"; fi
done
# As execvp, a script without a "#!" line is run by the shell (MISC-007).
printf 'echo no-shebang "$@"; exit 3\n' > "$TEST_TMP/nsh"; chmod +x "$TEST_TMP/nsh"
exp=$(cd "$TEST_TMP" && LC_ALL=C gnu 3 ./nsh a b </dev/null 2>/dev/null; echo "status $?")
act=$(cd "$TEST_TMP" && LC_ALL=C ours 3 ./nsh a b </dev/null 2>/dev/null; echo "status $?")
rm -f "$TEST_TMP/nohup.out"
if [ "$exp" = "$act" ]; then PASS=$((PASS + 1)); echo "PASS script without a #! line"
else FAIL=$((FAIL + 1)); echo "FAIL script without a #! line: GNU $exp, ours $act"; fi

# An inherited "ignore SIGCHLD" does not lose the status (MISC-011).
"$BIN_DIR/env" --ignore-signal=CHLD "$BIN_DIR/timeout" 3 sh -c 'exit 7'; st=$?
if [ "$st" = 7 ]; then PASS=$((PASS + 1)); echo "PASS SIGCHLD ignored"
else FAIL=$((FAIL + 1)); echo "FAIL SIGCHLD ignored: status $st"; fi

# A signal that arrives just as the command starts is passed on to it, not left
# to kill timeout alone (MISC-014). strace delivers it right after the fork.
if command -v strace > /dev/null 2>&1 &&
    strace -o "$TEST_TMP/start.trace" -e trace=rt_sigaction "$BIN_DIR/timeout" 5 true 2> /dev/null &&
    when=$(grep -n 'SIGTTIN, {sa_handler=SIG_IGN' "$TEST_TMP/start.trace" | cut -d: -f1) && [ -n "$when" ]; then
    rm -f "$TEST_TMP/survived"
    ( strace -o "$TEST_TMP/start.trace" -e trace=rt_sigaction -e inject=rt_sigaction:signal=SIGTERM:when="$when" \
        "$BIN_DIR/timeout" 5 sh -c "sleep 1; : > '$TEST_TMP/survived'" ) 2> /dev/null
    sleep 2
    if [ ! -e "$TEST_TMP/survived" ]; then PASS=$((PASS + 1)); echo "PASS a signal during startup reaches the command"
    else FAIL=$((FAIL + 1)); echo "FAIL a signal during startup left the command running"; fi
else
    echo "SKIP a signal during startup (no strace)"
fi

# White space before a number, as GNU reads it (issue #10).
run_cmp "leading blank duration" ' 1' true
run_cmp "leading blank kill-after" -k ' 1' 1 true
run_cmp "leading blank inf" ' inf' true
run_cmp "trailing blank" '1 ' true

# Signals timeout handles are not left ignored in the command, as GNU.
for sig in HUP INT QUIT TERM ALRM; do
    ( trap '' $sig; "$BIN_DIR/timeout" 2 grep SigIgn /proc/self/status ) > "$TEST_TMP/u"
    ( trap '' $sig; "${GNU_BIN:-/usr/bin}/timeout" 2 grep SigIgn /proc/self/status ) > "$TEST_TMP/g"
    if cmp -s "$TEST_TMP/u" "$TEST_TMP/g"; then PASS=$((PASS + 1)); echo "PASS ignored $sig is reset"
    else FAIL=$((FAIL + 1)); echo "FAIL ignored $sig is reset"; fi
done

print_summary
[ "$FAIL" -eq 0 ]
