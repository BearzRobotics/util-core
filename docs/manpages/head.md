# NAME

head - output the first part of files (first lines, first bytes, all but the last lines)

# SYNOPSIS

    head [-qvz] [-c [-]NUM | -n [-]NUM] [FILE]...
    head -NUM[bkm][cqv] [FILE]...
    head --json-in [OPTION]... < RECORDS
    head --help | --version

# DESCRIPTION

head prints the beginning of each FILE (or of standard input): the first 10 lines by default. Use it to peek at a file, to take a sample, or, with a negative count, to drop the end of a file (all but the last N lines).

With more than one FILE each part is preceded by a header `==> NAME <==` and parts are separated by a blank line. Standard input is called `standard input` in the header.

head stops reading as soon as it has what it needs, so `producer | head -n 1` ends quickly, and on a seekable standard input the file offset is left just after the part that was printed (so `{ head -n 1; cat; } < file` works for regular files).

# CONVENTIONS

NUM is a decimal number with an optional multiplier suffix: b (512), kB (1000), K (1024), MB, M, GB, G, T, P, E, Z, Y, R, Q and their KiB style forms, as in GNU. Values too large for the machine are accepted and mean "everything" (`-n 99999999999999999999999` prints the whole file). `-` as a FILE is standard input. `--` ends options.

# OPTIONS

-c, --bytes=[-]NUM
: Print the first NUM bytes; with a leading `-`, all but the last NUM bytes. Bytes are counted, not characters, so a multibyte character can be cut in the middle. `-c 1b` is 512 bytes.

-n, --lines=[-]NUM
: Print the first NUM lines (default 10); with a leading `-`, all but the last NUM lines. `-n 0` prints nothing and exits with status 0. A line is the bytes up to a newline (or NUL with -z); the last line may lack its newline and is printed as it is.

-q, --quiet, --silent
: Never print file name headers.

-v, --verbose
: Always print file name headers, even for one file (`==> standard input <==` for stdin).

-z, --zero-terminated
: Lines end with NUL instead of newline. Input with no NUL is a single line.

--help, --version
: Print help or version and exit.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

Option interactions and precedence

`-c` and `-n` replace each other: the last one given wins (`head -c 1 -n 1 f` prints one line). `-q` and `-v` replace each other the same way. The obsolete form `-NUM` (for example `head -3`) means `-n NUM` and must be the first option; it may carry the suffixes shown in the synopsis (`-2q`, `-5c`).

```text
 -n 3        -n -3
 [1][2][3]4 5 6 7     1 2 3 4[5][6][7]       (7-line input)
  printed             printed = all but the last 3
```

# OPERANDS

FILE
: Files to read; `-` is standard input; none means standard input. A file that cannot be opened is reported and skipped.

# INPUT

Input is bytes. For `-n N` and `-c N` only the needed prefix is read. For `-n -N` and `-c -N` head must keep the last N lines or bytes in memory (as GNU does for non-seekable input), so a large N on a large pipe uses much memory. When everything is held back and nothing is written, a seekable standard input is left where it was.

# OUTPUT

Standard output
: The selected data, unchanged; headers `==> NAME <==` for several files.

Standard error
: Diagnostics prefixed `head: `.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | All files processed. |
| 1 | Invalid usage, or a file could not be opened or read, or a write failed. |

# ENVIRONMENT

None. Locale variables are ignored; counting is by bytes.

# EXAMPLES

First lines and a sample of several files with headers:

    $ head -n 3 n.txt a.txt
    ==> n.txt <==
    1
    2
    3

    ==> a.txt <==
    one
    two
    (blank line)

Drop the last 18 lines of a 20-line file (prints 1 and 2):

    head -n -18 n.txt

First 5 bytes and everything except the last 3 bytes:

    $ head -c 5 a.txt | od -c
    0000000   o   n   e  \n   t
    $ head -c -3 b.txt          # b.txt is "alpha\nbeta"
    alpha
    b

No headers with several files, headers forced for one:

    head -q -n1 n.txt a.txt
    head -v -n1 n.txt

Standard input, using the name `-` among files:

    $ echo hi | head -v -n1 - b.txt
    ==> standard input <==
    hi

    ==> b.txt <==
    alpha

First 10 NUL-terminated names:

    find . -print0 | head -z -n 10 | xargs -0 ls -ld

Piping a very long producer is safe: head ends the pipeline.

    yes | head -n 3

# DIAGNOSTICS

head: cannot open 'FILE' for reading: No such file or directory
: Missing file, or `Permission denied`, as for any open failure. Status 1; the other files are still shown.

head: invalid number of lines: 'x'
: The count to -n is not a number. The same for bytes: `head: invalid number of bytes: 'x'`. Status 1.

head: error reading 'DIR': Is a directory
: A directory operand. Status 1.

head: write error: ...
: Standard output failed (disk full, `/dev/full`). Status 1.

# TROUBLESHOOTING

head shows nothing with `-n -5`
: The file has 5 lines or fewer; everything is "the last 5".

Headers appear when I did not want them
: More than one FILE was given (also via `--json-in`). Add `-q`.

Characters are cut in half
: `-c` counts bytes. Use `-n` for whole lines, or cut(1) in a UTF-8 aware tool.

`head -3 file` and `head file -3`
: The obsolete `-NUM` must be the first argument. Write `-n 3` in scripts.

# SEE ALSO

tail(1), cat(1), cut(1), split(1), csplit(1), docs/compatibility/head.md, docs/architecture.md

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/head --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "head invocation" (`info '(coreutils) head invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/head-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), head, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/head.html. Behaviour was also checked by differential tests against the GNU binary (`sh test/test_head.sh`). Where POSIX and GNU differ, the text below says which one we follow.

See docs/compatibility/head.md for details.

# LIMITATIONS

- `-c -N` / `-n -N` hold the last N items in memory (as GNU does for non-seekable input).
- When they hold back everything, so that nothing is written, a seekable standard input is left where it was (GNU may leave it one read buffer further on).
- `--help` text is shorter than GNU's; diagnostics use ASCII quotes (GNU uses curly quotes in UTF-8 locales).
- Multibyte characters are not interpreted: -c counts bytes and lines are split on a single delimiter byte, as in GNU.
- Windows and macOS untested.

# VERSION

This manual describes util-core 0.6.3.
