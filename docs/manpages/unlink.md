# NAME

unlink - remove a file by calling unlink(2)

# SYNOPSIS

    unlink FILE
    unlink --help | --version

# DESCRIPTION

Remove a file by calling unlink(2).

# OPTIONS



--help, --version
: Print help or version and exit.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. At most 1 record are accepted. Nothing is read as JSON without this option. Not in GNU. A `path` containing U+FFFD with no `path_bytes` is refused.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | An error occurred (or, for check-style modes, a check failed). |


# ENVIRONMENT

none (locale variables are ignored; behaviour is that of the C locale)

# STANDARD STREAMS

Results go to standard output; diagnostics go to standard error prefixed with the command name.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/unlink --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "unlink invocation" (`info '(coreutils) unlink invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/unlink-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), unlink, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/unlink.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_unlink.sh`).

See docs/compatibility/unlink.md for details.

# LIMITATIONS

- None known.

# SEE ALSO

docs/compatibility/unlink.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.0.

