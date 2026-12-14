# NAME

nl - number lines of files (add line numbers, with logical pages and regular-expression selection)

# SYNOPSIS

    nl [OPTION]... [FILE]...
    nl --json-in [OPTION]... < RECORDS
    nl --help | --version

# DESCRIPTION

nl copies each FILE (or standard input) to standard output with a line number in front of the lines it selects. By default it numbers the non-empty lines (`-b t`), uses six columns right-aligned, then a TAB. Unlike `cat -n` it can number only lines that match a pattern, skip blanks, count in steps, restart at each logical page and format the number.

A "logical page" is made of up to three sections, header, body and footer, introduced by special delimiter lines in the input. Without such lines the whole input is one body. Several FILE operands are read as one continuous input: the numbering carries on from file to file.

# CONVENTIONS

STYLE is one of `a` (all lines), `t` (non-empty lines), `n` (no lines) or `pBRE` (lines that match the basic regular expression BRE, for example `-b p'^foo'`). FMT is `ln` (left-justified), `rn` (right-justified, default) or `rz` (right-justified with leading zeros). Section delimiter lines consist only of the delimiter repeated: with the default `\:`, `\:\:\:` starts a header, `\:\:` a body and `\:` a footer. A matching delimiter line is printed as an empty line and is not numbered.

```text
 \:\:\:   header section   (-h style, default n)
 \:\:     body section     (-b style, default t)
 \:       footer section   (-f style, default n)
 numbering restarts at -v on each new section unless -p is given
```

# OPTIONS

-b, --body-numbering=STYLE
: Style for body lines: `a` all, `t` non-empty (default), `n` none. `pBRE` numbers the lines that match the basic regular expression BRE. An unknown style: `nl: invalid body numbering style: 'q'`. A bad expression: `nl: Invalid regular expression`.

-h, --header-numbering=STYLE / -f, --footer-numbering=STYLE
: Same for headers and footers (default `n`, so they are not numbered).

-d, --section-delimiter=CC
: Section delimiter characters (default `\:`); one character is followed by `:`; empty disables sections. Two characters replace both; with an empty argument, lines like `\:` are ordinary text.

-i, --line-increment=N
: Line number increment (default 1, may be negative). `-i 0` repeats the same number.

-l, --join-blank-lines=N
: Number only every Nth of consecutive empty lines (with style `a`); the others in the run are printed without a number. With `-l 2` a run of three blank lines gets the number on the second.

-n, --number-format=FMT
: `ln`, `rn` (default) or `rz`. Unknown: `nl: invalid line numbering format: 'xx'`.

-p, --no-renumber
: Do not reset the number at each section.

-s, --number-separator=STRING
: Text between the number and the line (default TAB). Unnumbered lines get the same amount of spaces instead (width plus the length of STRING), so text stays aligned.

-v, --starting-line-number=N
: First number of each section (default 1). May be negative.

-w, --number-width=N
: Width of the number field (default 6). 0 is an error (`nl: invalid line number field width: '0': Numerical result out of range`). A number wider than N is not truncated.

--help, --version
: Print help or version and exit.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

Option interactions and precedence

-h, -b and -f are independent; each applies to its section. `-p` keeps counting across sections; without it every section (including a second body) starts again at `-v`. -l only matters with style `a` (or a pattern that matches blank lines). The last of a repeated option wins.

# OPERANDS

FILE
: Files to read as one stream; `-` is standard input; none means standard input. A missing file is reported and the others are still numbered.

# INPUT

Lines end at newline; a last line without one is numbered and printed without one. Characters are bytes. Regular expressions are POSIX basic expressions on bytes.

# OUTPUT

Standard output
: Each line as `NUMBER SEPARATOR TEXT`, or blanks plus TEXT for lines that are not numbered. Delimiter lines are written as empty lines.

Standard error
: Diagnostics prefixed `nl: `.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | Invalid usage, an invalid regular expression or number, or a file error. |

# ENVIRONMENT

None. Locale variables are ignored.

# EXAMPLES

Default (non-empty lines only; the blank lines keep their blanks):

    $ nl a.txt
         1	one
         2	two
           
           
         3	three	x

Number all lines, in zero-padded three digits with a dot separator, starting at 10, step 5:

    $ nl -ba -w3 -s': ' -nrz -v10 -i5 a.txt
    010: one
    015: two
    020: 
    025: 
    030: three	x

(The blank lines are numbered because of `-ba`.)

Number only lines that start with `foo`:

    $ printf 'x\nfoo\nbar\nfoo2\n' | nl -bp'^foo'
           x
         1	foo
           bar
         2	foo2

Logical pages (`sec.txt` has `\:\:\:` header, `\:\:` body, `\:` footer markers); number everything and keep counting:

    nl -p -ha -ba -fa sec.txt

Number every second blank line:

    nl -ba -l 2 file

Left-justified number, narrow, custom separator:

    $ nl -nln -w4 b.txt
    1   	alpha
    2   	beta

Many files continue the count:

    nl part1.txt part2.txt

# DIAGNOSTICS

nl: FILE: No such file or directory
: Missing or unreadable file; status 1.

nl: invalid body numbering style: 'q' (also header and footer)
: Use a, t, n or pBRE.

nl: invalid line numbering format: 'xx'
: Use ln, rn or rz.

nl: invalid line number field width: '0': Numerical result out of range
: -w needs a positive number.

nl: invalid starting line number: 'N' (and line increment, join blank lines)
: Not a number, or out of range (more than 64 bits).

nl: Invalid regular expression
: The pattern after `p` is not a valid basic regular expression (`nl -bp'['`).

# TROUBLESHOOTING

Blank lines are not numbered
: The default is `-b t`. Use `-b a`.

Numbers restart in the middle of the file
: The input contains a `\:` delimiter line. Use `-p`, or `-d ''` (empty) to disable section handling.

Columns are misaligned with my separator
: Unnumbered lines are padded to the same width as numbered ones; with a TAB separator the tab stops can differ. Use a fixed `-s` string.

nl numbers lines of a binary file oddly
: Lines are split at every newline byte; nl is not UTF-8 aware.

# SEE ALSO

cat(1) (`-n`, `-b`), pr(1) (`-n`), wc(1), awk(1), docs/compatibility/nl.md, docs/architecture.md

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/nl --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "nl invocation" (`info '(coreutils) nl invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/nl-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), nl (an XSI-option utility in that edition), https://pubs.opengroup.org/onlinepubs/9799919799/utilities/nl.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_nl.sh`). Where POSIX and GNU differ, the text below says which one we follow.

See docs/compatibility/nl.md for details.

# LIMITATIONS

- Characters are bytes; no multibyte handling.
- `--help` text is shorter than GNU's; ASCII quotes in diagnostics.

# VERSION

This manual describes util-core 0.6.3.
