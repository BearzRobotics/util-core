# NAME

dir - list directory contents in columns

# SYNOPSIS

    dir [OPTION]... [FILE]...
    dir --help | --version

# DESCRIPTION

List directory contents in columns.

# OPTIONS

(all ls options)
: Same as `ls`; `ls -C -b`: columns with C-style escapes.

--help, --version
: Print help or version and exit.

--json
: As for ls: one JSON array of the listed files. Not in GNU dir.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | Minor problems. |
| 2 | Serious trouble. |


# ENVIRONMENT

none (locale variables are ignored; behaviour is that of the C locale)

# STANDARD STREAMS

Results go to standard output; diagnostics go to standard error prefixed with the command name.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/dir --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "dir invocation" (`info '(coreutils) dir invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/dir-invocation.html). POSIX does not specify this utility. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_dir.sh`).

See docs/compatibility/dir.md for details.

# LIMITATIONS

- Same as `ls`.

# SEE ALSO

docs/compatibility/dir.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.0.

