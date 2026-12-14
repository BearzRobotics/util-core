# NAME

cut - remove sections from each line of files (select columns, fields, bytes or characters)

# SYNOPSIS

    cut -b LIST [-n] [FILE]...
    cut -c LIST [FILE]...
    cut -f LIST [-d DELIM] [-s] [FILE]...
    cut -w[trimmed] -f LIST [FILE]...
    cut -F LIST [FILE]...
    cut --json-in [OPTION]... < RECORDS
    cut --help | --version

# DESCRIPTION

cut prints selected parts of each input line: given byte positions (-b), character positions (-c) or delimiter-separated fields (-f). It is the usual tool for taking a column out of a delimited text file (CSV with simple quoting, `/etc/passwd`, tab-separated output) or a fixed-width range out of a line. Exactly one of -b, -c and -f (or -F) must be given.

Selection is by position in the line and never reorders: `-f 3,1` prints field 1 then field 3 in input order. Lines are processed one at a time, so cut handles endless streams.

```text
 line:    root : x : 0 : 0 : root : /root : /bin/bash
 field:    1     2   3   4    5      6        7
 cut -d: -f1,7   -->   root:/bin/bash
 cut -d: -f2-4   -->   x:0:0
 cut -b1-4       -->   root          (first 4 bytes)
```

# CONVENTIONS

LIST is a comma-separated list of ranges. A range is `N` (one position), `N-M` (from N to M), `N-` (from N to the end of the line), or `-M` (from the first to M). Positions are numbered from 1; `0` is an error. Overlapping and unordered ranges are merged and printed once in line order (`-b 4,2-3` prints bytes 2 to 4). A decreasing range is an error. `--` ends options. FILE `-` is standard input.

# OPTIONS

-b, --bytes=LIST
: Select these bytes. Not interpreted as characters, so multibyte characters can be cut in half.

-c, --characters=LIST
: Select these characters. In this implementation characters are bytes, so -c is the same as -b (as GNU in a single-byte locale).

