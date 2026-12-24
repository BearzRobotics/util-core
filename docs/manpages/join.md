# NAME

join - join lines of two sorted files on a common field

# SYNOPSIS

    join [OPTION]... FILE1 FILE2
    join --help | --version

# DESCRIPTION

**join** is the relational "equi-join" for text files: for every pair of lines, one from FILE1 and one from FILE2, whose *join field* is equal, it prints one output line made of the join field followed by the remaining fields of both lines. Think of it as a SQL `JOIN` on two flat files, a "lookup", "merge two files by key", "VLOOKUP for the shell" or "combine columns by ID".

Both inputs must be sorted on their join field in bytewise order (the order `LC_ALL=C sort -k FIELD,FIELD` produces). join reads both files once in a merge, so it needs little memory. Unsorted input gives missing matches and a diagnostic.

    FILE1 (sorted on field F1) --+
                                 +--> merge on key --> key f1-rest f2-rest
    FILE2 (sorted on field F2) --+       |
                                         +--> -a/-v: unpairable lines too

When several lines in one file share a key, the result is the cross product of the matching lines of both files.

By default fields are separated by runs of blanks (space, TAB), leading blanks are ignored, and output fields are separated by a single space. With **-t CHAR** the separator is exactly CHAR, is used on output too, and empty fields are significant.

# CONVENTIONS

FIELD is a positive decimal number (first field is 1). FILENUM is 1 or 2. `--` ends options. Long options may be abbreviated.

# OPTIONS

-1 FIELD
: Join on field FIELD of FILE1 (default 1).

-2 FIELD
: Join on field FIELD of FILE2 (default 1).

-j FIELD
: Join on field FIELD of both files; same as `-1 FIELD -2 FIELD`. The obsolete spellings `-j1 FIELD` and `-j2 FIELD` set one file only. Note `-j2` therefore takes the next word as its field number; to join on field 2 write `-j 2`. Giving different fields to **-j** and **-1/-2** is an error (`incompatible join fields 1, 2`).

-a FILENUM
: Besides joined lines, print the unpairable lines of file FILENUM (lines whose key has no match in the other file). May be given twice (`-a1 -a2`, a full outer join).

-v FILENUM
: Like **-a** but print *only* the unpairable lines of FILENUM, no joined lines (an anti-join: "lines of FILE1 with no match in FILE2"). Any **-v** suppresses all joined lines; **-v1 -v2** prints the unpairable lines of both files, and so does **-a1 -v2**.

-e STRING
: Use STRING in place of any empty or missing field in the output (for **-o** lists, unpairable lines in **-a**). Two different **-e** values are an error.

-o FORMAT
: Output exactly the listed fields instead of the default (join field, rest of FILE1, rest of FILE2). FORMAT is a comma- or blank-separated list of `0` (the join field) and `FILENUM.FIELD` such as `1.2` or `2.1`. `auto` takes the field counts from the first line of each file. May be repeated; each adds to the list. Missing fields print as empty or as the **-e** string.

-t CHAR
: Field separator, used for input and output. A one-byte CHAR, or `\0` for NUL; `-t ''` makes each whole line a single field. A longer string is an error (`multi-character tab`). Two different **-t** values are an error (`incompatible tabs`).

-i, --ignore-case
: Compare join fields ignoring ASCII case. The output keeps the case of FILE1's join field.

--header
: Treat the first line of each file as a header: join the two header lines and print them first, without taking part in the key comparison.

--check-order
: Always check that both inputs are sorted and stop at the first disorder.

--nocheck-order
: Never check the order. Unsorted input silently loses matches.

(default)
: Order is checked only once an unpairable line has been seen; disorder is reported once per file, the run goes on, and the final status is 1.

-z, --zero-terminated
: Lines end with NUL instead of newline on input and output. With **-z**, a newline inside a line counts as a blank for field splitting.

--help, --version
: Print help or version, exit 0, to standard output.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

## Option interactions and precedence

* **-j**, **-1**, **-2**: the last setting for a file wins unless it conflicts with an earlier **-j** (then it is an error).
* **-a** adds output; **-v** replaces joined output. With **-o**, the format also applies to unpairable lines (missing fields use **-e**).
* **-t** applies to both files and to the output; without it, output separator is a single space regardless of input blanks.
* **--check-order** / **--nocheck-order**: last one given wins.

# OPERANDS

FILE1, FILE2
: Two files are required. `-` is standard input, but not for both (`join: both files cannot be standard input`). A directory gives `join: read error: Is a directory`. Fewer or more operands: `join: missing operand after 'p'` or `join: extra operand 'x'`.

# INPUT

