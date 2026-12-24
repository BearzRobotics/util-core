# NAME

tee - read from standard input and write to standard output and files (duplicate a stream, save and pass on)

# SYNOPSIS

    tee [-aip] [--output-error[=MODE]] [FILE]...
    tee --help | --version

# DESCRIPTION

tee copies standard input to standard output and, at the same time, to every FILE. It is a T junction in a pipeline: use it to save an intermediate result while the pipeline continues, to log a command's output while still seeing it, or, with `sudo`, to write a file you cannot write as yourself (`... | sudo tee /etc/file`).

```text
            +--> standard output --> next command
 stdin --> tee
            +--> FILE1
            +--> FILE2 ...
```

Files are created if they do not exist and are truncated if they do, before any input is read, unless `-a` is given.

# CONVENTIONS

FILE operands are paths. `-` is not special: `tee -` writes a file named `-` (use `./-` to be clear). A file named twice is opened twice and both opens write (with -a the data appears twice, as seen with `tee -a f f`). `--` ends options.

# OPTIONS

-a, --append
: Append to files (opened with O_APPEND) instead of truncating. The files are created if missing.

-i, --ignore-interrupts
: Ignore SIGINT, so that Ctrl-C stops the producer but tee still copies what is already in the pipe.

-p
: Same as --output-error=warn-nopipe.

--output-error[=MODE]
: MODE is warn, warn-nopipe (default for the option), exit or exit-nopipe. Without the option SIGPIPE stays as tee was started with it, normally the default action; if it was ignored, an output whose reader has gone is dropped without a diagnostic and does not change the exit status. With a MODE, write errors to an output are handled as follows: `warn` diagnoses every failing output and goes on with the others; `warn-nopipe` the same but a broken pipe is not diagnosed; `exit` diagnoses the first failure and stops; `exit-nopipe` stops on any failure except a broken pipe. An invalid MODE lists the valid ones (`tee: invalid argument 'bad' for '--output-error'`).

--help, --version
: Print help or version and exit.

Option interactions and precedence

`-p` is the same as `--output-error=warn-nopipe`. Short options may be clustered (`-ai`). Failure to open one FILE does not prevent the others from being written.

# OPERANDS

FILE
: Zero or more output files. With no FILE tee just copies to standard output. If a FILE cannot be opened the diagnostic is printed, tee carries on with the remaining outputs and the final status is 1.

# INPUT

Standard input only, as bytes, with no line processing. Data is passed on as it arrives, so interactive use shows each line immediately.

# OUTPUT

Standard output
: An exact copy of the input.

Standard error
: Diagnostics `tee: NAME: reason`, NAME quoted when a shell would need it. A write failure on standard output is `tee: 'standard output': reason`; a failure reading the input is `tee: read error: reason`.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Input copied to every output. |
| 1 | Any open, read or write failure, or invalid usage. |

When tee is killed by SIGPIPE (the default when the reader of standard output goes away) the shell reports 141 and the files hold only the data written so far.

# ENVIRONMENT

None. SIGINT and SIGPIPE dispositions are as described under -i and --output-error.

# EXAMPLES

Save and show:

    make 2>&1 | tee build.log

Append instead of truncate:

    echo more | tee -a build.log

Write to a root-owned file:

    echo 'setting=1' | sudo tee /etc/example.conf > /dev/null

Send one stream to several files, discarding the pass-through:

    $ echo hi | tee t1 t2 >/dev/null; cat t1 t2
    hi
    hi

Keep writing the files when the reader of the pipe stops early (otherwise tee dies on SIGPIPE and the file is short):

    $ yes | head -c 300000 | tee -p out | head -1
    y
    $ wc -c < out
    300000

The same without `-p` stops after the first buffer (observed: 65536 bytes in the file), and `--output-error=exit` stops with a message after the broken pipe (observed: 131072 bytes):

    tee: 'standard output': Broken pipe

Failure to open one output does not stop the others (status 1):

    $ echo x | tee /nonexistent/zz t3
    tee: /nonexistent/zz: No such file or directory
    x
    $ echo $?
    1

# DIAGNOSTICS

tee: FILE: No such file or directory / Permission denied / Is a directory
: The output cannot be opened. The other outputs still receive data; status 1. Fix the path or permissions (`ls -ld`).

tee: 'standard output': Broken pipe
: The next command in the pipeline exited. Only visible with `--output-error=warn` or `exit` (or when SIGPIPE is ignored with a mode set).

tee: 'standard output': No space left on device
: The output (`> /dev/full` or a full disk) failed. Status 1.

tee: invalid option -- 'z' / tee: invalid argument 'bad' for '--output-error'
: Usage error; `Try 'tee --help' for more information.` follows. Status 1.

# TROUBLESHOOTING

The file is shorter than the data
: Another command in the pipeline closed early and SIGPIPE killed tee. Use `-p`, or `--output-error=warn`.

`sudo tee` prints the data to my terminal
: tee always copies to standard output. Redirect it to /dev/null.

Output is delayed
: tee passes data on as soon as it reads it; the delay is in the producer, which buffers when not writing to a terminal.

Two tee commands overwrite each other
: They were started on the same FILE without -a; each truncates it and writes from offset 0 (or append with -a).

# SEE ALSO

cat(1), dd(1), script(1), docs/compatibility/tee.md, docs/architecture.md

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/tee --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "tee invocation" (`info '(coreutils) tee invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/tee-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), tee, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/tee.html. Behaviour was also checked by differential tests against the GNU binary (`sh test/test_tee.sh`). Where POSIX and GNU differ, the text below says which one we follow.

See docs/compatibility/tee.md for details.

# LIMITATIONS

- `-a` is POSIX-only for now (Windows reports an error).
- In --output-error modes the process stops when no output remains open; the exact diagnostic order for several simultaneous failures was not compared exhaustively.
- Processing of 13 or more file operands is supported (POSIX minimum) but not tested beyond a few.

# VERSION

This manual describes util-core 0.7.0.
