# NAME

uniq - report or omit repeated lines

# SYNOPSIS

    uniq [OPTION]... [INPUT [OUTPUT]]
    uniq --help | --version

# DESCRIPTION

**uniq** filters *adjacent* duplicate lines: it reads INPUT (default standard input), compares each line with the line before it, and writes the result to OUTPUT (default standard output). Typical jobs are "remove duplicate lines", "count occurrences", "show only duplicated lines", "show lines that appear once" and "group identical records". Because only neighbouring lines are compared, the input is normally sorted first: `sort file | uniq` (or `sort -u`, which does the same in one step but cannot count).

A run of lines whose comparison keys are equal is a *group*. By default the first line of every group is printed. **-c**, **-d**, **-D**, **-u** and **--group** change which lines of a group are printed and how.

Comparison is bytewise (C locale): case matters unless **-i**, and non-ASCII bytes compare by value.

# CONVENTIONS

N is a non-negative decimal integer. INPUT `-` or absent means standard input; OUTPUT `-` or absent means standard output. `--` ends options. Long options may be abbreviated to a unique prefix.

# OPTIONS

-c, --count
: Prefix each output line with the number of lines in its group, right-aligned in a field of width 7 followed by one space (`      2 a`). With **-D** or **--group** this is an error.

-d, --repeated
: Print one line (the first) of every group that has two or more lines. Groups of one line are skipped.

-D, --all-repeated[=METHOD]
: Print every line of every group that has two or more lines. METHOD controls blank-line delimiters between groups: `none` (default, no delimiter), `prepend` (a blank line before each group), `separate` (a blank line between groups). The abbreviated spelling `-D` takes no argument; use `--all-repeated=METHOD`. Not combinable with **-c**.

--group[=METHOD]
: Print all lines (nothing is dropped) with a blank line marking group boundaries: `separate` (default, between groups), `prepend` (before each), `append` (after each), `both` (before the first and after every group). Mutually exclusive with **-c -d -D -u**.

-u, --unique
: Print only lines whose group has exactly one line. With **-D**, GNU-compatible quirk: the last line of each repeated group is dropped (see CAVEATS).

-i, --ignore-case
: Compare ASCII letters without regard to case. The first line of the group is the one printed (`A` in `A a b`).

-f, --skip-fields=N
: Ignore the first N fields when comparing. A field is a run of blanks (space, TAB) followed by a run of non-blanks, so the blanks before field 2 are part of field 2. The traditional `-N` spelling (for example `-1`) is accepted, and `+N` for `-s N`. A line with fewer fields has an empty key.

-s, --skip-chars=N
: After skipping fields, skip N more bytes. The traditional `+N` form is not recognised (it is taken as a file name).

-w, --check-chars=N
: Compare at most N bytes of the key (after the skips). `-w0` makes every line equal.

-z, --zero-terminated
: Lines end with NUL instead of newline on input and output.

--help, --version
: Print help or version and exit 0 (standard output).

--json
: Print one JSON object per output group: `line` (the first line of the group; `line_bytes`, in hex, follows when it is not valid UTF-8) and `count` (a number). The groups are those `-d`, `-u`, `-i`, `-f`, `-s`, `-w` and `-z` select; `-D` selects, like `-d`, the groups of several lines (one object per group, not per line); `-c` has no effect; it cannot be combined with `--group`. The output file operand is allowed. Not in GNU uniq.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. At most 1 record are accepted. Nothing is read as JSON without this option. Not in GNU.

## Option interactions and precedence

    line --> skip N fields (-f) --> skip N bytes (-s) --> keep N bytes (-w)
         --> fold ASCII case if -i --> compare with previous line's key

* The skips and limit only affect comparison; the whole original line is printed.
* The first line of a group is what is printed for **-c**, **-d**, **-u** and the default.
* **-d** and **-u** together print nothing useful: -d cancels groups of one, -u cancels groups of several, so output is empty.
* **-c** with **-D**, and **--group** with **-c/-d/-D/-u**, are usage errors (exit 1).
* **--json** with **--group** is an error; **--json** ignores **-c**.

# OPERANDS

INPUT
: File to read. `-` is standard input. A directory gives `uniq: DIR: Is a directory`.

OUTPUT
: File to write, created or truncated. `-` is standard output. If INPUT and OUTPUT name the same file the input is clobbered when the output is created; write to a temporary file and `mv`.

