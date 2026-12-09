# NAME

wc - print newline, word, and byte counts for each file

# SYNOPSIS

    wc [OPTION]... [FILE]...
    wc --help | --version

# DESCRIPTION

Count lines, words and bytes (default) of each FILE, or of standard input, and print a total line when more than one input is given. Words are separated by ASCII whitespace.

# OPTIONS

-l, --lines
: Newline count.

-w, --words
: Word count.

-m, --chars
: UTF-8 code-point count (bytes that are not continuation bytes), independent of locale.

-c, --bytes
: Byte count.

-L, --max-line-length
: Longest line: tabs advance to multiples of 8; printable ASCII has width 1, all other bytes width 0 (C-locale behaviour).

--files0-from=F
: Count the files named by the NUL-terminated names in F (`-`: standard input). No file operands may be given. A list in a regular file of up to 10 MiB is read first, so the columns are sized to fit; otherwise each name is counted as it arrives and the columns are not padded.

--total=WHEN
: When to print the line of totals: `auto` (more than one input, the default), `always`, `only` (just the totals, unlabelled) or `never`.

--debug
: Accepted; prints nothing (GNU names the processor instructions it counts with).

--json
: Print one JSON object per input and, with more than one input, a last object with `total: true`; only the selected counts are present. `file` is the operand and `path` the file it names (null for standard input and the total), with `path_bytes` when that is not valid UTF-8. Not in GNU wc.

--json-in
: Take the files from JSON records on standard input, one array or one object per line, as `ls --json` and `find -json` write them: each file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands. Nothing is read as JSON without this option. Not in GNU wc. It cannot be combined with `--files0-from`.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | A file could not be read, an option was invalid, or writing failed. |


# STANDARD STREAMS

Normal output goes to standard output; diagnostics go to standard error prefixed with the command name.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/wc --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "wc invocation" (`info '(coreutils) wc invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/wc-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), wc, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/wc.html. Behaviour was also checked by differential tests against the GNU binary (`sh test/test_wc.sh`). Where POSIX and GNU differ, the text below says which one we follow.

See docs/compatibility/wc.md for details.

# LIMITATIONS

- Column width follows GNU's rule (sum of st_size of regular-file inputs; width at least 7 if any input is not a regular file; unopenable inputs ignored), checked against GNU wc 9.7 for files, stdin redirected from a file, pipes and /dev/null. POSIX leaves the width unspecified.
- Locale-specific multibyte widths (e.g. East Asian wide characters) are not handled.

# SEE ALSO

docs/compatibility/wc.md, docs/architecture.md

# VERSION

This manual describes util-core 0.5.0.

