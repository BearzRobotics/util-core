# NAME

wc - print newline, word, and byte counts for each file (count lines, words, characters, bytes, longest line)

# SYNOPSIS

    wc [OPTION]... [FILE]...
    wc [OPTION]... --files0-from=F
    wc --json-in [OPTION]... < RECORDS
    wc --help | --version

# DESCRIPTION

Count lines, words and bytes (default) of each FILE, or of standard input, and print a total line when more than one input is given. Words are separated by ASCII whitespace (and, in a UTF-8 locale, by Unicode spaces; see below).

One line is printed per input: the selected counts in the fixed order lines, words, characters, bytes, longest line, then the file name. The order does not depend on the order of the options. The counts are right-aligned in columns whose width is the same for all lines.

# CONVENTIONS

FILE `-` is standard input, which is also what is read when no FILE is given (then no name is printed). `--` ends options. A "line" is a newline byte, so a last line without a final newline is not counted by -l (`printf 'a' | wc -l` is 0). A "word" is a maximal run of non-whitespace.

# OPTIONS

-l, --lines
: Newline count.

-w, --words
: Word count.

-m, --chars
: Character count. In a UTF-8 locale (decided by LC_ALL, LC_CTYPE and LANG) this is the number of UTF-8 characters (bytes that are not continuation bytes; a byte that is not valid UTF-8 counts for nothing). In the C locale it is the byte count. With `--json`, -m always counts UTF-8 code points regardless of locale.

-c, --bytes
: Byte count. Alone on a regular file this is taken from the file size without reading the data.

-L, --max-line-length
: Longest line: tabs advance to multiples of 8. In a UTF-8 locale a character counts its terminal columns (a wide CJK character 2); in the C locale printable ASCII has width 1 and all other bytes width 0. Backspace and carriage return are not special; the line ends at newline.

--files0-from=F
: Count the files named by the NUL-terminated names in F (`-`: standard input). No file operands may be given (`wc: extra operand 'a.txt'` plus `file operands cannot be combined with --files0-from`). This is the safe partner of `find -print0`. A list in a regular file of up to 10 MiB is read first, so the columns are sized to fit; otherwise each name is counted as it arrives and the columns are not padded. An empty name is reported as `wc: -:2: invalid zero-length file name` (the position is the number of the name) and skipped, with status 1.

--total=WHEN
: When to print the line of totals: `auto` (more than one input, the default), `always`, `only` (just the totals, unlabelled: `6 6 28`) or `never`.

--debug
: Accepted; prints nothing (GNU names the processor instructions it counts with).

--json
: Print one JSON object per input and, with more than one input, a last object with `total: true`; only the selected counts are present. `file` is the operand and `path` the file it names (null for standard input and the total), with `path_bytes` when that is not valid UTF-8. Not in GNU wc. Keys: `file`, `path`, `total`, `lines`, `words`, `chars`, `bytes`, `max_line_length` (the last four only when selected, or lines, words and bytes by default). With `--total=only` only the total object is written. Errors are not part of the JSON stream: they go to standard error as usual.

--json-in
: Take the files from JSON records on standard input, one array or one object per line, as `ls --json` and `find -json` write them: each file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands. Nothing is read as JSON without this option. Not in GNU wc. It cannot be combined with `--files0-from`.

Option interactions and precedence

Selecting any of -l -w -m -c -L turns off the default of lines+words+bytes; several may be combined. `--files0-from` excludes file operands and `--json-in`. `--total=never` and `--total=only` choose between "no totals" and "totals only".

```text
  default   = -l -w -c
  columns   =  lines  words  chars  bytes  max-line  name
```

# OPERANDS

FILE
: Files to count. `-` is standard input. A missing file is reported and skipped; a directory prints a line of zeros followed by `wc: d: Is a directory`; both give status 1 and do not stop the other files.

# INPUT

Input is read in blocks and not held in memory, except with -m/-L in a UTF-8 locale where only a few bytes of state are carried over. Embedded NUL and invalid UTF-8 are counted like any other bytes. Column width follows GNU's rule: the width needed for the sum of the sizes of the regular files, at least 7 when any input is not a regular file (a pipe or a terminal), unopenable inputs ignored. So `wc < file` has narrow columns but `cat file | wc` has width 7.

# OUTPUT

Standard output
: One line per input, then the total; or JSON with `--json`. Counts are right-aligned and separated by one space; with a single count and a single input there is no padding (`5 a.txt`).

