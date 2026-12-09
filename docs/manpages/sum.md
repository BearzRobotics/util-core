# NAME

sum - print BSD or System V checksums and block counts

# SYNOPSIS

    sum [-r] [-s] [FILE]...
    sum --help | --version

# DESCRIPTION

Print BSD or System V checksums and block counts.

# OPTIONS

-r
: BSD algorithm (default); 1024-byte blocks; `%05d %5d`.

-s, --sysv
: System V algorithm; 512-byte blocks; `%d %d`.

--help, --version
: Print help or version and exit.

--json
: Print one JSON object per file: `path` (the operand; null for standard input), `algorithm` (`"bsd"` or `"sysv"`, chosen by `-r` / `-s`), `checksum` and `blocks` as numbers. A file that cannot be read gets a diagnostic on standard error and no object. `path_bytes` (the name in hex) follows when the name is not valid UTF-8. Not in GNU sum.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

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

Reference: GNU coreutils 9.7 (`/usr/bin/sum --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "sum invocation" (`info '(coreutils) sum invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/sum-invocation.html). POSIX does not specify this utility. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_sum.sh`).

See docs/compatibility/sum.md for details.

# LIMITATIONS

- None known.

# SEE ALSO

docs/compatibility/sum.md, docs/architecture.md

# VERSION

This manual describes util-core 0.5.0.

