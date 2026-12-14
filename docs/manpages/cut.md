# NAME

cut - remove sections from each line of files

# SYNOPSIS

    cut -b LIST [-n] [FILE]...
    cut -c LIST [FILE]...
    cut -f LIST [-d DELIM] [-s] [FILE]...
    cut --help | --version

# OPTIONS

-w, --whitespace-delimited[=trimmed]
: A run of blanks separates fields (coreutils 9.12). `trimmed` ignores blanks at both ends of a line.

-F LIST
: `-f LIST` with `-w` and `-O ' '`.

-O, --output-delimiter=STRING
: Same as `--output-delimiter`.

-b, --bytes=LIST
: Select these bytes.

-c, --characters=LIST
: Select these characters. In this implementation characters are bytes, so -c is the same as -b (as GNU in a single-byte locale).

-f, --fields=LIST
: Select these fields; lines without the delimiter are printed unchanged unless -s.

-d, --delimiter=DELIM
: Field delimiter, a single byte (default TAB).

-s, --only-delimited
: With -f, do not print lines that contain no delimiter.

--output-delimiter=STRING
: Separator printed between selected fields or, with -b/-c, between separate ranges. An empty string means a NUL byte (GNU).

--complement
: Select everything except LIST.

-n
: Accepted and ignored.

-z, --zero-terminated
: Lines end with NUL instead of newline.

--help, --version
: Print help or version and exit.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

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

none

# STANDARD STREAMS

Normal output goes to standard output; diagnostics go to standard error prefixed with the command name.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/cut --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "cut invocation" (`info '(coreutils) cut invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/cut-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), cut, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/cut.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_cut.sh`). Where POSIX and GNU differ, the text below says which one we follow.

See docs/compatibility/cut.md for details.

# LIMITATIONS

- Multibyte (UTF-8) characters are not interpreted: -c and -n behave as in a C locale.
- `--help` text is shorter than GNU's; diagnostics use ASCII quotes (GNU uses curly quotes in UTF-8 locales).
- Windows and macOS untested.

# SEE ALSO

docs/compatibility/cut.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.2.

