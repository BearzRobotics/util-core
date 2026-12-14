# NAME

expand - convert tabs to spaces (detab, replace TAB characters, set tab stops)

# SYNOPSIS

    expand [-i] [-t TABLIST] [-N] [FILE]...
    expand --json-in [OPTION]... < RECORDS
    expand --help | --version

# DESCRIPTION

expand copies its input to standard output, replacing every TAB with the number of spaces that moves the text to the next tab stop. Tab stops are every 8 columns unless -t says otherwise. Use it to make text look the same in programs that do not render tabs, to prepare input for tools that count characters, or to normalise indentation before diffing. The reverse is unexpand(1).

Columns start at 0. Every byte is one column, except that a backspace moves back one column (not below 0) and that carriage return and other bytes are ordinary. Multibyte UTF-8 characters are several columns (C locale).

# CONVENTIONS

TABLIST is a comma- or blank-separated list of positive integers in strictly ascending order, or a single number. FILE `-` is standard input. `--` ends options. The obsolete `-N` (`expand -4`) is `-t N`.

```text
 column:  0       8       16      24            (default: every 8)
 input:   a<TAB>b<TAB>c
 output:  a       b       c
          ^ 7 spaces ^ 7 spaces
```

# OPTIONS

-i, --initial
: Convert only tabs before the first non-blank of each line (leading indentation). Tabs after text are left as they are.

-t, --tabs=N | LIST
: Tab stops every N columns (default 8), or a comma/blank separated list. A list gives explicit stops (columns 0-based; the list must ascend). After the last stop in a list, tabs are replaced by a single space (as there is no further stop), unless the last item is prefixed `/` (then stops repeat every N columns, as multiples of N) or `+` (then every N columns after the last stop); GNU extensions. If -t is given more than once the last one wins.

--help, --version
: Print help or version and exit.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

Option interactions and precedence

-i limits which tabs are converted; -t decides where stops are. They combine. A tab list given as `-t 2,6`: stops at 2 and 6, then single spaces. As `-t 2,/5`: stops at 2, then every 5 columns (5, 10, 15 ...). As `-t 2,+3`: stops at 2, 5, 8, 11 ...

# OPERANDS

FILE
: Files to convert; none or `-` is standard input. Missing files are reported and the others converted.

# INPUT

Any bytes. Lines are not special except that the column count restarts at 0 after each newline. A backspace decreases the column (so `ab<BS><TAB>c` aligns as if the text were 1 column wide there).

# OUTPUT

Standard output
: The converted text. Everything except tabs is copied unchanged.

Standard error
: Diagnostics prefixed `expand: `.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | All files processed. |
| 1 | A file could not be read, invalid tab list, or invalid usage. |

# ENVIRONMENT

None. Locale variables are ignored.

# EXAMPLES

Default 8-column stops (a leading tab is 8 spaces):

    $ printf 'a\tb\tc\n\tx\ty\n' | expand
    a       b       c
            x       y

Four-column stops:

    $ printf 'a\tb\tc\n' | expand -t 4
    a   b   c

Explicit stops, then single spaces, then repeated stops:

    $ printf 'a\tb\tc\td\n' | expand -t 2,6
    a b   c d
    $ printf 'a\tb\tc\td\n' | expand -t 2,/5
    a b  c    d
    $ printf 'a\tb\tc\td\n' | expand -t 2,+3
    a b  c  d

Only the indentation:

    $ printf '\ta\tb\n' | expand -i -t 4 | cat -A
        a^Ib$

Bytes, not characters (the two-byte é leaves 6 columns to the next stop):

    $ printf 'é\tx\n' | expand
    é      x

Normalise a source file in place, safely:

    expand -t 4 file.c > file.c.new && mv file.c.new file.c

# DIAGNOSTICS

expand: tab size cannot be 0
: A zero in -t. Use positive numbers.

expand: tab sizes must be ascending
: In a list such as `4,2`. Order the stops (`2,4`).

expand: tab size contains invalid character(s): 'x'
: The list contains something other than digits, commas, blanks and a leading `/` or `+`.

expand: FILE: No such file or directory
: Missing file; status 1, others done.

# TROUBLESHOOTING

Columns look wrong with accented or CJK text
: expand counts bytes. Convert with a Unicode-aware tool, or pass wider stops.

Tabs after text were not converted
: `-i` was given.

Only the first stop works as expected
: A list ends: after the last stop each tab becomes a single space. Add `/N` or `+N`, or give one number for regular stops.

# SEE ALSO

unexpand(1), fold(1), pr(1) (`-e`), cat(1) (`-T`), docs/compatibility/expand.md, docs/architecture.md

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/expand --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-06: the GNU manual node "expand invocation" (`info '(coreutils) expand invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/expand-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), expand, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/expand.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_expand.sh`).

See docs/compatibility/expand.md for details.

# LIMITATIONS

- Columns count bytes (C locale); multibyte and wide characters are not measured.
- `--help` text is GNU's, ASCII quotes in diagnostics.

# VERSION

This manual describes util-core 0.6.3.
