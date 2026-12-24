# NAME

paste - merge lines of files (join files side by side, serialize lines)

# SYNOPSIS

    paste [-sz] [-d LIST] [FILE]...
    paste --json-in [OPTION]... < RECORDS
    paste --help | --version

# DESCRIPTION

paste writes lines consisting of the sequentially corresponding lines from each FILE, separated by TABs (or the characters of the delimiter list). It is the horizontal counterpart of cat(1): cat puts files one after another, paste puts them next to each other, like columns. With -s it does the opposite and turns the lines of each file into one line (serial mode).

Files of unequal length: the shorter ones contribute empty fields until the longest file ends. With no FILE, or `-`, standard input is read; giving `-` several times takes lines from standard input in turn, which turns a list into columns (`paste - - -` makes three columns).

```text
 a.txt   b.txt        paste a b           paste -s a b
 a       1            a<TAB>1             a<TAB>b<TAB>c
 b       2            b<TAB>2             1<TAB>2
 c                    c<TAB>
```

# CONVENTIONS

LIST is a list of delimiter characters used circularly: the first between the first and second field, the second between the second and third, and so on, starting again at the first. `--` ends options. FILE `-` is standard input.

# OPTIONS

-d, --delimiters=LIST
: Delimiters used circularly instead of TAB. Escapes: `\n`, `\t`, `\\`, `\0` (empty string: no character). A backslash before any other character stands for that character (`\q` is `q`); a list that ends in an unescaped backslash is an error (`paste: delimiter list ends with an unescaped backslash: \`). An empty list `-d ''` is accepted and means no delimiter. In serial mode the list restarts for every file. A multibyte character in LIST is treated as bytes, so each byte is a separate delimiter.

-s, --serial
: Paste the lines of one file at a time: all lines of FILE1 into one output line, then all lines of FILE2 into the next. With `-d '\n'` the lines stay on separate output lines.

-z, --zero-terminated
: Lines end with NUL instead of newline (input and output). Input without a NUL is a single line, and the output is terminated with NUL.

--help, --version
: Print help or version and exit.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

Option interactions and precedence

The delimiter list is used circularly across the fields of one output line: `-d '+-' a b c` gives `a+1-a` style output for three files. `-s` changes the axis, not the delimiter rules. `-z` changes the record terminator for every file.

# OPERANDS

FILE
: Files to merge; `-` is standard input (it may appear several times; each occurrence takes the next line); none means one `-`. All files are opened before anything is written; if one cannot be opened, paste reports it, writes nothing and exits with status 1 (unlike most text tools, because the columns would shift).

# INPUT

Lines are read in lock step from all files and written as they are read, so a line may be of any length, even endless (`paste /dev/zero`), without paste using more memory. A last line without a newline is accepted and gets one in the output. Characters are bytes.

# OUTPUT

Standard output
: One line per row (or per file with -s) ending in newline (or NUL with -z). Missing fields from shorter files are empty, but their delimiters are still written (`c<TAB>`).

Standard error
: Diagnostics prefixed `paste: `.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | Invalid usage, a file could not be opened, or a write failed. |

# ENVIRONMENT

None. Locale variables are ignored.

# EXAMPLES

Two files side by side (the third line of l1 has no partner):

    $ paste l1 l2 | cat -A
    a^I1$
    b^I2$
    c^I$

Comma-separated, and cycling several delimiters:

    $ paste -d, l1 l2
    a,1
    b,2
    c,
    $ paste -d'+-' l1 l2 l1
    a+1-a
    b+2-b
    c+-c

Serial mode: a list on one line, comma separated:

    $ paste -s -d, l1
    a,b,c
    $ paste -sd ',;' l1
    a,b;c

Make a list into columns (three lines per row):

    $ printf 'a\nb\nc\nd\ne\nf\n' | paste - - -
    a	b	c
    d	e	f

No delimiter at all:

    paste -d '' l1 l2

Join NUL-terminated lists (for example two files of names from find -print0):

    paste -z names1 names2

Sum a column:

    paste -sd+ numbers | bc

# DIAGNOSTICS

paste: FILE: No such file or directory
: A file cannot be opened. Status 1; nothing has been written.

paste: FILE: Is a directory
: A directory was named. Status 1.

paste: delimiter list ends with an unescaped backslash: \
: `-d` ended with a lone backslash. Write `\\` for a backslash delimiter.

# TROUBLESHOOTING

The output has a trailing TAB
: A shorter file ran out; empty fields are written with their delimiters. Use `cut` or trim.

Lines are misaligned
: One file has a different number of lines or a stray carriage return (Windows line ends: `\r` stays at the end of the first file's lines and breaks the layout). Convert the file first.

A multi-character -d value does not act as one delimiter
: The list is cyclic across fields, one byte per field boundary. `-d ', '` puts a comma between fields 1 and 2 and a space between 2 and 3.

# SEE ALSO

cat(1), join(1), cut(1), pr(1) (`-m`), column(1), docs/compatibility/paste.md, docs/architecture.md

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/paste --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "paste invocation" (`info '(coreutils) paste invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/paste-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), paste, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/paste.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_paste.sh`). Where POSIX and GNU differ, the text below says which one we follow.

See docs/compatibility/paste.md for details.

# LIMITATIONS

- `--help` text is shorter than GNU's; ASCII quotes in diagnostics.
- Windows and macOS untested.

# VERSION

This manual describes util-core 0.6.3.
