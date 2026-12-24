# NAME

tac - concatenate and print files in reverse (last line first)

# SYNOPSIS

    tac [-br] [-s SEPARATOR] [FILE]...
    tac --json-in [-br] [-s SEPARATOR] < RECORDS
    tac --help | --version

# DESCRIPTION

tac copies each FILE (or standard input) to standard output with the records in reverse order: the last record comes out first. It is cat(1) read backwards. Use it to see the newest entry of an append-only log first, to reverse the order of a list, or to process the lines of a file from the bottom up.

A record is the text up to and including a separator. The separator is a newline unless `-s` or `-r` says otherwise. Each FILE is reversed on its own and the results are written one after the other in operand order: `tac a b` prints a reversed, then b reversed, not the two files joined and reversed. The characters inside a record keep their order.

# CONVENTIONS

FILE `-` is standard input; with no FILE standard input is read. `--` ends options. STRING is taken literally unless `-r` is given. Separators are bytes: no locale or multibyte handling.

```text
input file:     one \n two \n three \n
records:       [one\n] [two\n] [three\n]
output:         three\n two\n one\n
```

# OPTIONS

-b, --before
: The separator is attached to the beginning of the record that follows it, instead of the end of the record before it. With `-s,` the input `a,b,c,` is read as `a` `,b` `,c` `,` and written `,,c,ba`; without -b it is `a,` `b,` `c,` written `c,b,a,`. Use -b for text where the separator introduces a record (HTML tags, `>` markers in FASTA).

-s, --separator=STRING
: Use STRING as the record separator (default newline). An empty string means NUL (so `-s ''` reverses NUL-terminated records, as written by `find -print0`). STRING may be several bytes long, and is matched exactly. If the last record lacks a separator it is printed as it is, without adding one, which joins it to the next record: `printf 'a,b,c' | tac -s,` prints `cb,a,`.

-r, --regex
: Interpret the separator as a regular expression, in the Emacs-style syntax GNU tac uses: `+` and `?` are operators, `\(` `\)` group, `\|` alternates, and `^` and `$` match at line boundaries. As in GNU the text is searched from the end, so `[0-9]+` finds each digit of `12` separately. The separator may not be empty (`tac: separator cannot be empty`). Backslash-plus is a literal plus in this syntax, so `-s '[0-9]\+'` finds nothing; write `-s '[0-9]+'`.

--help, --version
: Print help or version and exit with status 0.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

Option interactions and precedence

-s sets the separator and -r says how to read it; -b says on which side it sticks. They combine freely. Options after the operands are accepted (GNU permutation). If -s is given more than once the last one is used.

# OPERANDS

FILE
: Zero or more files. `-` reads standard input. A file that cannot be opened is reported and skipped; the others are still done.

# INPUT

Regular files are read backwards in 64 KiB windows, so memory stays proportional to the window and the longest record. Standard input, pipes and pseudo files whose size reads as 0 (such as files in /proc) are read completely into memory first (a pipe of 1 GiB uses about 1 GiB of RAM). With `-r` every input is read whole. Input is bytes; NUL bytes and invalid UTF-8 are fine.

# OUTPUT

Standard output
: The reversed records. Nothing is written for a file until it has been read (for a pipe, until end-of-file), so `tail -f log | tac` never prints.

Standard error
: Diagnostics prefixed `tac: `.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | All files processed. |
| 1 | A file could not be read, the regular expression or separator is invalid, or invalid usage. |

# ENVIRONMENT

None. Locale variables are ignored.

# EXAMPLES

Show a log newest-first:

    tac /var/log/syslog | less

Reverse a list:

    $ printf '1\n2\n3\n' | tac
    3
    2
    1

A last line without a newline is run into the previous record (the final record is written as is):

    $ tac b.txt a.txt       # b.txt is 'alpha\nbeta' with no final newline
    betaalpha
    ...

Use a comma as the separator, and keep it with the following field with -b:

    $ printf 'a,b,c' | tac -s,
    cb,a,
    $ printf 'a,b,c,' | tac -b -s,
    ,,c,ba

Reverse NUL-terminated records from find:

    find . -name '*.c' -print0 | tac -s '' | xargs -0 ls -l

Separator as regular expression: split on one or more digits (each digit is separate because the search starts from the end):

    $ printf 'a1b22c' | tac -r -s '[0-9]+'
    c2b2a1

Combine standard input and a file:

    $ printf '1\n2\n' | tac - a.txt

Paths from `ls --json`:

    ls --json *.log | tac --json-in

# DIAGNOSTICS

tac: failed to open 'FILE' for reading: No such file or directory
: The operand does not exist or cannot be opened. Status 1; other files are processed. Also appears as `...: Is a directory` and `...: Permission denied`.

tac: separator cannot be empty
: `-r -s ''` was given. Give a pattern. (Without -r an empty string is NUL.)

tac: Unmatched ( or \(
: The `-r` expression is invalid in the Emacs-style syntax. Unmatched `\(` needs a `\)`. Status 1.

# TROUBLESHOOTING

Output lines run together
: The last line of the input had no newline, so it was printed without one and is followed directly by the next record. Add the final newline to the input (`printf '\n' >> file` on a copy) or use `-b`/`-s` consciously.

`tac -s '[0-9]\+'` does nothing
: In GNU's Emacs syntax `+` is the operator and `\+` is a literal plus. Use `[0-9]+`.

Large pipe uses lots of memory
: Pipes cannot be read backwards, so tac keeps everything. Write the data to a file first or filter it with head or tail beforehand.

Nothing appears with `tail -f x | tac`
: tac needs the end of the input. Use `tac x | head`.

# SEE ALSO

cat(1), rev(1), tail(1), sort(1), docs/compatibility/tac.md, docs/architecture.md

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/tac --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "tac invocation" (`info '(coreutils) tac invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/tac-invocation.html). POSIX does not specify `tac`. Behaviour was also checked by differential tests against the GNU binary (`sh test/test_tac.sh`).

See docs/compatibility/tac.md for details.

# LIMITATIONS

- With `-r` every input is read whole into memory. GNU reads in pieces.
- With `-r`, an alternation takes its longest branch only up to 512 bytes past the first one that matches.
- A named regular file is read backwards in 64 KiB windows (memory stays proportional to the window and the longest record). Standard input, pipes and size-0 pseudo files are read fully into memory; GNU spools those to a temporary file.
- Where GNU tac says less about a failure, ours keeps the reason: a directory operand is `read error: Is a directory` (GNU: `read error: Invalid argument`), and a failed write is always `write error: REASON` (GNU sometimes prints `write error` alone).

# VERSION

This manual describes util-core 0.7.0.
