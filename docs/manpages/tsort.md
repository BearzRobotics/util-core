# NAME

tsort - topological sort

# SYNOPSIS

    tsort [-w] [FILE]
    tsort --help | --version

# OPTIONS

-w
: Exit status is the number of cycles found (at most 125). POSIX.1-2024; GNU 9.7 lacks it, so there is no GNU reference output for it.

--help, --version
: Print help or version and exit.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. At most 1 record are accepted. Nothing is read as JSON without this option. Not in GNU.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | Invalid usage, unreadable input, or (comm, tsort) disorder / cycle found. |


# ENVIRONMENT

none

# STANDARD STREAMS

Normal output goes to standard output; diagnostics go to standard error prefixed with the command name.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/tsort --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-06: the GNU manual node "tsort invocation" (`info '(coreutils) tsort invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/tsort-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), tsort, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/tsort.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_tsort.sh`).

See docs/compatibility/tsort.md for details.

# LIMITATIONS

- Which cycle GNU reports, and where it starts, follows GNU's internal tree walk. This implementation models it and matches on most small graphs and always on acyclic input, but identical diagnostics for every cyclic graph are not guaranteed.
- An odd number of tokens is rejected as in GNU.

# SEE ALSO

docs/compatibility/tsort.md, docs/architecture.md

# VERSION

This manual describes util-core 0.5.0.

