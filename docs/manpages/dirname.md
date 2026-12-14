# NAME

dirname - strip the last component from file names (print the directory part)

# SYNOPSIS

    dirname [OPTION] NAME...
    dirname --help
    dirname --version

# DESCRIPTION

**dirname** prints each NAME with its final non-slash component and the slashes before it removed, leaving the containing directory. If NAME has no slash, the answer is `.` (the current directory). It is a string operation only: nothing is looked up on disk, the path need not exist, and symbolic links and `..` are left as written. It is the complement of basename(1).

Rules, applied in order:

1. Trailing slashes are ignored (`a/b/` is treated as `a/b`).
2. The last component is removed.
3. Slashes before the removed component are removed too (`a//b` gives `a`), except that a path whose directory part is just the root stays `/`.
4. If nothing remains, the result is `.` unless the name began with `/` (then `/`).

```text
 NAME            result    why
 /usr/bin/sort   /usr/bin  last component dropped
 /usr/bin/       /usr      trailing slash ignored first
 sort            .         no directory part
 /a              /         parent of a top-level name is the root
 ///             /         only slashes
 a/              .
 ../x            ..
 ""              .         empty name
```

# OPTIONS

-z, --zero
: End each output line with NUL instead of a newline, to cope with names that contain newlines. Combine with `xargs -0` or `read -d ''`.

--help
: Print usage to standard output and exit 0. Sole argument only.

--version
: Print version and exit 0. Sole argument only.

--
: End of options. Needed for names that start with `-`, for example `dirname -- -z/a`.

Only the options listed are recognised, and long options must be spelled in full (`--ze` is rejected; GNU accepts prefixes).

# OPERANDS

NAME
: One or more paths. Each is processed independently, in order, and produces one line. At least one is required. A lone `-` is a name, not stdin. Empty strings give `.`.

# OUTPUT

One path per NAME on standard output, terminated by newline or NUL (**-z**). Bytes are not interpreted or escaped.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | Missing operand, invalid option, or write failure. |

# ENVIRONMENT

No environment variable is consulted.

# EXAMPLES

    $ dirname /usr/bin/sort
    /usr/bin
    $ dirname sort
    .
    $ dirname a/b/c/ d/e
    a/b
    d

Run a command in the directory of a script:

    cd "$(dirname -- "$0")" || exit 1

Create the parent directory of a target file:

    mkdir -p -- "$(dirname -- "$target")"

NUL-terminated list of parent directories, unique:

    find . -name '*.log' -print0 | xargs -0 -n1 dirname -z | sort -zu

# DIAGNOSTICS

dirname: missing operand
: Give at least one name. Status 1.

dirname: invalid option -- 'x'
: Unknown option, including abbreviated long options (`dirname: invalid option -- '-ze'`). Use `-z` or `--zero`, or `--` before names that start with a dash. Status 1.

# TROUBLESHOOTING

"I got `.` where I expected the full current directory."
: dirname does not make paths absolute. Use `realpath` or `$(pwd)`: `dirname -- "$(realpath -- file)"`.

"The result is missing a trailing newline in $(...)."
: Command substitution strips trailing newlines, which also affects names ending in a newline. Use **-z** and a NUL-aware reader.

"dirname of a symlink gives the link's directory, not the target's."
: Correct, no file system access happens. Resolve first with `readlink -f`.

# DIFFERENCES FROM GNU

Only `-z` / `--zero` and the sole-argument `--help` / `--version` exist, as in GNU, but option abbreviations are not accepted.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/dirname --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "dirname invocation" (`info '(coreutils) dirname invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/dirname-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), dirname, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/dirname.html. Behaviour was also checked by differential tests against the GNU binary (`sh test/test_dirname.sh`). Where POSIX and GNU differ, the text below says which one we follow.

See docs/compatibility/dirname.md for details.

# LIMITATIONS

- Only / is a path separator, including on Windows.
- //, a POSIX-implementation-defined path, prints / .

# SEE ALSO

basename(1), realpath(1), readlink(1), docs/compatibility/dirname.md

# VERSION

This manual describes util-core 0.6.3.