-f, --fields=LIST
: Select these fields; lines without the delimiter are printed unchanged unless -s. The field delimiter is TAB unless -d is given. Fields are printed with the same delimiter (or -O's).

-d, --delimiter=DELIM
: Field delimiter, a single byte (default TAB). Several characters give `cut: the delimiter must be a single character`. An empty DELIM means a NUL byte, as in GNU. Quoting is not understood: a delimiter inside quotes still splits.

-s, --only-delimited
: With -f, do not print lines that contain no delimiter. Without -s such lines are copied whole (so in `cut -d: -f2` a line `xyz` is printed as `xyz`). With -b or -c it is an error: `cut: suppressing non-delimited lines makes sense only when operating on fields`.

--output-delimiter=STRING
: Separator printed between selected fields or, with -b/-c, between separate ranges. An empty string means a NUL byte (GNU). By default the input delimiter is used (and with -b/-c nothing). The STRING may be longer than one byte.

-O, --output-delimiter=STRING
: Same as `--output-delimiter`.

--complement
: Select everything except LIST. The selected parts are still printed in line order.

-w, --whitespace-delimited[=trimmed]
: A run of blanks (spaces and tabs) separates fields (coreutils 9.12). With `trimmed`, blanks at both ends of a line are ignored, so a leading run does not create an empty first field. The output delimiter is a TAB unless -O says otherwise. The `trimmed` word must be attached with `=`: `-w trimmed` would take `trimmed` as a file name. Lines without any separator are printed whole, unless -s.

-F LIST
: `-f LIST` with `-w` and `-O ' '`: blank-separated fields, output separated by one space.

-n
: Accepted and ignored.

-z, --zero-terminated
: Lines end with NUL instead of newline (input and output). Input with no NUL is one line.

--help, --version
: Print help or version and exit.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

Option interactions and precedence

Only one of -b, -c and -f/-F may be given: `cut: only one list may be specified`. With none: `cut: you must specify a list of bytes, characters, or fields`. -d, -s, -w and -F apply to fields only. `--complement` works with all three. With -w the option -d is not used (a blank run is the delimiter).

# OPERANDS

FILE
: Files to read; none or `-` means standard input. A missing file is reported and the others are processed (status 1).

# INPUT

Lines end at newline (or NUL with -z). A last line without a newline is handled and printed with one. Characters are bytes, so UTF-8 text must be cut with fields, or with byte ranges chosen on purpose.

# OUTPUT

Standard output
: The selected parts, one output line per input line. A line with no selected content yields an empty line (use `-s` or grep to drop them).

Standard error
: Diagnostics prefixed `cut: `. Usage errors are followed by `Try 'cut --help' for more information.`.

# OPTION REFERENCE


Every option as `cut --help` lists it, with its long names. Descriptions follow the built-in help.

-b, --bytes=LIST
: select only these bytes

-c, --characters=LIST
: select only these characters

-d, --delimiter=DELIM
: use DELIM instead of TAB for field delimiter

-f, --fields=LIST
: select only these fields; also print any line that contains no delimiter character, unless the -s option is specified

-F LIST
: like -f, but also implies -w and -O ' '

-n, --no-partial
: (ignored: characters are bytes)

--complement
: complement the set of selected bytes, characters or fields

-s, --only-delimited
: do not print lines not containing delimiters

-O, --output-delimiter=STRING
: use STRING as the output delimiter the default is to use the input delimiter

-w, --whitespace-delimited[=trimmed]
: use a run of blanks as the field delimiter; with 'trimmed', ignore those at both ends

-z, --zero-terminated
: line delimiter is NUL, not newline

--help
: display this help and exit

--version
: output version information and exit

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | All files processed. |
| 1 | Invalid usage, or a file could not be read. |

# ENVIRONMENT

None. Locale variables are ignored; behaviour is that of the C locale.

# EXAMPLES

Take fields of a colon-delimited file (`c.txt` holds `a:b:c:d`, `xyz`, `:q`):

    $ cut -d: -f2 c.txt
    b
    xyz
    q
    $ cut -d: -f2 -s c.txt
    b
    q
    $ cut -d: -f1,3 c.txt
    a:c
    xyz
    (empty)

Open-ended ranges and complement:

    $ cut -d: -f2- c.txt
    b:c:d
    xyz
    q
    $ cut -d: --complement -f2 c.txt
    a:c:d
    xyz
    (empty)

Bytes and characters (identical here); put a separator between the ranges:

    $ cut -c2-3 c.txt
    :b
    yz
    q
    $ printf 'abcdef\n' | cut -b 2-3,5- --output-delimiter=_
    bc_ef

Change the output delimiter:

    $ cut -d: -f1,3 --output-delimiter=' ' c.txt
    a c
    xyz
    (empty)

Blank-separated columns of a command's output (here the first and third field of `ls -l`):

    ls -l | cut -w -f1,3      # tab-separated
    ls -l | cut -F 1,3        # space-separated

    $ printf 'a  b   c\n  x y\n' | cut -w -f2
    b
    x

Leading blanks do not create an empty field with `trimmed`:

    $ printf '  a  b\n' | cut --whitespace-delimited=trimmed -f1
    a

NUL-terminated records (`find -print0`):

    find . -name '*.c' -print0 | cut -z -d/ -f2 | tr '\0' '\n'

Usernames from /etc/passwd:

    cut -d: -f1 /etc/passwd

# DIAGNOSTICS

cut: you must specify a list of bytes, characters, or fields
: None of -b, -c, -f given. Status 1, followed by a usage hint.

cut: only one list may be specified
: Two of -b, -c, -f were given.

cut: fields are numbered from 1 / byte/character positions are numbered from 1
: A `0` was given, or an empty element (`-f 1,,2`).

cut: invalid decreasing range
: `3-1`. Write the smaller number first.

cut: invalid range with no endpoint: -
: A lone `-` in LIST. Use `1-` for "to the end" or `-5` for "up to 5".

cut: invalid field value 'x'
: A non-numeric element in LIST.

cut: the delimiter must be a single character
: `-d '::'`. Use a single byte; use awk for longer separators.

cut: suppressing non-delimited lines makes sense
	only when operating on fields
: -s was used with -b or -c.

cut: FILE: No such file or directory
: Missing file. Status 1; other files are processed.

# TROUBLESHOOTING

cut prints the whole line
: The line has no delimiter and -s was not given; or the delimiter differs (spaces versus TAB; try `-d ' '` or `-w`).

Fields come out empty when columns are separated by several spaces
: -d ' ' splits at every space. Use `-w` (or `-F`) to treat a run of blanks as one separator.

Accented letters are cut in half
: -c is -b here. Cut by fields, or use a Unicode-aware tool.

The order of my list is ignored
: cut never reorders. Use awk, or paste with several cuts.

CSV with quoted commas gives wrong results
: cut does not understand quotes; use a CSV-aware tool.

# SEE ALSO

paste(1), join(1), awk(1), tr(1), fold(1), expand(1), docs/compatibility/cut.md, docs/architecture.md

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/cut --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "cut invocation" (`info '(coreutils) cut invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/cut-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), cut, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/cut.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_cut.sh`). Where POSIX and GNU differ, the text below says which one we follow.

See docs/compatibility/cut.md for details.

# LIMITATIONS

- Multibyte (UTF-8) characters are not interpreted: -c and -n behave as in a C locale.
- `--help` text is shorter than GNU's; diagnostics use ASCII quotes (GNU uses curly quotes in UTF-8 locales).
- Windows and macOS untested.

# VERSION

This manual describes util-core 0.6.3.
