# NAME

nohup - run a command immune to hangups, with output to a non-tty

# SYNOPSIS

    nohup COMMAND [ARG]...
    nohup --help
    nohup --version

# DESCRIPTION

**nohup** runs COMMAND so that it keeps running after you log out, close the terminal, or lose an ssh connection. When a terminal goes away the kernel sends SIGHUP ("hangup") to the processes attached to it, which normally kills them. **nohup** sets SIGHUP to be ignored and then replaces itself with COMMAND, so COMMAND inherits the ignore setting. It also takes care of the three standard streams, because a program that keeps writing to a vanished terminal would fail:

| Stream | If it is a terminal | If it is not a terminal |
|---|---|---|
| standard input | replaced by an unreadable descriptor (reads fail), message "ignoring input" | left alone |
| standard output | redirected by appending to `nohup.out` in the current directory, or `$HOME/nohup.out` if that cannot be opened (file created with mode 0600) | left alone |
| standard error | redirected to wherever standard output now goes | left alone |

```text
                 +--> stdin is tty?  --> /dev/null-like (write-only) fd
 nohup COMMAND --+--> stdout is tty? --> append ./nohup.out (else ~/nohup.out)
                 +--> stderr is tty? --> dup of stdout
                 +--> SIGHUP = ignore
                 `--> exec COMMAND ARG...   (same PID)
```

**nohup** does not put COMMAND in the background and does not detach it from the terminal or the session; add `&` yourself: `nohup long-job &`. Use `setsid` or a terminal multiplexer if you need a new session. SIGHUP is the only signal affected; SIGINT and SIGTERM still work. Programs that explicitly reset SIGHUP to its default or that install their own handler can still react to it.

# OPTIONS

--help
: Print usage to standard output and exit 0.

--version
: Print version and exit 0.

--
: End of options. COMMAND may then start with a dash.

No other options exist. Option parsing stops at the first word that is not an option, so everything after COMMAND is passed to it. Long options may be abbreviated (`--he`).

# OPERANDS

COMMAND [ARG]...
: Required. Looked up in PATH unless it contains a `/`. Only programs can be run, not shell built-ins or functions: use `nohup sh -c '...'`.

# OUTPUT

When it redirects a stream, **nohup** announces it on standard error before running COMMAND (and only on that occasion). Messages:

* `nohup: ignoring input` (only stdin is a terminal and neither of the others is)
* `nohup: ignoring input and appending output to 'nohup.out'`
* `nohup: appending output to 'nohup.out'`
* `nohup: ignoring input and redirecting stderr to stdout`
* `nohup: redirecting stderr to stdout`

The name shown is `$HOME/nohup.out` (as a full path) when the fallback was used. If neither location can be opened, nothing runs. Output from the COMMAND itself goes to the redirected streams. The notices are written before standard error is redirected, so they appear on the terminal.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 125 | **nohup** failed: missing operand, invalid option, cannot open nohup.out (in both places) or /dev/null, unsupported platform. With the environment variable POSIXLY_CORRECT set these are 127, as in GNU. |
| 126 | COMMAND was found but cannot be executed. |
| 127 | COMMAND was not found. |
| other | The exit status of COMMAND. |
| 0 | `--help` / `--version`. |

# ENVIRONMENT

PATH
: Used to find COMMAND.

HOME
: Where the fallback `nohup.out` is created when `./nohup.out` cannot be opened.

# FILES

nohup.out
: Created in the current directory (or in `$HOME`) with permissions 0600 (a restrictive umask of 0177 is set while creating it, then restored) and always opened for appending, so earlier output is kept and several runs can share it. It is not rotated or removed.

# EXAMPLES

Run a job that survives logout, in the background, with output to a file you choose (no nohup.out is made because stdout is not a terminal):

    nohup ./long-job.sh > job.log 2>&1 &

Let nohup choose the file, then follow it:

    nohup make -j8 &
    tail -f nohup.out

A program that takes a long time to start working, with its input from a file:

    nohup sort -S 1G big.txt -o sorted.txt < /dev/null &

Check what happened (interactive terminal; messages come from nohup):

    $ nohup echo hello
    nohup: ignoring input and appending output to 'nohup.out'
    $ cat nohup.out
    hello

SIGHUP is ignored in the child:

    nohup sh -c 'kill -HUP $$; echo survived'      # prints survived

Exit status of the command is returned:

    nohup sh -c 'exit 3'; echo $?                  # 3

# DIAGNOSTICS

nohup: missing operand
: No COMMAND. Status 125.

nohup: failed to run command 'nonexist': No such file or directory
: COMMAND is not in PATH. Status 127. For a command that is not executable: `... Permission denied`, status 126.

nohup: failed to open 'nohup.out': Permission denied
nohup: failed to open '/home/me/nohup.out': ...
: Neither the current directory nor `$HOME` is writable. Redirect output yourself (`nohup cmd > /tmp/out 2>&1 &`) or change directory. Status 125; COMMAND is not run.

nohup: failed to render standard input unusable
: /dev/null could not be opened. Status 125.

nohup: not supported on this platform
: The system has no SIGHUP/job control (for example Windows). Status 125.

nohup: invalid option -- 'x'
: Only --help and --version. Use `--` if COMMAND starts with a dash. Status 125.

# TROUBLESHOOTING

"The job died when I logged out anyway."
: SIGHUP is ignored but something else may have killed it: systemd may kill the session's processes at logout (`loginctl enable-linger USER` or run under `systemd-run --user`), the program may reset SIGHUP, or it may have read from the closed terminal. Redirect stdin from /dev/null or a file.

"Where did the output go?"
: If standard output was a terminal: `nohup.out` in the directory you were in, or in `$HOME`. Redirect explicitly to control it.

"nohup.out grows forever."
: It is append-only. Remove or truncate it by hand when the job is finished.

"I see 'ignoring input' and my program wanted keyboard input."
: Input from a terminal cannot be used after the hangup. Supply a file or pipe: `nohup prog < answers.txt`.

# SECURITY CONSIDERATIONS

`nohup.out` is created mode 0600 so other users cannot read the output, but an existing file keeps its permissions. When the output contains secrets prefer an explicit redirect to a file in a protected directory. Running in a shared writable directory such as /tmp with the default nohup.out is unsafe because the file may be a symlink created by someone else.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/nohup --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "nohup invocation" (`info '(coreutils) nohup invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/nohup-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), nohup, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/nohup.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_nohup.sh`).

See docs/compatibility/nohup.md for details.

# LIMITATIONS

- `--help` omits the "GNU coreutils online help" footer.

# SEE ALSO

nice(1), timeout(1), env(1), setsid(1), disown(1), signal(7), docs/compatibility/nohup.md

# VERSION

This manual describes util-core 0.6.3.
