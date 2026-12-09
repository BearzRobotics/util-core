# NAME

uniq - report or omit repeated lines

# SYNOPSIS

    uniq [OPTION]... [INPUT [OUTPUT]]
    uniq --help | --version

# OPTIONS

-c, --count
: Prefix each output line with its repeat count (width 7).

-d, --repeated
: Print only repeated lines, one per group.

-D, --all-repeated[=METHOD]
: Print all lines of repeated groups; METHOD is none, prepend or separate.

--group[=METHOD]
: Print all lines, delimiting groups: separate (default), prepend, append or both.

-u, --unique
: Print only lines that are not repeated.

-i, --ignore-case
: Ignore ASCII case when comparing.

-f, --skip-fields=N
: Skip N blank-delimited fields before comparing; `-N` is the traditional spelling.

-s, --skip-chars=N
: Skip N characters (bytes) after the skipped fields.

-w, --check-chars=N
: Compare at most N characters.

-z, --zero-terminated
: Lines end with NUL instead of newline.

--help, --version
: Print help or version and exit.

--json
: Print one JSON object per output group: `line` (the first line of the group; `line_bytes`, in hex, follows when it is not valid UTF-8) and `count` (a number). The groups are those `-d`, `-u`, `-i`, `-f`, `-s`, `-w` and `-z` select; `-D` selects, like `-d`, the groups of several lines (one object per group, not per line); `-c` has no effect; it cannot be combined with `--group`. The output file operand is allowed. Not in GNU uniq.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. At most 1 record are accepted. Nothing is read as JSON without this option. Not in GNU.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | Invalid usage, or a file error. |


# ENVIRONMENT

none

# STANDARD STREAMS

Normal output goes to standard output; diagnostics go to standard error prefixed with the command name.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/uniq --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "uniq invocation" (`info '(coreutils) uniq invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/uniq-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), uniq, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/uniq.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_uniq.sh`). Where POSIX and GNU differ, the text below says which one we follow.

See docs/compatibility/uniq.md for details.

# LIMITATIONS

- Comparison is bytewise (C locale); LC_COLLATE and multibyte characters are not used; -i folds ASCII only.
- The traditional `+N` option is not recognised (it is a file name, GNU's default).
- `--help` text is shorter than GNU's; ASCII quotes in diagnostics.

# SEE ALSO

docs/compatibility/uniq.md, docs/architecture.md

# VERSION

This manual describes util-core 0.5.0.