Lines are split into fields at runs of blanks, or at each CHAR given to **-t**. An empty line has no fields. A line with fewer fields than the join field has an empty key. A missing final newline is tolerated. Bytes are compared as raw bytes; encodings other than ASCII-compatible ones are not interpreted.

# OUTPUT

Standard output
: Joined lines in key order, streamed as the merge advances. Default format: `KEY rest-of-FILE1 rest-of-FILE2`. Unpairable lines (from **-a/-v**) print in their file's own default layout (key first), or according to **-o**.

Standard error
: `join:` diagnostics; the sort-order messages quote the file name and line number: `join: us:2: is not sorted: a y`.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success (no match is not an error). |
| 1 | Usage error, unreadable input, read error, or unsorted input detected. |

# ENVIRONMENT

None. Locale variables are ignored (C locale, bytewise comparison).

# EXAMPLES

Given `p` = `1 alice / 2 bob / 3 carol` and `q` = `1 admin / 3 dev / 4 ops`:

    $ join p q
    1 alice admin
    3 carol dev

Keep unmatched FILE1 lines (left outer join), or only those (anti-join):

    $ join -a1 p q
    1 alice admin
    2 bob
    3 carol dev
    $ join -v1 p q
    2 bob

Full outer join with explicit columns and a placeholder:

    $ join -a1 -a2 -e NONE -o 0,1.2,2.2 p q
    1 alice admin
    2 bob NONE
    3 carol dev
    4 NONE ops

Header line and colon separator:

    $ join -t: --header h1 h2
    id:name:role
    1:al:x
    2:bo:y

Different key columns, sorting on the fly (POSIX sh, no process substitution):

    sort -k2,2 users > users.s
    sort -k1,1 groups > groups.s
    join -1 2 -2 1 users.s groups.s

With bash process substitution and a comma separator:

    join -t, <(sort -t, -k1,1 a.csv) <(sort -t, -k1,1 b.csv)

Cross product when a key repeats: `m1` = `x 1 / y 1`, `m2` = `1 a / 1 b`:

    $ join -1 2 -2 1 m1 m2
    1 x a
    1 x b
    1 y a
    1 y b

# DIAGNOSTICS

join: FILE:N: is not sorted: LINE
: Line N of FILE is out of order on the join field. In default mode it is followed by `join: input is not in sorted order` and exit 1. Fix: sort both inputs on the join field with `LC_ALL=C sort -k F,F`, using the same **-t** and **-b**/**-i** treatment as join, or use **--nocheck-order** to accept missing matches.

join: invalid field number: 'p'
: **-1**, **-2**, **-j** or an **-o** item got a non-number or `0`. A common cause is `-j2` (obsolete spelling) followed by a file name; write `-j 2`.

join: invalid file number: '3'
: **-a/-v** accept only 1 or 2.

join: invalid file number in field spec: '3.1'
: An **-o** item must be `0` or `1.N`/`2.N`.

join: multi-character tab 'ab'
: **-t** needs one byte; use `-t ''` for whole lines.

join: incompatible tabs
: Two different **-t** values.

join: conflicting empty-field replacement strings
: Two different **-e** values.

join: incompatible join fields 1, 2
: **-j** conflicts with **-1/-2**.

join: both files cannot be standard input
: Only one of FILE1, FILE2 may be `-`.

join: nosuch: No such file or directory
: Input missing or unreadable. Exit 1, no output.

join: read error: Is a directory
: A directory was given.

join: missing operand / missing operand after 'FILE1' / extra operand 'FILE'
: Exactly two files are needed, each followed by `Try 'join --help' for more information.`

# CAVEATS

* The files must be sorted *on the join field*, bytewise, not on the whole line, and consistently with **-t** and **-i** (sort with `-f` when using **-i**).
* Default output separates fields with one space, not the input's blanks.
* Cross products can be large when keys repeat.

# TROUBLESHOOTING

No output at all
: The files are probably not sorted on the key, or the key field is wrong. Run with `--check-order` and compare `sort -k F,F`. Check line endings (CR) with `cat -A`.

Fields end up in the wrong order
: Use **-o** to state the layout, for example `-o 0,2.2,1.2`.

CSV with quoted commas gives wrong fields
: join splits at every separator; it does not understand quoting.

Duplicate key blow-up
: Deduplicate with `sort -u -k F,F` first.

# SEE ALSO

sort(1), comm(1), paste(1), cut(1), awk(1), docs/compatibility/join.md, docs/architecture.md

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/join --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "join invocation" (`info '(coreutils) join invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/join-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), join, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/join.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_join.sh`).

See docs/compatibility/join.md for details.

# LIMITATIONS

- Comparison is bytewise (C locale; -i folds ASCII only).
- `--version` prints `join (util-core) 0.1.0`; `--help` is shorter than GNU's.


# VERSION

This manual describes util-core 0.7.0.
