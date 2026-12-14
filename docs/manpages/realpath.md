# NAME

realpath - print the resolved absolute file name

# SYNOPSIS

    realpath [OPTION]... FILE...
    realpath --help | --version

# DESCRIPTION

Print the resolved absolute file name.

# OPTIONS

-E, --canonicalize
: All but the last component must exist, the default.

-e, -m
: All components must exist / none need to.

-s, --strip, --no-symlinks
: Do not expand symbolic links (existence and loops are still diagnosed as GNU does). Of -s, -L and -P the last one given counts.

-L, -P
: Resolve `..` before symbolic links / as encountered (default).

-q
: Quiet.

-z
: NUL-terminated.

--relative-to=DIR, --relative-base=DIR
: Relative output; a relative-to directory outside the relative-base disables it.

--help, --version
: Print help or version and exit.

--json
: Print one JSON object per operand that resolved: `path` (the operand) and `resolved` (the absolute name). With `--relative-to` or `--relative-base` a `relative` member holds what the text form would print (the resolved name itself when it is not below the base). An operand that fails prints no object, only the usual diagnostic and exit status 1. `path_bytes`, `resolved_bytes` and `relative_bytes` carry a name that is not valid UTF-8, in hex. `-z` cannot be combined with `--json`. Not in GNU realpath.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

# OPTION REFERENCE

Every option as `realpath --help` lists it, with its long names. Descriptions follow the built-in help.

-E, --canonicalize
: all but the last component must exist (default)

-e, --canonicalize-existing
: all components of the path must exist

-m, --canonicalize-missing
: no path components need exist or be a directory

-L, --logical
: resolve '..' components before symlinks

-P, --physical
: resolve symlinks as encountered (default)

-q, --quiet
: suppress most error messages

--relative-to=DIR
: print the resolved path relative to DIR

--relative-base=DIR
: print absolute paths unless paths below DIR

-s, --strip, --no-symlinks
: don't expand symlinks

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

Reference: GNU coreutils 9.7 (`/usr/bin/realpath --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "realpath invocation" (`info '(coreutils) realpath invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/realpath-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), realpath, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/realpath.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_realpath.sh`).

See docs/compatibility/realpath.md for details.

# LIMITATIONS

None known.

# SEE ALSO

docs/compatibility/realpath.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.1.

