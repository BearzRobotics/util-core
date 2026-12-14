# NAME

truncate - shrink or extend the size of files

# SYNOPSIS

    truncate [-co] (-s SIZE | -r RFILE) FILE...
    truncate --help | --version

# DESCRIPTION

Shrink or extend the size of files.

# OPTIONS

-s, --size=SIZE
: New size; prefixes `+ - < > / %` and suffixes K, M, G, T, P, E, Z, Y, R, Q (1024) or KB, MB, ... (1000); a plain `b` is not a valid suffix.

-r, --reference=RFILE
: Use RFILE's size (alone), or as the base of a relative SIZE.

-c
: Do not create files.

-o
: SIZE counts I/O blocks.

--help, --version
: Print help or version and exit.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU. A `path` containing U+FFFD with no `path_bytes` is refused.

# OPTION REFERENCE

Every option as `truncate --help` lists it, with its long names. Descriptions follow the built-in help.

-c, --no-create
: do not create any files

-o, --io-blocks
: treat SIZE as number of IO blocks instead of bytes

-r, --reference=RFILE
: base size on RFILE

-s, --size=SIZE
: set or adjust the file size by SIZE bytes

--help
: display this help and exit

--version
: output version information and exit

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

Reference: GNU coreutils 9.7 (`/usr/bin/truncate --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "truncate invocation" (`info '(coreutils) truncate invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/truncate-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), truncate, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/truncate.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_truncate.sh`).

See docs/compatibility/truncate.md for details.

# LIMITATIONS

- None known.

# SEE ALSO

docs/compatibility/truncate.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.0.

