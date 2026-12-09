# NAME

paste - merge lines of files

# SYNOPSIS

    paste [-sz] [-d LIST] [FILE]...
    paste --help | --version

# OPTIONS

-d, --delimiters=LIST
: Delimiters used circularly instead of TAB. Escapes: `\n`, `\t`, `\\`, `\0` (empty string).

-s, --serial
: Paste the lines of one file at a time.

-z, --zero-terminated
: Lines end with NUL instead of newline.

--help, --version
: Print help or version and exit.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | Invalid usage, a file could not be opened, or a write failed. |


# ENVIRONMENT

none

# STANDARD STREAMS

Normal output goes to standard output; diagnostics go to standard error prefixed with the command name.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/paste --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "paste invocation" (`info '(coreutils) paste invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/paste-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), paste, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/paste.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_paste.sh`). Where POSIX and GNU differ, the text below says which one we follow.

See docs/compatibility/paste.md for details.

# LIMITATIONS

- `--help` text is shorter than GNU's; ASCII quotes in diagnostics.
- Windows and macOS untested.

# SEE ALSO

docs/compatibility/paste.md, docs/architecture.md

# VERSION

This manual describes util-core 0.5.0.

