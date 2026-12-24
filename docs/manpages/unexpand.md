# NAME

unexpand - convert spaces to tabs (retab, entab, compress indentation)

# SYNOPSIS

    unexpand [-a | --first-only] [-t TABLIST] [FILE]...
    unexpand --json-in [OPTION]... < RECORDS
    unexpand --help | --version

# DESCRIPTION

unexpand copies its input, replacing runs of spaces (and tabs) that end on a tab stop with TAB characters. By default only the leading blanks of each line are converted, which turns space-indented code back into tab-indented code. Tab stops are every 8 columns unless -t changes them. It is the opposite of expand(1), though the two do not round-trip when the original text had tabs in other places.

A run of blanks is replaced only when it ends exactly on a tab stop and is at least two columns wide: a single space in front of a stop stays a space (`abcdefg b` is unchanged, `abcdef  b` becomes `abcdef<TAB>b`). A TAB in the input counts as the blanks it stands for.

# CONVENTIONS

Columns start at 0; every byte is one column, backspace moves back one. TABLIST is as for expand(1). FILE `-` is standard input. `--` ends options.

```text
 input    8 spaces  a  8 spaces  b
 default  <TAB>     a  8 spaces  b       (leading blanks only)
 -a       <TAB>     a  <TAB><sp> b       (blanks after a at stops too)
```

# OPTIONS

-a, --all
: Convert all blank runs, not only leading ones.

--first-only
: Convert only leading blanks; overrides -a and the implied -a of -t.

-t, --tabs=N | LIST
: Tab stops as for expand (a number, or a list, with the GNU `/N` and `+N` extensions); implies -a. Explicit list entries do not repeat. If -t is given more than once the last wins. Errors: `unexpand: tab size cannot be 0`, `tab size contains invalid character(s): 'x'`.

--help, --version
: Print help or version and exit.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

Option interactions and precedence

```text
 -a            all blanks
 -t LIST       implies -a
 --first-only  wins over both -a and the -a implied by -t
```

So `unexpand -t 4` converts everywhere on the line using stops of 4, but `unexpand --first-only -t 4` converts only the indentation, with stops of 4.

# OPERANDS

FILE
: Files to convert; none or `-` is standard input.

# INPUT

Any bytes; line ends reset the column. Blanks are space and TAB. Without -a the conversion stops at the first non-blank of a line. A backspace moves the column back and prevents the previous blanks from being merged.

# OUTPUT

Standard output
: The converted text.

Standard error
: Diagnostics prefixed `unexpand: `.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | All files processed. |
| 1 | A file could not be read, invalid tab list, or invalid usage. |

# ENVIRONMENT

None. Locale variables are ignored.

# EXAMPLES

Convert indentation only (default):

    $ printf '        a        b\n' | unexpand | cat -A
    ^Ia        b$

Convert all runs of spaces to tabs:

    $ printf '        a        b\n' | unexpand -a | cat -A
    ^Ia^I b$

Stops every 4 columns (implies -a), and only for leading blanks:

    $ printf '        a        b\n' | unexpand -t 4 | cat -A
    ^I^Ia^I^I b$
    $ printf '        a        b\n' | unexpand --first-only -t 4 | cat -A
    ^I^Ia        b$

A single space or a run that does not reach a stop is left alone:

    $ printf 'a b\n  x\n' | unexpand -a
    a b
      x

Round trip (when the input has only leading tabs):

    expand -i file | unexpand > file.same

# DIAGNOSTICS

unexpand: tab size cannot be 0 / tab size contains invalid character(s): 'x'
: Invalid `-t`; use positive integers separated by commas or blanks.

unexpand: FILE: No such file or directory
: Missing file; status 1, others done.

# TROUBLESHOOTING

Nothing was converted
: The spaces do not end on a tab stop, or only one column is available; check the stop width (-t) of the original indentation.

Tabs appear in the middle of text I did not want changed
: Do not use `-a` or `-t`; or add `--first-only`.

# SEE ALSO

expand(1), pr(1) (`-i`), fold(1), docs/compatibility/unexpand.md, docs/architecture.md

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/unexpand --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-06: the GNU manual node "unexpand invocation" (`info '(coreutils) unexpand invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/unexpand-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), unexpand, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/unexpand.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_unexpand.sh`).

See docs/compatibility/unexpand.md for details.

# LIMITATIONS

- Columns count bytes (C locale).
- `--first-only` is a GNU extension; POSIX specifies `-a` and `-t`.

# VERSION

This manual describes util-core 0.7.0.
