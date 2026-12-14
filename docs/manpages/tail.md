# NAME

tail - output the last part of files (last lines, last bytes, follow a growing log)

# SYNOPSIS

    tail [-qvz] [-c [+]NUM | -n [+]NUM] [-f] [-s SECONDS] [--pid=PID] [FILE]...
    tail -NUM[bcl][f] [FILE]...
    tail --json-in [OPTION]... < RECORDS
    tail --help | --version

# DESCRIPTION

tail prints the end of each FILE (or of standard input): the last 10 lines by default. With `-n +NUM` or `-c +NUM` it prints from a given line or byte to the end, which is the way to skip a header. With `-f` or `-F` it then keeps running and prints data as it is appended, which is the usual way to watch a log file (follow, watch, "tail -f").

With more than one FILE every part is preceded by `==> NAME <==` and parts are separated by a blank line; standard input is named `standard input`.

Following is done by polling, once per second by default; there is no inotify. It follows regular files only.

# CONVENTIONS

NUM is a decimal number with an optional multiplier suffix (b 512, K 1024, kB 1000, M, MB, G ... as in GNU). A leading `+` changes the meaning from "last NUM" to "starting at NUM" (1-based). `-` as a FILE is standard input. `--` ends options. SECONDS may be fractional (`-s 0.5`).

```text
 tail -n 3          tail -n +3             (7-line input)
 1 2 3 4 [5][6][7]  1 2 [3][4][5][6][7]
 last three         from line 3 on
```

# OPTIONS

-c, --bytes=[+]NUM
: Output the last NUM bytes; with `+`, start at byte NUM. Counts bytes, not characters.

-n, --lines=[+]NUM
: Output the last NUM lines (default 10); with `+`, start at line NUM (`-n +1` is the whole file). `-n 0` prints nothing; `-c 0` as well.

-f, --follow[=descriptor]
: Keep reading data appended to regular files (polling). The file is followed by open file (descriptor): if it is renamed, tail keeps reading the renamed file; if it is truncated, tail says `FILE: file truncated` and starts again at the beginning. As in GNU, following also ends when standard output is a pipe or socket whose reader has closed it (Linux and other POSIX systems; elsewhere only the next write notices).

-s, --sleep-interval=N
: With -f, seconds between polls (default 1). May be fractional. Not a number: `tail: invalid number of seconds: 'x'`.

--pid=PID
: With -f, stop after process PID has exited (use it to stop following a log when the writer exits). Without -f: `tail: warning: PID ignored; --pid=PID is useful only when following`.

-q, --quiet, --silent
: Never print file name headers.

-v, --verbose
: Always print file name headers.

-z, --zero-terminated
: Lines end with NUL instead of newline.

-F, --follow=name, --retry
: Follow by name: report removal, replacement, truncation and re-creation (polling every -s seconds); -F is --follow=name --retry. With `--retry` a file that does not exist yet is waited for (`cannot open ... for reading` is reported once, then `has appeared; following new file`). Use it for logs that are rotated.

--max-unchanged-stats=N
: Accepted and checked, with no effect: when following by name the name is looked at again at every poll.

--debug
: Say which method following uses (polling): `tail: using polling mode`.

--help, --version
: Print help or version and exit.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

Option interactions and precedence

