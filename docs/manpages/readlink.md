# NAME

readlink - print the value of a symbolic link or a canonical file name

# SYNOPSIS

    readlink [-fenmqsvz] FILE...
    readlink --help | --version

# DESCRIPTION

Print the value of a symbolic link or a canonical file name.

# OPTIONS

-f, -e, -m
: Canonicalise: last component may be missing / all must exist / nothing needs to exist.

-n
: No trailing delimiter (ignored with several operands, with a warning).

-q, -s, -v
: Quiet (default) / verbose errors.

-z
: NUL-terminated output.

--help, --version
: Print help or version and exit.

--json
: Print one JSON object per operand that resolved: `{"path": operand, "target": link text}`, or with `-f`, `-e` or `-m` `{"path": operand, "resolved": canonical name}`. An operand that fails prints no object, only the usual diagnostic (with `-v`) and exit status 1. `path_bytes`, `target_bytes` and `resolved_bytes` carry a name that is not valid UTF-8, in hex. `-n` has no effect; `-z` cannot be combined with `--json`. Not in GNU readlink.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

# OPTION REFERENCE

Every option as `readlink --help` lists it, with its long names. Descriptions follow the built-in help.

-f, --canonicalize
: canonicalize by following every symlink in every component of the given name recursively; all but the last component must exist

-e, --canonicalize-existing
: canonicalize by following every symlink in every component of the given name recursively, all components must exist

-m, --canonicalize-missing
: canonicalize by following every symlink in every component of the given name recursively, without requirements on components existence

-n, --no-newline
: do not output the trailing delimiter

-q, --quiet, -s, --silent
: suppress most error messages (on by default)

-v, --verbose
: report error messages

-z, --zero
: end each output line with NUL, not newline

--json
: print one JSON object per name (not in GNU)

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

Reference: GNU coreutils 9.7 (`/usr/bin/readlink --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "readlink invocation" (`info '(coreutils) readlink invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/readlink-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), readlink, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/readlink.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_readlink.sh`).

See docs/compatibility/readlink.md for details.

# LIMITATIONS

- None known.

# SEE ALSO

docs/compatibility/readlink.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.1.

