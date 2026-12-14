# NAME

false - do nothing, unsuccessfully (always exit with status 1)

# SYNOPSIS

    false [IGNORED]...
    false --help
    false --version

# DESCRIPTION

**false** does nothing and exits with status 1, which shell conditionals read as "failure". It is the counterpart of true(1). Typical uses are a loop or `if` condition that must never succeed, testing how a script reacts to a failing command (`set -e`, `||` chains, `pipefail`), and a login shell field for accounts that must not log in interactively.

All arguments are ignored, except that a sole **--help** or **--version** prints text first. The exit status stays 1 even then, as it does for the system `false` this was compared with. Most shells have a built-in `false`; this program runs when called by path or through programs that execute other programs (`env`, `xargs`, `find -exec`, `timeout`, `nice`).

# OPTIONS

--help
: Print a two-line usage text to standard output, then exit 1. Sole argument only.

--version
: Print version and licence text to standard output, then exit 1. Sole argument only.

Every other argument (`--`, `-x`, `--bogus`, file names) is ignored silently. Abbreviated options such as `--ver` are not recognised.

# OPERANDS

None are used or checked.

# OUTPUT

Standard output is empty unless **--help** or **--version** is the only argument. Standard input is never read.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 1 | Always: normal run, **--help**, **--version**, or an output write error after them. |

There is no status 0 path. A script must not use `false --help` to test whether the command exists, because it returns 1 even on success.

# ENVIRONMENT

No environment variable is consulted.

# EXAMPLES

Show that a failing command is seen by the shell:

    /usr/bin/false; echo $?          # prints 1

Make `||` run its right-hand side:

    false || echo "fallback ran"

Test an error-handling path in a script under `set -e`:

    sh -ec 'false; echo not reached'; echo "script exit: $?"

A loop whose condition never holds does not run its body:

    while /usr/bin/false; do echo never; done; echo done

# DIAGNOSTICS

false: write error: No space left on device
: Printing **--help** or **--version** failed (for example output redirected to /dev/full). The exit status is still 1, so the failure is not distinguishable by status.

# TROUBLESHOOTING

"false --help prints nothing."
: The shell's built-in `false` ran. Use `/usr/bin/false --help`; `type -a false` lists all candidates.

"A pipeline hides the failure."
: `false | cat; echo $?` prints 0 because the status of the last stage is reported. Use `set -o pipefail` (POSIX 2024 shells) or check PIPESTATUS in bash.

"Account with shell /usr/bin/false still runs commands."
: Some services run `su -s` or SSH with forced commands regardless of the shell. The shell field only affects login shells.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/false --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "false invocation" (`info '(coreutils) false invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/false-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), false, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/false.html. Behaviour was also checked by differential tests against the GNU binary (`sh test/test_false.sh`). Where POSIX and GNU differ, the text below says which one we follow.

See docs/compatibility/false.md for details.

# LIMITATIONS

- Exiting 1 for --help/--version matches the system `false` here; not checked against the GNU source.

# SEE ALSO

true(1), test(1), timeout(1), env(1), docs/compatibility/false.md

# VERSION

This manual describes util-core 0.6.3.
