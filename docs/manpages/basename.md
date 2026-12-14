# NAME

basename - strip directory components and an optional suffix from file names

# SYNOPSIS

    basename NAME [SUFFIX]
    basename OPTION... NAME...
    basename --help
    basename --version

# DESCRIPTION

**basename** removes everything up to and including the last `/` from each NAME and prints what is left, the "file name part" of a path. Trailing slashes are ignored first, so `/usr/bin/` gives `bin`. Optionally a SUFFIX (typically a file extension such as `.txt`) is also removed from the end. It is a pure string operation: the file does not need to exist, symbolic links are not followed, and no file system access takes place.

Its companion is dirname(1), which prints the other half. Together they split a path: `dirname /a/b/c.txt` is `/a/b`, `basename /a/b/c.txt` is `c.txt`.

Two calling forms exist:

    basename NAME [SUFFIX]       one name, optional suffix as second operand
    basename -a NAME...          any number of names, no suffix
    basename -s SUFFIX NAME...   any number of names, one suffix (implies -a)

```text
 "/home/amy/report.final.txt"  --strip dirs-->  "report.final.txt"
                               --SUFFIX ".txt"-->  "report.final"

 trailing slashes first:  "dir//sub///"  -->  "sub"
 only slashes:            "///"           -->  "/"
 empty string:            ""              -->  "" (empty line)
```

# OPTIONS

-a, --multiple
: Treat every operand as a NAME (none is a SUFFIX). Without it, a second operand is taken as the suffix and a third operand is an error.

-s SUFFIX, --suffix=SUFFIX
: Remove SUFFIX from the end of each name and imply **-a**. The attached form `-s.c` and the separate forms `-s .c`, `--suffix .c`, `--suffix=.c` are accepted. If given more than once the last one wins.

-z, --zero
: Terminate each output line with a NUL byte instead of a newline. Use with `xargs -0` or `read -d ''` when file names may contain newlines.

--help
: Print usage to standard output and exit 0. Recognised only as the sole argument.

--version
: Print version information and exit 0. Sole argument only.

--
: End of options; later words are operands even if they begin with `-`.

Short options can be bundled (`-az`, `-zs.c`). Long options must be written in full; abbreviations such as `--mult` are rejected. A lone `-` is just a name (basename does not read standard input).

# SUFFIX RULES

* The suffix is removed only if the name ends with it **and** the name is longer than the suffix. A name that is exactly the suffix is returned unchanged (`basename .h .h` prints `.h`).
* The match is literal: no wildcards, no regular expressions, case sensitive. `basename x.tar.gz .gz` gives `x.tar`; to strip several extensions, use `.tar.gz` or run twice.
* The suffix is applied after trailing slashes and directories have been removed, so it is never matched across a `/`.
* An empty suffix removes nothing.

# OPERANDS

NAME
: A path. Empty names produce an empty line. All text is handled as bytes, so non-UTF-8 names are passed through. At least one NAME is required.

SUFFIX
: Only in the two-operand form without **-a**/**-s**.

# OUTPUT

One result per NAME, each followed by a newline (or NUL with **-z**), to standard output in operand order. Because the terminator is part of each result, command substitution `$(basename ...)` strips trailing newlines, which changes names that end in a newline (use **-z**).

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | Missing operand, extra operand, invalid option, option without its argument, or write failure. |

# ENVIRONMENT

No environment variable is consulted (the locale is ignored; bytes are compared literally).

# EXAMPLES

    $ basename /usr/bin/sort
    sort
    $ basename /usr/include/stdio.h .h
    stdio
    $ basename /usr/bin/
    bin
    $ basename ///
    /

Several names, one suffix:

    $ basename -s .c /a/b.c /d/e.c
    b
    e

Several names, no suffix:

    $ basename -a /a/b.c /d/e.c
    b.c
    e.c

Names with spaces (quote them) and a dash-leading name (use `--`):

    $ basename 'a b/c d.txt' .txt
    c d
    $ basename -- -a
    -a

NUL separated output for a safe pipeline:

    basename -z -a ./*.txt | xargs -0 -n1 printf '[%s]\n'

Script idiom, run-time name of the current script:

    prog=$(basename -- "$0")

# DIAGNOSTICS

basename: missing operand
: No NAME given (also `basename -a` alone). Status 1.

basename: extra operand 'c'
: Three or more operands without **-a**. Use **-a** or **-s SUFFIX**. Status 1.

basename: invalid option -- 'x'
: Unknown short option. For names that start with `-`, put `--` first. Status 1.

basename: invalid option -- '--mult'
: Long options must be spelled out in full (`--multiple`). Status 1.

basename: option '-s' requires an argument
: **-s** or **--suffix** was last on the line. Status 1.

# TROUBLESHOOTING

"basename prints the whole path."
: Only `/` is a separator. A Windows-style `dir\file` is one component.

"The suffix was not removed."
: The name is exactly the suffix, the case differs, or the name has trailing spaces or a carriage return (common with names from Windows files). Inspect with `printf '%s' "$name" | od -c`.

"With two files, the second was treated as a suffix."
: Use **-a** for multiple names: `basename -a a/x b/y`.

# DIFFERENCES FROM GNU

Long-option abbreviations are not accepted (GNU accepts unique prefixes). **--help** and **--version** are recognised only as the sole argument, as in GNU.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/basename --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "basename invocation" (`info '(coreutils) basename invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/basename-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), basename, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/basename.html. Behaviour was also checked by differential tests against the GNU binary (`sh test/test_basename.sh`). Where POSIX and GNU differ, the text below says which one we follow.

See docs/compatibility/basename.md for details.

# LIMITATIONS

- Only / is a path separator, including on Windows.
- Abbreviated long options (e.g. --mult) are not accepted.

# SEE ALSO

dirname(1), realpath(1), readlink(1), docs/compatibility/basename.md

# VERSION

This manual describes util-core 0.6.3.
