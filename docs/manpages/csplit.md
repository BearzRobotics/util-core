# NAME

csplit - split a file into sections determined by context lines

# SYNOPSIS

    csplit [OPTION]... FILE PATTERN...
    csplit --help | --version

# DESCRIPTION

csplit cuts FILE (or standard input, for the name `-`) into pieces at positions given by PATTERNs: a line number, or a line that matches a regular expression. The pieces are written to files `xx00`, `xx01`, ... and, unless quiet, the size in bytes of each piece is printed on standard output. Use it to break a text into chapters, a log into days, or a mailbox into messages. Where split(1) cuts by size, csplit cuts at content.

The first piece is everything before the first split point; each pattern ends one piece and starts the next; the remainder after the last pattern is the last piece. If a pattern fails to match, csplit stops with an error, prints the sizes of the pieces so far and (unless -k) removes all output files it created.

```text
 FILE:  head | ## one | a | b | ## two | c | ## three | d | e
 csplit FILE '/^##/' '{*}'
        xx00        xx01                xx02          xx03
        head        ## one,a,b          ## two,c      ## three,d,e
        5 bytes     11                  9             13        (printed)
```

# CONVENTIONS

Patterns, in the order given, each applied to the rest of the input:

INTEGER
: Split before line INTEGER of the input (counted from the start of the file; the pattern must be larger than the previous line number: `csplit: line number '2' is smaller than preceding line number, 4`). Line 0 is invalid.

/REGEXP/[OFFSET]
: Split before the next line that matches the basic regular expression REGEXP (the matching line begins the next piece). OFFSET is `+N` or `-N` lines after or before the match.

%REGEXP%[OFFSET]
: Like /REGEXP/ but the text up to the match is skipped (not written to any file).

{N}
: Repeat the previous pattern N more times (so `/x/ {3}` is four splits).

{*}
: Repeat the previous pattern as many times as possible; running out of matches is then not an error. With a line-number pattern `{*}` repeats until the input ends and then reports `line number out of range` (status 1).

Quote patterns for the shell (`'/^##/'`) because `/`, `%`, `*`, `{` are special to it. `--` ends options. Regular expressions are POSIX basic expressions on bytes.

# OPTIONS

-b, --suffix-format=FORMAT
: Use a printf-style integer conversion for the number instead of `%02d` (for example `%03d`, `%x`, `%02d.txt`, text before and after is allowed). Exactly one conversion (d, i, u, o, x, X, with flags, width and precision) must appear: `csplit: missing % conversion specification in suffix`, `too many % conversion specifications in suffix`, `invalid conversion specifier in suffix: s`. A width given in the conversion overrides -n.

-f, --prefix=PREFIX
: Output prefix (default `xx`). May include a directory (`out/part-`), which must exist.

-n, --digits=DIGITS
: Digits in the number (default 2). Too few digits for the number of pieces is an error (the numbering cannot grow).

-k, --keep-files
: Do not remove output files on errors, so the pieces made before the failing pattern are kept.

-s, -q, --quiet, --silent
: Do not print the sizes of the pieces.

-z, --elide-empty-files
: Remove empty output files. The files that remain are numbered consecutively (`xx00`, `xx01`, ...), with no gaps where an empty piece was.

--suppress-matched
: Do not write the line that matches a pattern into any file.

--help, --version
: Print help or version and exit.

Option interactions and precedence

-b and -n both control the number format; -b wins when it has its own width. A repeated option: the last wins. With -z the byte counts printed are those of the files that exist.

# OPTION REFERENCE


Every option as `csplit --help` lists it, with its long names. Descriptions follow the built-in help.

-b, --suffix-format=FORMAT
: use sprintf FORMAT instead of %02d

-f, --prefix=PREFIX
: use PREFIX instead of 'xx'

-k, --keep-files
: do not remove output files on errors

--suppress-matched
: suppress the lines matching PATTERN

-n, --digits=DIGITS
: use specified number of digits instead of 2

-s, --quiet, --silent
: do not print counts of output file sizes

-z, --elide-empty-files
: suppress empty output files

--help
: display this help and exit

--version
: output version information and exit

# OPERANDS

FILE
: The input; `-` is standard input. It must be given before the patterns.

PATTERN
: At least one: `csplit: missing operand after 'FILE'` otherwise.

# INPUT

The whole input is read into memory before splitting. Lines end at newline; a final line without newline is kept as it is. Regular expressions and numbers are bytes (C locale).

# OUTPUT

Standard output
: Unless -s, one line per output file with its size in bytes, in file order, printed as the file is completed. After an error the sizes of the files made so far are still printed.

