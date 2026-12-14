# NAME

mkfifo - make named pipes

# SYNOPSIS

    mkfifo [OPTION]... NAME...
    mkfifo --help | --version

# DESCRIPTION

Make named pipes.

# OPTIONS

-m, --mode=MODE
: Set the permissions (chmod syntax, relative to a=rw); applied after creation so the umask does not remove bits.

-Z, --context[=CTX]
: Accepted; with a CTX a warning says SELinux is unavailable.

--help, --version
: Print help or version and exit.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU. A `path` containing U+FFFD with no `path_bytes` is refused.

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

Reference: GNU coreutils 9.7 (`/usr/bin/mkfifo --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "mkfifo invocation" (`info '(coreutils) mkfifo invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/mkfifo-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), mkfifo, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/mkfifo.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_mkfifo.sh`).

See docs/compatibility/mkfifo.md for details.

# LIMITATIONS

- On Redox `mkfifo` fails with an error saying relibc's `mknodat()` creates only regular files.
- `--help` omits the "GNU coreutils online help" footer.

# SEE ALSO

docs/compatibility/mkfifo.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.1.

