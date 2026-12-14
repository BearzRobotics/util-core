# NAME

pr - paginate or columnate files for printing (page headers, columns, side by side, line numbers)

# SYNOPSIS

    pr [OPTION]... [FILE]...
    pr [+FIRST_PAGE[:LAST_PAGE]] [-COLUMN] [-a | -m] [OPTION]... [FILE]...
    pr --json-in [OPTION]... < RECORDS
    pr --help | --version

# DESCRIPTION

pr formats text for a printer or a terminal. By default it splits each FILE (or standard input) into pages of 66 lines: every page has a header of five lines (two blank lines, a line with the date, the file name and the page number, two blank lines) and is padded to the page length, so 56 lines of text fit on a page. Options turn the text into several columns (filled down the page, or across), print several files side by side, number the lines, set page length and width, change the header, replace tabs and show control characters.

Every file is paginated on its own; the page number restarts for each file (except with -m, where all files are printed in parallel). Output goes to standard output; pr never changes its input.

# CONVENTIONS

PAGE_LENGTH is the number of lines per page, PAGE_WIDTH the number of characters per line (default 72). `+FIRST[:LAST]` selects pages by number. `-COLUMN` is a number used as an option (`-3`). Widths count bytes. A FORMAT for -D is an strftime(3) format with the GNU extensions. `-` as FILE is standard input. `--` ends options.

```text
  one page, default (66 lines):          two columns down (-2):
  +-----------------------------+        1  ...   7  ...
  | 2 blank lines                |        2  ...   8  ...
  | DATE   HEADER      Page N    |        3        9
  | 2 blank lines                |        ...      ...
  | 56 lines of text             |       the text is split evenly between the
  | 5 blank lines (trailer)      |       columns of a page
  +-----------------------------+
```

# OPTIONS

+FIRST[:LAST], --pages=FIRST[:LAST]
: Start at page FIRST (and stop after LAST). A first page beyond the end of the input gives `pr: starting page number 9 exceeds page count 1` (exit status 0, as in GNU). Invalid ranges: `pr: invalid page range 'X'`.

-COLUMN, --columns=COLUMN
: Columns, filled down unless -a. The lines of one page are divided evenly (balanced) between COLUMN columns. The column width is the page width divided by the number of columns, less the separator; a width too small gives `pr: page width too narrow`.

-a, --across / -m, --merge
: -a with -COLUMN fills the columns across (line 1 in column 1, line 2 in column 2 ...). -m prints all files in parallel, one per column, and cannot be combined with an explicit column count (`pr: cannot specify number of columns when printing in parallel`) or with -a (`pr: cannot specify both printing across and printing in parallel`).

-d, -f/-F, -t, -T, -h, -l, -w, -W, -o, -s, -S, -J
: Layout controls, described one by one in the option reference below. In short: -d double-spaces; -f/-F separate pages with form feeds; -t omits the headers and trailers (implied for a page length of 10 or less); -T also drops pagination; -h sets the header text; -l the page length; -w the width for columns, -W always; -o an indent; -s and -S column separators; -J joins full lines.

-n[SEP[DIGITS]], -N
: Line numbers: -n numbers the lines (default 5 digits and a TAB; `-n:3`: separator `:`, 3 digits). -N sets the number of the first line (the numbering counts from the first page printed).

-e, -i, -c, -v
: Tabs and non-printing characters: -e expands input tabs (default CHAR TAB, WIDTH 8), -i replaces runs of spaces with tabs in the output, -c shows control characters in `^G` notation and as octal `\001` (hat and backslash), -v only in octal backslash notation.

-D FORMAT
: Date format of the header (strftime, with the GNU extensions). The default is `%Y-%m-%d %H:%M`. The time is that of the last modification of the file, or the current time for standard input; the time zone comes from TZ.

--help, --version
: Print help or version and exit.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

Option interactions and precedence

```text
  -t  (also implied when -l <= 10)   no header/trailer, text lines per page
                                     = page length
  -T                                 like -t and also ignores form feeds in
                                     the input
  -F / -f                            form feed between pages; with -F the
                                     header is 3 lines and the page 63 text
                                     lines; with -f a 5-line header
  -w                                 only with multiple text columns
  -W                                 always, truncates lines (except with -J)
  -s[CHAR] / -S[STRING]              -s turns off line truncation of columns
                                     (unless -w is given); -S never truncates
```