Standard error
: Diagnostics prefixed `csplit: `.

Files
: PREFIXNN, created or truncated in the current directory or the prefix's directory.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | An error: no match, line number out of range, invalid pattern or option, unreadable input, or a file that cannot be written. Unless -k the files created are removed. |

# ENVIRONMENT

None. Locale variables are ignored; behaviour is that of the C locale.

# FILES

xx00, xx01, ...
: Default output files. Existing files of those names are overwritten.

# EXAMPLES

Split a document at every heading line (`doc.txt` is `head`, `## one`, `a`, `b`, `## two`, `c`, `## three`, `d`, `e`):

    $ csplit doc.txt '/^##/' '{*}'
    5
    11
    9
    13
    $ ls
    doc.txt  xx00  xx01  xx02  xx03

Quiet, drop the heading lines, drop empty pieces:

    csplit -q --suppress-matched -z doc.txt '/^##/' '{*}'

Split at lines 3 and 5, custom prefix and three digits:

    $ csplit -s -f part- -n 3 doc.txt 3 5
    $ ls part-*
    part-000  part-001  part-002

Skip everything before the first heading with `%...%`, then split:

    $ csplit doc.txt '%^##%' '/^##/' '{*}'
    11
    9
    13

Offsets: end the first piece one line before the "two" heading, the next one line after "three":

    csplit doc.txt '/two/-1' '/three/+1'

Hexadecimal numbers with a name template; `{1}` repeats the line-number pattern once more (a line-number pattern repeats at the same distance again: splits before lines 3 and 6; the pieces are out00.part, out01.part, out02.part):

    csplit -b '%02x.part' -f out doc.txt 3 '{1}'

A pattern that does not match, and keeping the files that were made:

    $ csplit doc.txt '/zzz/'
    38
    csplit: '/zzz/': match not found
    $ ls            # xx00 was removed
    doc.txt
    $ csplit -k doc.txt '/^##/' '{9}'
    5
    11
    9
    csplit: '/^##/': match not found on repetition 3
    $ ls
    doc.txt  xx00  xx01  xx02  xx03

# DIAGNOSTICS

csplit: 'PATTERN': match not found
: The expression never matches in the rest of the input. Test it with `grep -n PATTERN FILE`. The sizes printed before this line show the output that was removed (unless -k).

csplit: 'PATTERN': match not found on repetition N
: A `{N}` count was larger than the number of matches; use `{*}` to accept any number.

csplit: 'N': line number out of range
: The line number is past the end of the input (or an offset moved the split before line 1). `csplit: '2': line number out of range on repetition 4` for a repeated number.

csplit: line number 'N' is smaller than preceding line number, M
: Line-number patterns must increase.

csplit: 0: line number must be greater than zero
: A pattern `0`.

csplit: missing operand after 'FILE' / csplit: 'X': invalid pattern
: No pattern, or an unrecognised one (`{*}` first, `foo`). `csplit: '{x'}: integer required between '{' and '}'` for a bad repeat count.

csplit: cannot open 'FILE' for reading: No such file or directory
: Input missing.

csplit: PREFIXNN: No such file or directory
: The prefix directory does not exist.

csplit: invalid number: 'x'
: -n needs a number.

csplit: line number 'N' is smaller than preceding line number, M / missing % conversion specification in suffix
: See -b.

# TROUBLESHOOTING

Output files disappeared
: An error occurred and -k was not given; csplit cleans up. Re-run with -k to inspect.

Heading lines are in the next file, not the previous one
: A matching line always begins the next piece. Use an offset (`/re/+1`) or `--suppress-matched` to change that.

Not enough pieces with {N}
: `{N}` means N more repetitions after the first. Use `{*}` for all.

Files named xx00.. already exist
: They are overwritten. Choose `-f` in an empty directory.

Out of memory on a huge file
: csplit reads the whole input into memory; use split(1) or awk for very large files.

# SEE ALSO

split(1), awk(1), grep(1), sed(1), head(1), tail(1), docs/compatibility/csplit.md, docs/architecture.md

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/csplit --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "csplit invocation" (`info '(coreutils) csplit invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/csplit-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), csplit, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/csplit.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_csplit.sh`).

See docs/compatibility/csplit.md for details.

# LIMITATIONS

- The whole input is read into memory before splitting.
- A `--digits` value, field width or precision above 1048576 is "memory exhausted". GNU says that from 2147483647 on, or when it cannot allocate the name; below that, such a name is too long to create anyway.
- `--help` omits the "GNU coreutils online help" footer.

# VERSION

This manual describes util-core 0.7.0.
