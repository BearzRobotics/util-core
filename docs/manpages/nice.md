# NAME

nice - run a program with modified scheduling priority (niceness)

# SYNOPSIS

    nice [OPTION] [COMMAND [ARG]...]
    nice -n ADJUSTMENT COMMAND [ARG]...
    nice --help
    nice --version

# DESCRIPTION

**nice** starts COMMAND with its "niceness" changed. Niceness is the traditional Unix scheduling hint: a number from -20 (greediest, most favourable to the process) to 19 (most polite, least favourable). A positive adjustment makes COMMAND yield CPU time to other work, so a long build, backup, compression, or data crunch does not make the machine sluggish for interactive use. A negative adjustment raises priority and normally needs root (or CAP_SYS_NICE / an rlimit).

With no COMMAND, **nice** prints the current niceness and exits. This is the way to check what you inherited.

The niceness set is: current niceness + ADJUSTMENT, clamped to the range -20..19. COMMAND replaces **nice** in the same process (exec), so there is no extra process and the PID is that of the command. Children of COMMAND inherit the niceness. Niceness only matters when CPUs are contended, it does not limit I/O (use `ionice` on Linux for disk priority) and does not apply to real-time scheduling classes.

```text
  inherited niceness (say 0)
        |  + ADJUSTMENT (default 10; -n N, -N, --N)
        v
  clamp to -20 .. 19  --> setpriority(2)
        |                     |-- EPERM / EACCES: warn, run COMMAND anyway
        |                     `-- other error:    exit 125
        v
  exec COMMAND ARG...   (not found 127, not executable 126)
```

# OPTIONS

-n N, --adjustment=N
: Add N to the niceness. N is a signed decimal integer; `+5` and `-5` are accepted (`-n -5` lowers niceness, `-n 5` raises it). Values of any size are saturated (so `-n 100` ends at 19) while text that is not an integer (`x`, `1.5`, `++3`, empty) is rejected. Default when no option is given and a COMMAND is present: 10. If given more than once, the last wins.

-N, --N
: Obsolete forms, accepted only as the very first argument: `-5` means adjustment 5 and `--5` means adjustment -5 (a double dash and a number). Prefer **-n**. They are not recognised after other options.

--help
: Print usage to standard output and exit 0.

--version
: Print version and exit 0.

--
: End of options; the next word is COMMAND.

Option parsing stops at the first non-option word (POSIX style): `nice -n 5 make -j4` passes `-j4` to make. Long options can be abbreviated if unambiguous (`--adj=3`). **-n** can be attached (`-n5`) or separate.

# OPERANDS

COMMAND [ARG]...
: The program and its arguments. COMMAND is searched in PATH like a shell does unless it contains a `/`. Shell built-ins, aliases and functions are not available; use `nice sh -c '...'` for shell syntax. If COMMAND is a text file without a `#!` line, it is run with the shell, as `execvp` does.

# OUTPUT

With no COMMAND: the current niceness and a newline on standard output. Otherwise **nice** itself writes nothing on standard output; COMMAND's streams are inherited unchanged. Warnings and errors go to standard error.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 125 | **nice** itself failed: invalid option or adjustment, adjustment without COMMAND, cannot set niceness for a reason other than permission, or failure to print. |
| 126 | COMMAND was found but could not be run (permission denied, a directory, bad format). |
| 127 | COMMAND was not found. |
| other | The exit status of COMMAND (nice has already been replaced by it). |
| 0 | No COMMAND: niceness printed, or help/version. |

# ENVIRONMENT

PATH
: Used to find COMMAND when it has no slash (default `/bin:/usr/bin` if unset; an empty element means the current directory).

The rest of the environment is passed to COMMAND unchanged.

# EXAMPLES

Show the current niceness:

    $ nice
    0

Default adjustment of 10:

    $ nice nice
    10

Explicit values (the command here is nice itself, which prints the resulting niceness):

    $ nice -n 5 nice
    5
    $ nice -n 5 nice -n 3 nice
    8
    $ nice -5 nice            # obsolete form for -n 5
    5
    $ nice -n 100 nice        # saturates
    19

Typical real use:

    nice -n 19 tar czf backup.tgz /home/me/data
    nice make -j"$(nproc)"

Lowering niceness without privilege only warns and runs the command normally:

    $ nice -n -5 nice
    nice: cannot set niceness: Permission denied
    0

As root:

    sudo nice -n -10 important-job

Shell syntax needs a shell:

    nice -n 10 sh -c 'sort big.txt | uniq -c > counts.txt'

# DIAGNOSTICS

nice: cannot set niceness: Permission denied
: A negative adjustment (or going below an inherited niceness) needs privilege. This is only a warning; COMMAND still runs at the old niceness. Run as root, or have an administrator raise `RLIMIT_NICE` (limits.conf `nice`), or use a positive value. (Also warned for EACCES.)

nice: invalid adjustment 'x'
: The argument of **-n** is not an integer. Status 125.

nice: a command must be given with an adjustment
: `nice -n 5` alone. To read the niceness run plain `nice`. Status 125.

nice: option requires an argument -- 'n' / invalid option -- 'x'
: Usage errors. Note that options after COMMAND belong to COMMAND. Status 125.

nice: 'cmd': No such file or directory
: COMMAND not found in PATH. Status 127.

nice: '/etc/passwd': Permission denied
: COMMAND exists but is not executable. Status 126.

# TROUBLESHOOTING

"nice -n 5 fails with 'a command must be given'."
: An adjustment needs a COMMAND after it. To print the current niceness run plain `nice`.

"Niceness did not change anything."
: Niceness only matters when the CPU is busy. Compare with `top` while another job runs. Kernels with autogroup scheduling group niceness per session, so within one terminal `nice` may have little effect against processes of other sessions.

"I need to lower niceness for a running process."
: nice only starts new commands; use renice(1) on the running process.

"The niceness is capped at 19."
: Yes; -20..19 is the whole range.

# DIFFERENCES FROM GNU

Behaviour and exit statuses follow GNU nice: adjustments are saturated, obsolete `-N`/`--N` forms are only recognised first, and failure to lower niceness is a warning. 

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/nice --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "nice invocation" (`info '(coreutils) nice invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/nice-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), nice, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/nice.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_nice.sh`).

See docs/compatibility/nice.md for details.

# LIMITATIONS

- `--help` omits the "GNU coreutils online help" footer.

# SEE ALSO

nohup(1), timeout(1), env(1), renice(1), ionice(1), setpriority(2), docs/compatibility/nice.md

# VERSION

This manual describes util-core 0.6.3.