-c and -n replace each other; the last one wins. -q and -v likewise. `-F` equals `--follow=name --retry`; `--retry` alone with `-f` (by descriptor) only retries opening. The obsolete form `-NUM[bcl][f]` must be the only option (`tail -20`, `tail -20f`); combined with others it fails with `tail: option used in invalid context -- 3`. In scripts use `-n 20`. The old `tail +5 file` is not supported: `+5` is taken as a file name (GNU's default under POSIX 2001 rules); write `tail -n +5 file`.

```text
 -f / --follow=descriptor            -F / --follow=name --retry
 follows the open file                follows the path
   rename   -> keeps following new      rename   -> "has become inaccessible",
               name (same file)                      waits for the name
   delete   -> no more data              delete   -> same message, then waits
   truncate -> "file truncated"         re-created -> "has appeared;
                                                       following new file"
```

# OPERANDS

FILE
: Files to read; `-` is standard input; none means standard input. When following, standard input that is a pipe is not followed (`-f` is ignored for it) and `tail -f -` on a terminal or empty input ends with `tail: no files remaining` (status 1) once nothing is followable remains.

# INPUT

For regular files tail seeks to the end and reads backwards, so `tail` on a huge file is fast. Pipes are read through to the end, keeping only the last N lines or bytes in memory. Input is bytes; a last line without a newline is printed without one.

# OUTPUT

Standard output
: The selected part, then, when following, new data as it appears. Headers appear when switching between files while following.

Standard error
: Diagnostics and follow notices prefixed `tail: ` (`file truncated`, `has become inaccessible`, `has appeared;  following new file`, `using polling mode`).

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | Invalid usage, or a file could not be opened or read (also `no files remaining` when following). |

A following tail runs until it is killed (SIGINT, SIGTERM), until the reader of a pipe goes away, or until --pid's process exits.

# ENVIRONMENT

None. Locale variables are ignored.

# EXAMPLES

Last lines, from line 19 to the end, last bytes:

    $ tail -n 3 n.txt          # n.txt holds 1..20
    18
    19
    20
    $ tail -n +19 n.txt
    19
    20
    $ tail -c 4 n.txt | od -c
    0000000  \n   2   0  \n

Skip a CSV header line:

    tail -n +2 data.csv

Watch a log, show the last 20 lines first and stop when the daemon (pid 1234) exits:

    tail -n 20 -f --pid=1234 /var/log/app.log

Follow a rotated log by name, polling twice a second:

    tail -F -s 0.5 /var/log/app.log

A real session (the file is emptied and rewritten while tail follows it):

    $ tail -f tr.log
    1
    2
    3
    4
    5
    tail: tr.log: file truncated
    new

Rotation seen by `tail -F g.log` after `mv g.log g.old` and a new g.log:

    tail: 'g.log' has become inaccessible: No such file or directory
    tail: 'g.log' has appeared;  following new file
    y

Several files with headers, then without:

    tail -n 2 a.txt n.txt
    tail -q -n 2 a.txt n.txt

Take the last line of every command output:

    some-command | tail -n 1

# DIAGNOSTICS

tail: cannot open 'FILE' for reading: No such file or directory
: The file is missing or unreadable (`Permission denied`). Status 1. With -F it is retried.

tail: error reading 'DIR': Is a directory
: A directory operand. Status 1.

tail: invalid number of lines: 'x' (or `invalid number of bytes`)
: The argument of -n or -c is not a number. Status 1.

tail: invalid number of seconds: 'x'
: -s needs a non-negative number.

tail: option used in invalid context -- 3
: The `-NUM` form was combined with other options. Use `-n 3`.

tail: 'FILE' has become inaccessible: ... / has appeared;  following new file
: -F noticed that the name disappeared or was created again.

tail: FILE: file truncated
: The followed file became shorter; tail starts from its beginning again.

tail: no files remaining
: -f was given but nothing can be followed (for instance only a pipe or an empty stdin). Status 1.

# TROUBLESHOOTING

tail -f does not show new lines
: Check that the writer flushes (programs buffer when writing to files), that you follow the right name (rotated logs need -F) and that the poll interval (-s) is not very long. Polling cannot see a change that happens and reverts between two polls.

tail -f stops by itself
: The reader of the pipe closed (`tail -f log | head -1`) or the --pid process ended.

`tail: warning: PID ignored`
: --pid only means something with -f.

Header lines appear in the output
: More than one file was named; add -q.

Following a FIFO or a socket does nothing
: Only regular files are followed (GNU also follows FIFOs).

# SEE ALSO

head(1), cat(1), tac(1), less(1) (`F` follows too), watch(1), docs/compatibility/tail.md, docs/architecture.md

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/tail --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "tail invocation" (`info '(coreutils) tail invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/tail-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), tail, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/tail.html. Behaviour was also checked by differential tests against the GNU binary (`sh test/test_tail.sh`). Where POSIX and GNU differ, the text below says which one we follow.

See docs/compatibility/tail.md for details.

# LIMITATIONS

- Following is done by polling, not inotify, so changes that happen and revert between two polls are not reported; GNU's inotify mode additionally says `has been replaced` instead of `has become inaccessible`/`has appeared` when a file that only just appeared is deleted and re-created.
- -f is polling only (no inotify); it follows regular files only, whereas GNU also follows FIFOs. -f is ignored for pipes on standard input, as in the manual.
- The obsolete `tail +5` form is treated as a file name (GNU's default since POSIX 2001); POSIX `-r` is not supported (GNU has none).
- `--help` text is shorter than GNU's; ASCII quotes in diagnostics.

# VERSION

This manual describes util-core 0.6.3.