Standard error
: Diagnostics `wc: NAME: reason`. For an unreadable file nothing is printed on standard output, except for a directory.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | A file could not be read, an option was invalid, a zero-length name was in a `--files0-from` list, or writing failed. The total is still printed. |

# ENVIRONMENT

LC_ALL, LC_CTYPE, LANG
: Select the UTF-8 or C behavior of -m, -L and word splitting. Only UTF-8 locales are known; other multibyte locales behave as C.

POSIXLY_CORRECT
: In a UTF-8 locale, no-break spaces then count as word characters, as in GNU.

# EXAMPLES

Default counts for two files and a total:

    $ wc a.txt b.txt
     5  4 18 a.txt
     1  2 10 b.txt
     6  6 28 total

Only lines, only bytes; from standard input (no name, wider columns for a pipe):

    $ wc -l a.txt
    5 a.txt
    $ cat a.txt | wc -l
    5
    $ echo hi | wc
          1       1       3

Count the entries of a directory listing and the lines of all C files:

    ls | wc -l
    find . -name '*.c' -print0 | wc -l --files0-from=-

Only the grand total, or no total:

    $ wc --total=only a.txt b.txt
    6 6 28
    $ wc --total=never a.txt b.txt

Longest line (to check a 80-column limit) and characters versus bytes in UTF-8:

    $ wc -L a.txt
    9 a.txt
    $ printf 'é€\n' | wc -m -c
          3       6

A name list with an empty name:

    $ printf 'a.txt\0\0b.txt\0' | wc --files0-from=-
    5 4 18 a.txt
    wc: -:2: invalid zero-length file name
    1 2 10 b.txt
    6 6 28 total

JSON for scripts:

    $ wc --json a.txt b.txt
    {"file":"a.txt","path":"a.txt","total":false,"lines":5,"words":4,"bytes":18}
    {"file":"b.txt","path":"b.txt","total":false,"lines":1,"words":2,"bytes":10}
    {"file":null,"path":null,"total":true,"lines":6,"words":6,"bytes":28}

Counts for the files an `ls --json` lists:

    ls --json *.txt | wc --json-in

# DIAGNOSTICS

wc: FILE: No such file or directory
: Missing file (or `Permission denied`). Status 1; counting continues.

wc: DIR: Is a directory
: A directory was named. A line of zeros is printed for it.

wc: invalid argument 'x' for '--total'
: Followed by the valid values auto, always, only, never and a `Try 'wc --help'` hint.

wc: extra operand 'FILE' / file operands cannot be combined with --files0-from
: Use either operands or --files0-from.

wc: -:N: invalid zero-length file name
: Entry N of the NUL list is empty (a doubled NUL or a trailing `\n` instead of NUL; `find -print0` and `printf '%s\0'` write correct lists).

wc: 'one'$'\n''two'...: No such file or directory
: `--files0-from=FILE` was given a text file instead of a list of names; the whole content was taken as one name.

# TROUBLESHOOTING

`wc -l` is one less than I expect
: The last line has no trailing newline; only newline bytes are counted.

-m and -c differ, or are equal
: In a UTF-8 locale -m counts characters; in the C locale (LC_ALL=C, cron, some containers) it equals -c. Check `locale`.

The numbers have different widths for the same file
: Width depends on input type (file versus pipe); parse with `awk '{print $1}'` or use `--json`.

Total line is missing with one file
: `--total=auto` prints it only for two or more inputs; use `--total=always`.

# SEE ALSO

cat(1), cut(1), nl(1), od(1), find(1), docs/compatibility/wc.md, docs/architecture.md

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/wc --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "wc invocation" (`info '(coreutils) wc invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/wc-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), wc, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/wc.html. Behaviour was also checked by differential tests against the GNU binary (`sh test/test_wc.sh`). Where POSIX and GNU differ, the text below says which one we follow.

See docs/compatibility/wc.md for details.

# LIMITATIONS

- Column width follows GNU's rule (sum of st_size of regular-file inputs; width at least 7 if any input is not a regular file; unopenable inputs ignored), checked against GNU wc 9.7 for files, stdin redirected from a file, pipes and /dev/null. POSIX leaves the width unspecified.
- Locale-specific multibyte widths (e.g. East Asian wide characters) are not handled.

# VERSION

This manual describes util-core 0.6.3.
