# NAME

true - do nothing, successfully (always exit with status 0)

# SYNOPSIS

    true [IGNORED]...
    true --help
    true --version

# DESCRIPTION

**true** does nothing and exits with status 0, which shell conditionals read as "success". It exists so scripts have a command that always succeeds: an infinite loop condition (`while true`), a placeholder body for an `if` or function, or the success side of `command || true` when a failure must be tolerated.

Every argument is ignored, including arguments that look like options. The only exceptions are a **--help** or **--version** that is the one and only argument. Most shells have a built-in `true`; the program documented here is what runs when you call it by path (`/usr/bin/true`), through `env`, `xargs`, `find -exec`, `timeout`, `nohup` or `nice`, which cannot run shell built-ins.

# OPTIONS

--help
: Print a two-line usage text to standard output and exit 0. Recognised only when it is the sole argument; `true --help x` prints nothing.

--version
: Print version and licence information to standard output and exit 0. Sole argument only.

Any other argument, including `--`, `-x`, `--bogus` and files that do not exist, is accepted silently and has no effect. There are no abbreviations: `true --ver` does nothing.

# OPERANDS

None are used. They are neither opened, read nor validated.

# OUTPUT

Standard output is empty except for **--help** and **--version**. Nothing is ever written to standard input and nothing is read from it. Standard error is used only for the write-error diagnostic below.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Always, including after **--help** and **--version**. |
| 1 | Only if **--help** or **--version** output cannot be written, for example `true --help >/dev/full`. |

# ENVIRONMENT

No environment variable is consulted.

# EXAMPLES

Loop forever until interrupted (the built-in is normally used here, this form works wherever only programs are allowed):

    while /usr/bin/true; do date; sleep 60; done

Ignore the failure of one command in a script that runs with `set -e`:

    grep -q needle haystack.txt || true

Use as a harmless command for `find`, to test a tree without side effects:

    find . -name '*.tmp' -exec true {} +; echo $?

Arguments are discarded, so this is also a no-op:

    true --no-such-option file1 file2; echo $?     # prints 0

# DIAGNOSTICS

true: write error: No space left on device
: **--help** or **--version** was asked for but standard output could not be written (here /dev/full). Exit status is 1. This is the only way for **true** to fail. Redirect to a writable file or drop the option.

# TROUBLESHOOTING

"true --help prints nothing."
: Your shell is running its built-in `true`, which ignores **--help**. Run it by path: `/usr/bin/true --help`, or `command -p true --help` where available. Use `type true` to see which one is used.

"My script treats true as failure."
: A shell variable or alias named `true` may be shadowing it, or a different `true` is earlier in PATH. Check with `type -a true`.

"true --version exits 0 but false --version exits 1."
: Intentional; see false(1). Each command returns its own status after printing.

# DIFFERENCES FROM GNU

Help text is shorter than GNU's. Like GNU, only a sole **--help** or **--version** is special and the abbreviations `--hel` and `--vers` are not accepted.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/true --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "true invocation" (`info '(coreutils) true invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/true-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), true, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/true.html. Behaviour was also checked by differential tests against the GNU binary (`sh test/test_true.sh`). Where POSIX and GNU differ, the text below says which one we follow.

See docs/compatibility/true.md for details.

# LIMITATIONS

- --help text is abbreviated compared with GNU's.
- Argument-ignoring and sole-argument rules follow GNU true.c from memory; not verified against the source.

# SEE ALSO

false(1), yes(1), test(1), env(1), timeout(1), docs/compatibility/true.md

# VERSION

This manual describes util-core 0.6.3.
