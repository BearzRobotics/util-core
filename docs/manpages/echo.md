# NAME

echo - display a line of text

# SYNOPSIS

    echo [-neE]... [STRING]...
    echo --help
    echo --version

# DESCRIPTION

**echo** writes its arguments to standard output, separated by single spaces and followed by a newline. It is the simplest way to print a message, to create a small file (`echo text > file`), or to feed a one-line input to another command. With **-e** it expands backslash escape sequences (tab, newline, hexadecimal and octal bytes, terminal escape codes). With **-n** the final newline is omitted.

`echo` is also built into every shell, and the built-ins differ from each other and from this program in how they treat `-e`, `-n` and backslashes. This page documents the program (what runs as `/usr/bin/echo`, or from `env`, `find -exec`, `xargs`, `ssh host echo`). For output that must be portable and exact, prefer printf(1).

# OPTIONS

Options are recognised only at the start of the argument list. An argument is an option group if it is `-` followed by one or more of the letters `n`, `e`, `E` and nothing else. Such leading arguments are consumed; the first argument that is not an option group (including `-x`, `--`, or `-nx`) and everything after it is printed literally.

-n
: Do not print the trailing newline.

-e
: Interpret backslash escapes in each STRING (see ESCAPES).

-E
: Do not interpret backslash escapes. This is the default.

Letters can be bundled (`-ne`, `-neE`) or given separately (`-n -e`). For **-e** and **-E**, the last one given wins (`-eE` disables, `-Ee` enables). **-n** can appear any number of times.

--help
: Print usage to standard output, exit 0. Only recognised as the sole argument; `echo --help x` prints `--help x`.

--version
: Print version, exit 0. Sole argument only.

`--` is **not** an end-of-options marker: `echo -- a` prints `-- a`. To print a string that looks like an option, use printf: `printf '%s\n' -n`.

# ESCAPES

With **-e** these sequences are replaced in every STRING:

| Sequence | Result |
|---|---|
| `\\` | a backslash |
| `\a` | alert (BEL, byte 7) |
| `\b` | backspace (8) |
| `\c` | stop: produce no further output at all, not even the newline or later arguments |
| `\e` | escape (27), for terminal colour codes |
| `\f` | form feed (12) |
| `\n` | newline |
| `\r` | carriage return |
| `\t` | horizontal tab |
| `\v` | vertical tab (11) |
| `\0NNN` | the byte with octal value NNN, zero to three octal digits after the 0 (values above 255 wrap modulo 256) |
| `\xHH` | the byte with hexadecimal value HH, one or two digits; with no hex digit the text `\x` is kept |

Any other backslash sequence is printed unchanged, including a trailing lone backslash and `\NNN` without the 0 (`\101` is not `A`; write `\0101`). Escapes are processed per argument; the separator spaces are never escapes. Because the shell also processes backslashes inside double quotes, quote with single quotes: `echo -e 'a\tb'`.

# OPERANDS

STRING
: Any text. Zero operands print only a newline. An empty operand prints an empty word, so `echo '' x` prints ` x`. Arguments are copied as bytes with no encoding conversion; byte values produced by `\x` and `\0` can create invalid UTF-8.

# OUTPUT

Standard output receives the text; standard input is not read. Output is written through an 8 KiB buffer and flushed at exit, so text before a write error is not guaranteed to be visible. The environment variable POSIXLY_CORRECT has no effect.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Text written, or help/version printed. |
| 1 | Write failure (e.g. output to /dev/full or a closed file). |

There is no usage error: unknown options are printed as text.

# ENVIRONMENT

No environment variable is consulted.

# EXAMPLES

    $ echo hello   world
    hello world

The shell removed the extra blanks before echo ran; quote to keep them: `echo 'hello   world'`.

No newline (a prompt or progress text):

    echo -n "Continue? "

Escapes:

    $ echo -e 'col1\tcol2\nrow2'
    col1	col2
    row2
    $ echo -e 'A=\x41 B=\0102'
    A=A B=B

Stop output early with `\c`:

    $ echo -e 'abc\cdef'
    abc

Colour (needs a terminal):

    echo -e '\e[1mbold\e[0m'

Bundled and conflicting options, last of -e/-E wins:

    $ echo -neE 'x\ty'
    x\ty

Things that are printed literally:

    $ echo -x a
    -x a
    $ echo -- a
    -- a

Create a file with exact content:

    echo 'line' > file          # overwrites FILE
    echo 'more' >> file         # appends

# DIAGNOSTICS

echo has no usage errors. The only diagnostic is the write error text from the operating system, for example `echo: write error: No space left on device` and exit status 1.

# TROUBLESHOOTING

"The \n appears literally."
: Escapes are off by default here; use `-e`, or use `printf 'a\nb\n'`. Some shell built-in echos (dash, sh on many systems) interpret escapes without `-e` and print `-e` itself; scripts that need a predictable result should use printf.

"echo -n printed -n."
: The shell built-in or program being used is in XSI mode, or the option was not the first argument. Use printf '%s' instead.

"I need to print -e or -n."
: Use `printf '%s\n' -e` or put another word first: `echo " -e"`.

"My output has odd characters after \x."
: `\xHH` takes at most two hex digits, so `\x41BC` prints `ABC` (the BC are plain letters). If following text starts with hex digits you did not intend, use printf, which has the same limit but a clearer format string: `printf '\x41%s\n' BC`.

# DIFFERENCES FROM GNU

This echo never interprets escapes without **-e**, and POSIXLY_CORRECT does not change that (some GNU/other builds in XSI mode do interpret them by default). Both treat `--` as text. GNU **--help**/**--version** work only as the sole argument, as here.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/echo --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "echo invocation" (`info '(coreutils) echo invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/echo-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), echo, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/echo.html. Behaviour was also checked by differential tests against the GNU binary (`sh test/test_echo.sh`). Where POSIX and GNU differ, the text below says which one we follow.

See docs/compatibility/echo.md for details.

# LIMITATIONS

- POSIXLY_CORRECT / XSI behaviour (where echo interprets escapes by default) is not implemented.
- \\NNN octal without a leading 0 is printed literally.

# SEE ALSO

printf(1), cat(1), yes(1), docs/compatibility/echo.md

# VERSION

This manual describes util-core 0.6.3.
