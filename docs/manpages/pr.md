# NAME

pr - paginate or columnate files for printing

# SYNOPSIS

    pr [OPTION]... [FILE]...
    pr --help | --version

# DESCRIPTION

Paginate or columnate files for printing.

# OPTIONS

+FIRST[:LAST], --pages
: Page range.

-COLUMN, --columns
: Columns, down unless -a.

-a, --across / -m, --merge
: Columns across / files side by side.

-d, -f/-F, -t, -T, -h, -l, -w, -W, -o, -s, -S, -J
: Layout controls.

-n[SEP[DIGITS]], -N
: Line numbers.

-e, -i, -c, -v
: Tabs and non-printing characters.

-D FORMAT
: Date format of the header (strftime, with the GNU extensions).

--help, --version
: Print help or version and exit.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

# OPTION REFERENCE

Every option as `pr --help` lists it, with its long names. Descriptions follow the built-in help.

-COLUMN, --columns=COLUMN
: output COLUMN columns and print columns down, unless -a is used. Balance number of lines in the columns on each page

-a, --across
: print columns across rather than down, used together with -COLUMN

-c, --show-control-chars
: use hat notation (^G) and octal backslash notation

-d, --double-space
: double space the output

-D, --date-format=FORMAT
: use FORMAT for the header date

-e[CHAR[WIDTH]], --expand-tabs[=CHAR[WIDTH]]
: expand input CHARs (TABs) to tab WIDTH (8)

-F, -f, --form-feed
: use form feeds instead of newlines to separate pages (by a 3-line page header with -F or a 5-line header and trailer without -F)

-h, --header=HEADER
: use a centered HEADER instead of filename in page header, -h "" prints a blank line, don't use -h""

-i[CHAR[WIDTH]], --output-tabs[=CHAR[WIDTH]]
: replace spaces with CHARs (TABs) to tab WIDTH (8)

-J, --join-lines
: merge full lines, turns off -W line truncation, no column alignment, --sep-string[=STRING] sets separators

-l, --length=PAGE_LENGTH
: set the page length to PAGE_LENGTH (66) lines (default number of lines of text 56, and with -F 63). implies -t if PAGE_LENGTH <= 10

-m, --merge
: print all files in parallel, one in each column, truncate lines, but join lines of full length with -J

-n[SEP[DIGITS]], --number-lines[=SEP[DIGITS]]
: number lines, use DIGITS (5) digits, then SEP (TAB), default counting starts with 1st line of input file

-N, --first-line-number=NUMBER
: start counting with NUMBER at 1st line of first page printed (see +FIRST_PAGE)

-o, --indent=MARGIN
: offset each line with MARGIN (zero) spaces, do not affect -w or -W, MARGIN will be added to PAGE_WIDTH

-r, --no-file-warnings
: omit warning when a file cannot be opened

-s[CHAR], --separator[=CHAR]
: separate columns by a single character, default for CHAR is the <TAB> character without -w and 'no char' with -w. -s[CHAR] turns off line truncation of all 3 column options (-COLUMN|-a -COLUMN|-m) except -w is set

-S[STRING], --sep-string[=STRING]
: separate columns by STRING, without -S: Default separator <TAB> with -J and <space> otherwise (same as -S" "), no effect on column options

-t, --omit-header
: omit page headers and trailers; implied if PAGE_LENGTH <= 10

-T, --omit-pagination
: omit page headers and trailers, eliminate any pagination by form feeds set in input files

-v, --show-nonprinting
: use octal backslash notation

-w, --width=PAGE_WIDTH
: set page width to PAGE_WIDTH (72) characters for multiple text-column output only, -s[char] turns off (72)

-W, --page-width=PAGE_WIDTH
: set page width to PAGE_WIDTH (72) characters always, truncate lines, except -J option is set, no interference with -S or -s

--help
: display this help and exit

--version
: output version information and exit

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | An error occurred (or, for check-style modes, a check failed). |


# ENVIRONMENT

none (locale variables are ignored; behaviour is that of the C locale)

# STANDARD STREAMS

Results go to standard output; diagnostics go to standard error prefixed with the command name.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/pr --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "pr invocation" (`info '(coreutils) pr invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/pr-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), pr, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/pr.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_pr.sh`).

See docs/compatibility/pr.md for details.

# LIMITATIONS

- Widths count bytes (C locale).
- `--help` omits the "GNU coreutils online help" footer.

# SEE ALSO

docs/compatibility/pr.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.1.

