# NAME

sleep - delay (pause, wait) for a specified amount of time

# SYNOPSIS

    sleep NUMBER[SUFFIX]...
    sleep --help
    sleep --version

# DESCRIPTION

**sleep** does nothing for the given length of time and then exits with status 0. Use it to pace a loop, to wait for a service to come up, to delay a command in a script, or to test timeouts. The delay is in seconds by default and NUMBER need not be an integer (`sleep 0.25`). An optional one-letter SUFFIX selects another unit. When several operands are given, **sleep** waits for the **sum** of all of them (`sleep 1m 30s` waits 90 seconds).

The wait uses the system's monotonic clock that does not advance while the machine is suspended (an "awake" clock), so a laptop that sleeps for an hour in the middle of `sleep 600` still waits the remaining time after resuming. Time is not corrected for clock changes. Long delays are performed in slices of at most 2147483647 seconds (about 68 years), so very large values do not fail.

No output is produced. The process is terminated by a signal like any other (SIGTERM, SIGINT, SIGHUP): then there is no exit status of its own and the shell reports 128 plus the signal number (143 for SIGTERM, 130 for SIGINT), and timeout(1) reports 124.

# OPTIONS

--help
: Print usage to standard output and exit 0. Recognised wherever it appears before an invalid operand (`sleep 5 --help` prints help and does not sleep), but not after `--`.

--version
: Print version and exit 0. Same placement rule as **--help**.

--
: End of options. Everything after it is a time operand.

There are no other options. Abbreviations of long options (`--h`) are rejected. An argument that begins with `-` and a digit or dot is not an option but a (negative) number and is rejected as an invalid time interval, because negative durations make no sense. The one exception is `-0`, which is zero.

# OPERANDS

NUMBER[SUFFIX]
: A non-negative number: decimal (`5`, `0.5`, `.5`, `+5`), with exponent (`1e-1`), hexadecimal including hexadecimal floating point (`0x1p-2` is 0.25 seconds), or `inf` / `infinity` (any case) to wait forever. A single trailing letter sets the unit:

| Suffix | Unit | Multiplier |
|---|---|---|
| none or `s` | seconds | 1 |
| `m` | minutes | 60 |
| `h` | hours | 3600 |
| `d` | days | 86400 |

At least one operand is required. Operands are added together (`sleep 1h 30m`, `sleep 0.5 0.5`). An empty string, a lone suffix (`s`), a negative number, `nan`, a trailing junk (`1x`) or an uppercase suffix (`5M`) is invalid, and a single invalid operand makes the whole command fail before sleeping. The suffix `w` for weeks, `y` for years and combined forms like `1h30m` are not supported.

# OUTPUT

None on standard output (except for **--help** and **--version**). Diagnostics go to standard error. Standard input is not read.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | The full time elapsed (also for 0 seconds), or help/version printed. |
| 1 | Missing operand, invalid interval, unknown option, or the wait itself failed. |
| 128+N | (reported by the shell) killed by signal N, for example 143 for SIGTERM. |

# ENVIRONMENT

No environment variable is consulted.

# EXAMPLES

Wait half a second (measured with /usr/bin/time: 0.50 s):

    sleep 0.5

Sum of operands:

    sleep 1m 30s         # 90 seconds
    sleep 0.2 0.3        # 0.5 seconds

Pause between retries:

    until ping -c1 -W1 server >/dev/null 2>&1; do sleep 5; done

Run a command later, in the background:

    ( sleep 3600; echo "hour is over" ) &

Wait forever (until killed), for example as a container's main process:

    sleep infinity

Bound a sleep with timeout (exit status 124):

    timeout 1 sleep 10; echo $?

Poll and cleanup on signal:

    trap 'echo stopped; exit' TERM INT
    while :; do sleep 1 & wait $!; done

(Plain `sleep 60` in a shell with a trap only runs the trap after sleep returns; start sleep in the background and `wait` for it so the trap runs at once.)

# DIAGNOSTICS

sleep: missing operand
: No time was given. Status 1.

sleep: invalid time interval '1x'
: The text is not NUMBER[smhd]. Check suffix case, spaces (`sleep 5 m` is two operands, `m` being invalid), and that the number is not negative. Status 1, and nothing is slept even if earlier operands were fine.

sleep: invalid option -- 'x' / sleep: unrecognized option '--foo'
: Only **--help** and **--version** exist. Status 1.

# TROUBLESHOOTING

"sleep 1.5 does not work on my system."
: Some other systems' sleep accept only integers. This one accepts fractions, exponents and hex floats.

"sleep returns immediately."
: Check the value: `sleep 0`, `sleep 1e-9`, or a variable that expanded to empty... an empty operand is an error, not a zero. Use `sleep "${delay:?}"` to catch that case.

"The shell prompt does not return after Ctrl-C."
: sleep ends on SIGINT; if your script ignores it and continues the loop, check `trap` handlers.

"Delay is longer than expected after suspend."
: The awake clock does not run while the machine is suspended, so the delay stretches over suspend time.

# SECURITY CONSIDERATIONS

`sleep infinity` never ends; do not use it as a "wait" that needs a time limit. A value from untrusted input (`sleep "$user_value"`) can hold a process for a long time; validate it first.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/sleep --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "sleep invocation" (`info '(coreutils) sleep invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/sleep-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), sleep, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/sleep.html. Behaviour was also checked by differential tests against the GNU binary (`sh test/test_sleep.sh`). Where POSIX and GNU differ, the text below says which one we follow.

See docs/compatibility/sleep.md for details.

# LIMITATIONS

- POSIX allows exit status 0 on SIGALRM; no special SIGALRM handling here (the default action terminates the process).
- Number parsing uses the C locale only (GNU also tries the current locale's decimal point).
- A total that overflows a 96-bit nanosecond count is treated as `inf`.
- --help text is shorter than GNU's.

# SEE ALSO

timeout(1), date(1), true(1), usleep(3), docs/compatibility/sleep.md

# VERSION

This manual describes util-core 0.6.3.
