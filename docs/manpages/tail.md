# NAME

tail - output the last part of files

# SYNOPSIS

    tail [-qvz] [-c [+]NUM | -n [+]NUM] [-f] [-s SECONDS] [--pid=PID] [FILE]...
    tail -NUM[bcl][f] [FILE]...
    tail --help | --version

# OPTIONS

-c, --bytes=[+]NUM
: Output the last NUM bytes; with `+`, start at byte NUM.

-n, --lines=[+]NUM
: Output the last NUM lines (default 10); with `+`, start at line NUM.

-f, --follow[=descriptor]
: Keep reading data appended to regular files (polling). As in GNU, following also ends when standard output is a pipe or socket whose reader has closed it (Linux and other POSIX systems; elsewhere only the next write notices).

-s, --sleep-interval=N
: With -f, seconds between polls (default 1).

--pid=PID
: With -f, stop after process PID has exited.

-q, --quiet, --silent
: Never print file name headers.

-v, --verbose
: Always print file name headers.

-z, --zero-terminated
: Lines end with NUL instead of newline.

-F, --follow=name, --retry
: Follow by name: report removal, replacement, truncation and re-creation (polling every -s seconds); -F is --follow=name --retry.

--max-unchanged-stats=N
: Accepted and checked, with no effect: when following by name the name is looked at again at every poll.

--debug
: Say which method following uses (polling).

--help, --version
: Print help or version and exit.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | Invalid usage, or a file could not be opened or read. |


# ENVIRONMENT

none

# STANDARD STREAMS

Normal output goes to standard output; diagnostics go to standard error prefixed with the command name.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/tail --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "tail invocation" (`info '(coreutils) tail invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/tail-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), tail, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/tail.html. Behaviour was also checked by differential tests against the GNU binary (`sh test/test_tail.sh`). Where POSIX and GNU differ, the text below says which one we follow.

See docs/compatibility/tail.md for details.

# LIMITATIONS

- Following is done by polling, not inotify, so changes that happen and revert between two polls are not reported; GNU's inotify mode additionally says `has been replaced` instead of `has become inaccessible`/`has appeared` when a file that only just appeared is deleted and re-created.
- -f is polling only (no inotify); it follows regular files only, whereas GNU also follows FIFOs. -f is ignored for pipes on standard input, as in the manual.
- The obsolete `tail +5` form is treated as a file name (GNU's default since POSIX 2001); POSIX `-r` is not supported (GNU has none).
- `--help` text is shorter than GNU's; ASCII quotes in diagnostics.

# SEE ALSO

docs/compatibility/tail.md, docs/architecture.md

# VERSION

This manual describes util-core 0.5.0.

