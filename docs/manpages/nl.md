# NAME

nl - number lines of files

# SYNOPSIS

    nl [OPTION]... [FILE]...
    nl --help | --version

# OPTIONS

-b, --body-numbering=STYLE
: Style for body lines: `a` all, `t` non-empty (default), `n` none. `pBRE` numbers the lines that match the basic regular expression BRE.

-h, --header-numbering=STYLE / -f, --footer-numbering=STYLE
: Same for headers and footers (default `n`).

-d, --section-delimiter=CC
: Section delimiter characters (default `\:`); one character is followed by `:`; empty disables sections.

-i, --line-increment=N
: Line number increment (default 1, may be negative).

-l, --join-blank-lines=N
: Number only every Nth of consecutive empty lines (with style `a`).

-n, --number-format=FMT
: `ln`, `rn` (default) or `rz`.

-p, --no-renumber
: Do not reset the number at each section.

-s, --number-separator=STRING
: Text between the number and the line (default TAB).

-v, --starting-line-number=N
: First number of each section (default 1).

-w, --number-width=N
: Width of the number field (default 6).

--help, --version
: Print help or version and exit.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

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

Reference: GNU coreutils 9.7 (`/usr/bin/nl --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "nl invocation" (`info '(coreutils) nl invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/nl-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), nl (an XSI-option utility in that edition), https://pubs.opengroup.org/onlinepubs/9799919799/utilities/nl.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_nl.sh`). Where POSIX and GNU differ, the text below says which one we follow.

See docs/compatibility/nl.md for details.

# LIMITATIONS

- Characters are bytes; no multibyte handling.
- `--help` text is shorter than GNU's; ASCII quotes in diagnostics.

# SEE ALSO

docs/compatibility/nl.md, docs/architecture.md

# VERSION

This manual describes util-core 0.5.0.

