# NAME

comm - compare two sorted files line by line

# SYNOPSIS

    comm [-123z] [--check-order | --nocheck-order] [--output-delimiter=STR] [--total] FILE1 FILE2
    comm --help | --version

# DESCRIPTION

**comm** reads two files that are already sorted and prints three columns: lines only in FILE1, lines only in FILE2, and lines in both. It is the tool for "set difference", "set intersection", "lines in A but not in B", "common lines of two files" and "compare two lists". It walks both files once in lock step (a merge), so it uses almost no memory and works on huge sorted lists.

Both inputs must be sorted bytewise, as `LC_ALL=C sort` would sort them. If they are not, comm complains (see **--check-order**) and its columns are not meaningful. Use `sort` first, or process substitution in shells that have it: `comm <(sort a) <(sort b)`.

    FILE1 sorted ----+                      col 1: only in FILE1
                      +--> merge compare --> col 2: only in FILE2   (TAB-indented)
    FILE2 sorted ----+                      col 3: in both          (2 TABs)

# CONVENTIONS

FILE1 and FILE2 are file names; either may be `-` for standard input (not both). `--` ends options. Long options may be abbreviated to a unique prefix.

# OPTIONS

-1
: Do not print column 1 (lines only in FILE1).

-2
: Do not print column 2 (lines only in FILE2).

-3
: Do not print column 3 (lines in both).

Options may be combined: `-12` prints only common lines (intersection), `-23` only lines unique to FILE1 (FILE1 minus FILE2), `-13` only lines that are in exactly one file (symmetric difference, though FILE2-only lines are indented), `-123` prints nothing (but see **--total**).

Column indentation: a column is indented by one separator for every *earlier column that is still shown*. So with no suppression column 2 has one TAB and column 3 two; with **-1** column 2 has no TAB and column 3 one.

--check-order
: Verify that each input is sorted and stop at once on the first disorder in either file, with exit status 1.

--nocheck-order
: Never check the order; unsorted input just yields odd-looking output and exit status 0.

Without either option (default), comm checks lazily: disorder is reported only if an unpairable line (one that appears in just one file) has been seen, once per file, and processing continues to the end. Then `comm: input is not in sorted order` is printed and exit status is 1.

--output-delimiter=STR
: Use STR instead of TAB between columns. An empty STR means a single NUL byte. Giving two different delimiters is an error (`multiple output delimiters specified`).

--total
: After the data, print one summary line: the three counts separated by the delimiter, then the word `total` (`1<TAB>1<TAB>2<TAB>total`). The counts cover all lines even when columns are suppressed.

-z, --zero-terminated
: Lines end with NUL instead of newline, on input and output (pairs with `sort -z`, `find -print0`).

--help, --version
: Print help or version, exit 0, to standard output.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

## Option interactions and precedence

* **--check-order** and **--nocheck-order**: the last one given wins.
* Suppression options only hide output; they do not change the comparison, the disorder checks or the **--total** counts.
* **-z** changes the line terminator of input, output and the **--total** line.

# OPERANDS

FILE1, FILE2
: Exactly two operands are required. Missing: `comm: missing operand after 'c1'`; a third: `comm: extra operand 'c1'`. `-` is standard input; naming it twice reads everything as FILE1 and leaves FILE2 empty. A directory gives `comm: DIR: Is a directory`.

# INPUT

Lines are compared as raw bytes; the last line may lack a newline (it is printed with one). Duplicates are paired one-to-one: if FILE1 has `x` twice and FILE2 once, one `x` goes to column 3 and one to column 1.

# OUTPUT

Standard output
: Columns as described above, in merged order, streamed as comparison proceeds.

Standard error
: `comm:` diagnostics. The disorder message is flushed after the output that precedes it.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success (differences between the files do not change the status). |
| 1 | Invalid usage, unreadable input, a read error, or disorder found in an input. |

# ENVIRONMENT

None. Locale variables are ignored; comparison is bytewise.

# EXAMPLES

Given `c1` = apple banana cherry and `c2` = banana cherry date:

    $ comm c1 c2 | cat -A          # cat -A shows TABs as ^I
    apple$
    ^I^Ibanana$
    ^I^Icherry$
    ^Idate$

apple is column 1 (only in c1), banana and cherry are column 3 (two TABs), date is column 2 (one TAB).

    $ comm -12 c1 c2        # common lines (intersection)
    banana
    cherry
    $ comm -23 c1 c2        # only in c1 (c1 minus c2)
    apple
    $ comm -13 c1 c2        # only in c2
    date
    $ comm -3 --output-delimiter=: c1 c2
    apple
    :date
    $ comm --total c1 c2 | tail -1 | cat -A
    1^I1^I2^Itotal$

Compare unsorted files without temporary files (bash/zsh):

    comm -12 <(sort a.txt) <(sort b.txt)

POSIX sh version:

    sort a.txt > /tmp/a.s; sort b.txt > /tmp/b.s; comm -23 /tmp/a.s /tmp/b.s

Which lines of a list are missing from a reference list, with NUL-separated names:

    comm -z -23 wanted.sorted installed.sorted

# DIAGNOSTICS

comm: file 1 is not in sorted order
: FILE1 (or `file 2`) has a line smaller than the one before it. In default mode comm keeps going and ends with `comm: input is not in sorted order` and exit 1. Fix: `LC_ALL=C sort` the file, or pass **--nocheck-order** if you know what you are doing.

comm: input is not in sorted order
: Final summary after one or more per-file disorder messages.

comm: missing operand / missing operand after 'FILE1'
: Two file names are required. Followed by `Try 'comm --help' for more information.`

comm: extra operand 'FILE'
: More than two operands.

comm: nosuch: No such file or directory
: Input cannot be opened (also `Permission denied`). Exit 1, nothing is printed.

comm: multiple output delimiters specified
: **--output-delimiter** given twice with different values.

comm: read error
: An I/O error while reading; output so far is kept.

# CAVEATS

* Sort order matters: a file sorted with `sort` in a UTF-8 locale on GNU systems may not be in the bytewise order comm expects. Use `LC_ALL=C sort` for both inputs, even though util-core sort is always bytewise.
* `comm -12 --total` still prints counts for all three columns after the common lines.

# TROUBLESHOOTING

Everything shows up in columns 1 and 2, nothing in 3
: The inputs differ in line endings (CRLF), trailing blanks, or are sorted differently. Compare with `cat -A`.

`comm: file 2 is not in sorted order`
: Sort FILE2 the same way as FILE1.

Output columns are hard to read
: Use `--output-delimiter='|'` or suppress columns with **-1/-2/-3**.

# SEE ALSO

sort(1), uniq(1), join(1), diff(1), cmp(1), docs/compatibility/comm.md, docs/architecture.md

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/comm --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-06: the GNU manual node "comm invocation" (`info '(coreutils) comm invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/comm-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), comm, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/comm.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_comm.sh`).

See docs/compatibility/comm.md for details.

# LIMITATIONS

- Comparison is bytewise (C locale); LC_COLLATE is not consulted.
- `--help` text and diagnostic quoting are ASCII; wording follows GNU 9.7.
- `-z` and `--total` are GNU extensions; POSIX specifies only `-1 -2 -3`.


# VERSION

This manual describes util-core 0.6.3.