A third operand is an error: `uniq: extra operand 'c'`.

# INPUT

Lines are split on newline (NUL with **-z**). A last line lacking a terminator is still compared and printed, and always gets a terminator on output. Input is streamed: only the first line of the current group is kept, so memory use is small and `uniq` works on endless pipelines. If a read error occurs partway, the groups seen so far are written, then `uniq: read error: ...` is reported and the exit status is 1.

# OUTPUT

Standard output (or OUTPUT)
: Selected lines, one per record, in input order. With **-c** the count prefix is `%7d ` (a wider count is not truncated).

Standard error
: Diagnostics prefixed `uniq:`.

With **--json** one object per group is written: `{"line":"a","count":2}`.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | Invalid usage, or a file error (unreadable input, cannot create OUTPUT, read or write error). |

# ENVIRONMENT

None. Locale variables are ignored.

# EXAMPLES

Run in a scratch directory with `printf 'a\na\nb\nc\nc\nc\n' > u`.

Count how many times each line occurs:

    $ uniq -c u
          2 a
          1 b
          3 c

Show only duplicated lines, only unique lines, all lines of duplicated groups:

    $ uniq -d u          # a, c
    $ uniq -u u          # b
    $ uniq -D u          # a a c c c

Delimit groups:

    $ uniq --group=both u
    (blank)
    a
    a
    (blank)
    b
    (blank)
    c ...

Frequency table, most common first (classic pipeline):

    sort access.log | uniq -c | sort -rn | head

Ignore a leading field and case, comparing only the rest:

    $ printf 'x A 1\ny a 1\nz B 2\n' | uniq -f1 -i -c
          2 x A 1
          1 z B 2

Compare only the first two bytes:

    $ printf 'ab1\nab2\ncd3\n' | uniq -w2 -c
          2 ab1
          1 cd3

NUL-separated records, and a named output file:

    printf 'a\0a\0b\0' | uniq -z | tr '\0' '\n'
    uniq u unique.txt

# DIAGNOSTICS

uniq: FILE: No such file or directory
: INPUT missing or unreadable (also `Permission denied`). Exit 1; nothing written. For OUTPUT failures the same form names the output file.

uniq: DIR: Is a directory
: A directory was given as INPUT.

uniq: extra operand 'c'
: More than two operands; quote file names that contain spaces. Followed by `Try 'uniq --help' for more information.`

uniq: printing all duplicated lines and repeat counts is meaningless
: **-c** with **-D**. Drop one.

uniq: --group is mutually exclusive with -c/-d/-D/-u
: Choose either grouping or filtering.

uniq: x: invalid number of fields to skip
: **-f** wants digits only. Similarly `invalid number of bytes to skip` (**-s**) and `invalid number of bytes to compare` (**-w**, for example `-w -1`).

uniq: invalid argument 'bad' for '--group'
: Followed by the valid methods (prepend, append, separate, both).

uniq: --json cannot be combined with --group
: Choose one output style.

# CAVEATS

* uniq compares only neighbours: unsorted input leaves non-adjacent duplicates. Sort first.
* Naming the same file as INPUT and OUTPUT empties it before reading.
* With **-D** and **-u** together, GNU drops the last line of each group; this implementation copies that.
* Counts above 9999999 widen the column rather than truncate.

# TROUBLESHOOTING

Duplicates remain in the output
: They are not adjacent, or differ in case, trailing blanks or CR characters (Windows line endings). Use `sort`, **-i**, or `tr -d '\r'` first. `cat -A` shows hidden characters.

`+3` treated as a file
: The old `+N` syntax (the same as **-s** N) is read only when **_POSIX2_VERSION** allows it (not from 200112 to 200808); **-s** always works.

Count prefix breaks a script
: Strip it with `sed 's/^ *[0-9]* //'`.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/uniq --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "uniq invocation" (`info '(coreutils) uniq invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/uniq-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), uniq, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/uniq.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_uniq.sh`). Where POSIX and GNU differ, the text below says which one we follow.

See docs/compatibility/uniq.md for details.

# LIMITATIONS

- Comparison is bytewise (C locale); LC_COLLATE and multibyte characters are not used; -i folds ASCII only.
- `--help` text is shorter than GNU's; ASCII quotes in diagnostics.

# SEE ALSO

sort(1), comm(1), cut(1), awk(1), docs/compatibility/uniq.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.3.
