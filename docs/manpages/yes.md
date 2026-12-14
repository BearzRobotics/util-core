# NAME

yes - repeatedly output a line (default "y") until killed or the pipe closes

# SYNOPSIS

    yes [STRING]...
    yes -- [STRING]...
    yes --help
    yes --version

# DESCRIPTION

**yes** writes a line of text to standard output over and over, as fast as the reader consumes it. With no operands the line is `y`. With operands, the operands are joined with single spaces and that text, plus a newline, is the line. It never stops on its own: it ends when the process is killed or when a write fails, normally because the reader at the other end of a pipe exited.

The classic use is to answer prompts automatically: `yes | some-installer` feeds "y" to every confirmation question. It is also a convenient generator of endless test data (`yes | head -n 1000000`) and a quick way to produce CPU or pipe load.

To make this fast the line is repeated inside an 8192-byte buffer and the buffer is handed to the operating system with a single large write. A line longer than 4096 bytes is written one line per write call. Output is not line buffered: the reader may see a partial last line if it stops reading in the middle of a buffer.

# OPTIONS

--help
: Print usage to standard output and exit 0. Recognised only as the sole argument; `yes --help x` is an error.

--version
: Print version information to standard output and exit 0. Sole argument only.

--
: If it is the first operand, end option processing. The remaining operands are used as the text. Use it to print text that starts with a dash, for example `yes -- -n`.

Other arguments that start with `-` and have more than one character (`-n`, `-x`, `--bogus`) are rejected. Only the first operand is examined: `yes a -n` prints `a -n`. A single `-` is ordinary text. Abbreviations like `--ver` are not accepted.

# OPERANDS

STRING...
: Zero or more words. They are not interpreted (no escape sequences, no expansion), so `yes '\n'` prints a backslash and an n. Joined by one space regardless of their original quoting; an empty operand `''` contributes an empty word (`yes ''` prints empty lines, `yes '' ''` prints a line with a single space).

# INPUT

Standard input is never read.

# OUTPUT

Standard output receives the line forever. Bytes are copied verbatim, so non-UTF-8 operands are passed through unchanged. Standard error is used only for diagnostics.

When the reader closes the pipe the process is normally ended by SIGPIPE (a shell shows status 141); where SIGPIPE is ignored the failed write is reported as an error and the status is 1.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | **--help** or **--version** printed. |
| 1 | Invalid option, out of memory, or a write error such as a full disk or a closed output. |
| 141 | (reported by shells, not by yes) killed by SIGPIPE when the reader of a pipe exited. This is the normal way `yes | head` ends. |

# ENVIRONMENT

No environment variable is consulted.

# EXAMPLES

Answer "y" to every question of a prompting command (destructive if the command is, so check what it will ask first):

    yes | rm -ri old-directory

Feed the word "no" instead:

    yes no | some-command

Generate 5 test lines and see the join rule:

    yes alpha beta | head -n 5

A dash-prefixed line:

    yes -- -n | head -n 2

Make a file of 100000 identical lines (always bound the output):

    yes 'line of padding text' | head -n 100000 > pad.txt

Endless output in a test must be bounded in memory and time:

    ( ulimit -v 2000000; timeout 2 yes | wc -c )

# DIAGNOSTICS

yes: invalid option -- 'n'
: An operand like `-n` was given first. Put `--` before it: `yes -- -n`. Status 1.

yes: invalid option -- '-'
: A long-looking unknown option such as `--bogus` was given first. Note the message names the character `-`, not the whole option; the cause is the same, use `--` before text that begins with a dash.

yes: standard output: No space left on device
: The destination is full or closed (for example `yes >/dev/full`). Status 1. For a closed pipe the process is usually killed by SIGPIPE before it can print anything.

yes: out of memory
: The operands are too large to assemble into one line. Status 1.

# TROUBLESHOOTING

"yes ran forever and filled my disk."
: It does exactly that when redirected to a file. Always pipe through `head`, `timeout`, or limit with `ulimit -f`.

"The prompting program does not accept the input."
: Some programs read answers from the terminal (/dev/tty) rather than standard input; piping `yes` has no effect on them. Look for a "--yes" or "--assume-yes" option instead.

"Exit status of a pipeline with yes is 141."
: That is SIGPIPE from the early-exiting reader, not a failure of yes. In a script with `pipefail` append `|| true` or use `head` as the final stage.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/yes --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "yes invocation" (`info '(coreutils) yes invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/yes-invocation.html). POSIX does not specify `yes`. Behaviour was also checked by differential tests against the GNU binary (`sh test/test_yes.sh`).

See docs/compatibility/yes.md for details.

# LIMITATIONS

- Any other argument starting with - is rejected as an invalid option (matches the system yes here; GNU yes treats only --help/--version specially, so this may differ from GNU).
- On a closed pipe the process exits 1 after a failed write; whether the shell sees SIGPIPE depends on the runtime.

# SEE ALSO

true(1), head(1), timeout(1), printf(1), docs/compatibility/yes.md

# VERSION

This manual describes util-core 0.6.3.
