# NAME

timeout - run a command with a time limit

# SYNOPSIS

    timeout [OPTION] DURATION COMMAND [ARG]...
    timeout --help
    timeout --version

# DESCRIPTION

**timeout** starts COMMAND and, if it is still running after DURATION, sends it a signal (TERM unless you choose another) to stop it. It is the standard way to keep a script from hanging on a stalled network fetch, a runaway test, or a program that may wait forever. If COMMAND finishes earlier, **timeout** exits at once with COMMAND's exit status and nothing is sent.

The exit status tells you what happened: 124 means "it timed out", anything else is COMMAND's own status, and 125-127 mean timeout itself failed or could not start COMMAND.

Unless **--foreground** is given, timeout makes itself the leader of a new process group, and sends the signal to **every process in the group**, so the descendants of COMMAND (a shell script's children, `make` jobs) are stopped too. This also means a timeout started from a terminal shell prompt moves out of the terminal's foreground job: use **--foreground** when COMMAND must read from the terminal or receive Ctrl-C.

The time limit is measured with a clock that does not run while the system is suspended. Termination is polite by default: TERM can be caught or ignored by the target. Use **--kill-after** to escalate to KILL, which cannot be ignored.

```text
 start COMMAND
     |
     +-- exits before DURATION ---------------> exit with COMMAND's status
     |
     +-- DURATION elapses --> send SIGNAL (default TERM), then CONT
              |
              +-- exits ---------------------> 124   (or its status with -p)
              |
              +-- -k KILLDELAY passes ------> send KILL
                          `------------------> 137   (128+9: KILL, see below)
```

# OPTIONS

-s SIGNAL, --signal=SIGNAL
: The signal sent when the time runs out. A name with or without the `SIG` prefix (`HUP`, `SIGHUP`, `INT`, `KILL`, `USR1`, ...) or a number (`9`). An unknown name: `timeout: 'FOO': invalid signal`, status 125. Default: TERM (15). The chosen signal is also forwarded when it is delivered to timeout itself.

-k DURATION, --kill-after=DURATION
: If COMMAND is still running this long after the first signal was sent, send KILL. Same duration syntax. `0` (and the default) means never send KILL. Useful when COMMAND might trap or ignore TERM. Note that the KILL ends the whole process group, which includes timeout itself in the default mode, see CAVEATS.

-p, --preserve-status
: Exit with the status COMMAND ends with even when the signal was sent by timeout (for example 143 for a command killed by TERM), instead of 124.

-f, --foreground
: Do not create a new process group and do not signal the group: only COMMAND gets the signal, and its children are not timed out. Use this when running timeout in a script from an interactive shell and COMMAND needs to read from the terminal (`timeout -f 60 ssh host`) or to see terminal-generated signals such as Ctrl-C and Ctrl-Z.

-v, --verbose
: Report on standard error each signal timeout sends: `timeout: sending signal TERM to command 'sleep'`.

--help
: Print usage to standard output and exit 0.

--version
: Print version and exit 0.

--
: End of options.

Option parsing stops at DURATION (POSIX style) so options after it are passed to COMMAND: `timeout 5 ls -l` runs `ls -l`. Options can be bundled (`-pv`) and abbreviated if unambiguous (`--kill=2`, `--pre`).

# DURATION

DURATION is a non-negative floating-point number (`5`, `0.5`, `.1`, `1e-3`, `0x1p-2`) with an optional suffix: `s` seconds (default), `m` minutes, `h` hours, `d` days. A **duration of 0 disables the timeout** (COMMAND runs as long as it likes). A positive value too small to represent is rounded up to 1 nanosecond; the largest values saturate. Anything else (`abc`, `1x`, `-1`, empty, `10M`) is rejected: `timeout: invalid time interval '1x'`, status 125. Only a single number is allowed (no `1m30s`).

# OPERANDS

DURATION
: The time limit. See above.

COMMAND [ARG]...
: Program to run, found in PATH unless it contains a slash. It cannot be a shell built-in or function; use `timeout 5 sh -c '...'`. It is started as a child (not exec'd), because timeout must wait for it.

# SIGNALS

timeout installs handlers for SIGHUP, SIGINT, SIGQUIT, SIGTERM, SIGALRM and for the signal chosen with **-s** (when catchable):

| Signal received by timeout | Behaviour |
|---|---|
| HUP, INT, QUIT, TERM, or the **-s** signal | passed on to COMMAND (and, in group mode, the group) |
| ALRM | acts as an expiry of the time limit: sends the **-s** signal now |
| TSTP, TTIN, TTOU | ignored by timeout while it supervises |

COMMAND starts with the default action of HUP, INT, QUIT, TERM, ALRM, TTIN, TTOU and the **-s** signal, even if timeout was started with them ignored.

The command is also sent SIGCONT after a signal other than KILL or CONT, so a stopped command can receive the signal and terminate. If COMMAND dies from a signal that timeout did not cause, timeout kills itself with the same signal, so the parent sees the true cause.

# OUTPUT

timeout itself writes nothing to standard output (except **--help** and **--version**); COMMAND's streams are inherited. With **-v**, notices go to standard error. Standard input is inherited and not read.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 124 | COMMAND timed out and **--preserve-status** was not given. |
| 125 | timeout itself failed: invalid option, duration or signal, missing operand, unable to monitor, wait failure. |
| 126 | COMMAND was found but could not be run. |
| 127 | COMMAND was not found. |
| 137 | COMMAND, or timeout itself, was killed by SIGKILL (128+9). |
| 128+N | COMMAND was killed by signal N that timeout did not send (for example 130 for SIGINT, 143 for SIGTERM); with **-p** also when timeout sent it. |
| other | The exit status of COMMAND. |

# ENVIRONMENT

PATH
: Used to find COMMAND. All other variables are passed through unchanged.

# EXAMPLES

Give a command 1 second (output: status 124):

    $ timeout 1 sleep 3; echo $?
    124

Quick command, no timeout, its own status:

    $ timeout 2 sleep 0.1; echo $?
    0
    $ timeout 1 sh -c 'exit 5'; echo $?
    5

See what is sent, and keep the command's own status:

    $ timeout -v 1 sleep 3
    timeout: sending signal TERM to command 'sleep'
    $ timeout -p 1 sleep 3; echo $?
    143

Choose the signal; escalate to KILL if it is ignored:

    timeout -s HUP 30 ./server
    timeout -k 5 60 ./stubborn           # TERM at 60 s, KILL at 65 s

Units and fractions:

    timeout 0.5 ./probe
    timeout 90m ./long-job
    timeout 2d ./batch

Disable the limit (duration 0):

    timeout 0 ./job                       # same as ./job

Use in conditionals:

    if timeout 5 curl -fsS https://example.org/ >/dev/null; then
        echo reachable
    else
        case $? in
            124) echo "timed out" ;;
            *)   echo "failed" ;;
        esac
    fi

Interactive command that needs the terminal:

    timeout -f 300 ssh server

Test a command that may wait for ever on endless input, with a memory cap:

    ( ulimit -v 2000000; timeout 2 yes | wc -c )

# DIAGNOSTICS

timeout: invalid time interval 'abc'
: DURATION (or the **-k** value) is not a number with an optional s/m/h/d. Status 125.

timeout: 'FOO': invalid signal
: Unknown signal name or number for **-s**. Status 125. List names with `kill -l`.

timeout: failed to run command 'nonexist': No such file or directory
: COMMAND not found. Status 127. `Permission denied` (not executable) is status 126.

Try 'timeout --help' for more information.
: Printed alone when DURATION or COMMAND is missing. Status 125.

timeout: invalid option -- '1'
: A negative duration looks like an option. Durations cannot be negative. Status 125.

timeout: sending signal TERM to command 'sleep'
: Verbose notice (**-v**), not an error.

timeout: unable to monitor the command / error waiting for the command
: A system call failed (Linux 5.3 or later is needed for pidfd). Status 125.

# TROUBLESHOOTING

"timeout reports 124 but the command still runs."
: It trapped or ignored TERM. Add `-k 5` or use `-s KILL`.

"Ctrl-C does not stop my command under timeout."
: In group mode timeout is not in the terminal's foreground group; use `-f`, or send the signal to timeout with `kill`.

"Only the wrapper died, children keep running."
: With **--foreground** only the direct child is signalled. Drop **-f** (default) to signal the whole group, or have the shell script clean up its children.

"The status is 137 and my shell printed Killed."
: KILL went to the whole group in default mode, including timeout itself (see CAVEATS). The exit status is still 137, not 124.

"timeout 0 does not time out."
: Zero means no limit.

# CAVEATS

With **-s KILL** or when **--kill-after** fires, the signal is sent to the whole process group in default mode, and timeout is a member of that group, so timeout itself is killed; the exit status seen by the parent is 137 (and the shell may print "Killed"), not 124. Use **-p** and a catchable signal first when you need to distinguish "timed out" from "killed by something else".

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/timeout --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "timeout invocation" (`info '(coreutils) timeout invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/timeout-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), timeout, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/timeout.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_timeout.sh`).

See docs/compatibility/timeout.md for details.

# LIMITATIONS

- Requires Linux 5.3+ (pidfd_open).
- `--help` omits the "GNU coreutils online help" footer.

# SEE ALSO

sleep(1), nice(1), nohup(1), kill(1), signal(7), docs/compatibility/timeout.md

# VERSION

This manual describes util-core 0.7.0.