-m and -a exclude each other; -m needs several files. -J turns off truncation and lets -S choose the separator (default TAB with -J, a space otherwise). Giving a page length of 10 or less switches headers off. Page length bounds the text lines per page: 56 by default and 63 with -F.

# OPERANDS

FILE
: Files to format; none or `-` is standard input. With -m every file becomes one column. A missing file is reported and the others are still printed (suppress the message with -r); the final status is 1.

# INPUT

Text with newline-terminated lines. A form feed in the input starts a new page (unless -T). Tabs are expanded when columns or -e require it. Only multi-column down-the-page output holds one page in memory; everything else is written as it is read, so endless input is fine.

# OUTPUT

Standard output
: The pages. A header line is `DATE`, then the centered HEADER (default the file name; standard input has an empty name), then `Page N`, all within the page width. Trailers are blank lines.

Standard error
: Diagnostics prefixed `pr: `.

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
| 0 | Success (also a starting page after the last one, which is only reported). |
| 1 | An error occurred: bad option or value, a file that cannot be opened (also with -r), or a page width too small. |

# ENVIRONMENT

TZ
: Time zone for the header date (default: the system's local time). Other locale variables are ignored; behaviour is that of the C locale.

# EXAMPLES

A numbered listing with your own title, a page of five lines of header and a trailer:

    pr -h 'Chapter 1' -n chapter1.txt | lp

Plain page headers (date, name, page), top of the output:

    $ pr -h TITLE -D '%Y' s12.txt | head -6
    (blank)
    (blank)
    2026                            TITLE                             Page 1
    (blank)
    (blank)
    1

Columns without headers; down, then across:

    $ pr -t -3 s12.txt          # 1..12 in three columns, 4 lines each
    1       5       9
    2       6       10
    3       7       11
    4       8       12
    $ pr -t -a -3 s12.txt
    1       2       3
    4       5       6
    7       8       9
    10      11      12

(The gaps are TABs.) Two files side by side and a comma between columns:

    pr -m -t s12.txt n.txt
    pr -t -2 -s, s12.txt

Number lines starting at 100 with a colon, indented four spaces:

    $ pr -t -N 100 -n: -o 4 s12.txt | head -2
          100:1
          101:2

Start at page 2 with 12-line pages (the header then names the file):

    pr +2 -l 12 n.txt

Standard input and a custom date, ten-line pages without header:

    ls | pr -l 10 -3

Show control characters:

    $ printf 'a\tb\n\001c\n' | pr -t -c
    a	b
    ^Ac

# DIAGNOSTICS

pr: FILE: No such file or directory
: Missing file or other open failure; status 1 (the message is hidden by -r, the status is not).

pr: invalid option -- 'x'
: Usage error; `Try 'pr --help' for more information.` follows. Status 1.

pr: '-l PAGE_LENGTH' invalid number of lines: '0': Numerical result out of range
: The page length must be at least 1. Similar messages exist for -w, -W, -o, -N and the column count (`pr: invalid number of columns: 'X'`).

pr: page width too narrow
: -w or -W is smaller than the columns and separators need (try `pr -w 3 -3 file`). Raise the width or use fewer columns.

pr: starting page number N exceeds page count M
: +FIRST is beyond the end of the input. Status 0.

pr: cannot specify number of columns when printing in parallel / cannot specify both printing across and printing in parallel
: -m cannot be combined with -COLUMN or -a.

# TROUBLESHOOTING

Output is full of blank lines
: That is the page header, trailer and padding (66 lines per page). Use `-t` for the plain text, or `-l N` with N > 10 to keep the header and change the page length.

Columns do not line up
: Tabs separate the columns by default. Set `-e` or `-s` or `-S ' '`, or use `-w` to change the width.

Long lines are cut
: With columns pr truncates lines to the column width; -J joins instead, -S or -s disable truncation.

The date in the header is today for standard input
: Standard input has no modification time; the current time is used. Use `-D` to change the format, or `-h` to set the title.

# SEE ALSO

fmt(1), fold(1), nl(1), expand(1), cut(1), paste(1), lp(1), strftime(3), docs/compatibility/pr.md, docs/architecture.md

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/pr --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "pr invocation" (`info '(coreutils) pr invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/pr-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), pr, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/pr.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_pr.sh`).

See docs/compatibility/pr.md for details.

# LIMITATIONS

- Widths count bytes (C locale).
- `--help` omits the "GNU coreutils online help" footer.

# VERSION

This manual describes util-core 0.6.3.
