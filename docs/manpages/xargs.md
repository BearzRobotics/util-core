# NAME

xargs - build and execute command lines from standard input (run a command once per input item or batch)

# SYNOPSIS

    xargs [OPTION]... COMMAND [INITIAL-ARGS]...
    xargs --help | --version

# DESCRIPTION

xargs reads items from standard input (or from a file with `-a`), splits them into arguments, and runs COMMAND with INITIAL-ARGS followed by as many of those arguments as fit on one command line. It is the usual way to turn the output of `find`, `grep -l`, `ls` or any list-producing program into the arguments of another command, avoiding both the shell's argument-length limit ("Argument list too long") and a slow one-process-per-file loop.

By default items are separated by white space (blanks, tabs, newlines); single quotes, double quotes and the backslash protect white space inside an item. This is convenient but unsafe for file names: use `-0` (NUL-separated, matching `find -print0`) or `-d '\n'` for names that may contain spaces, quotes or backslashes.

If the input is empty, COMMAND is still run once with only INITIAL-ARGS, unless `-r` is given. If COMMAND is omitted, `echo` is used.

```text
  stdin / -a FILE
        |
        v
   split into items  --- -0 / -d : exact delimiter, no quoting
        |                (default : blanks and newlines, with ' " \ quoting)
        v
   stop at logical EOF string (-E)         group items:
        |                                   -n  items per command
        v                                   -L  input lines per command
   +----------+      INITIAL-ARGS items     -s  bytes per command
   | batcher  | ----------------------->   -I  one item, substituted
   +----------+                              |
                                             v
                        run COMMAND  (up to -P at once; stdin = /dev/null)
                                             |
                       exit status of children --> xargs exit status (123..127)
```

# CONVENTIONS

An "item" is one argument built from the input. A "line" in -L/-I is one input line; blank lines are ignored. Options of xargs must come before COMMAND; everything after the command name is passed to the command as its own arguments. Sizes (`-s`) are in bytes. Item delimiters under `-d` can be a single character or an escape such as `\n`, `\t`, `\0`, `\\`.

# OPTIONS

Reading and splitting

-0, --null, -d, --delimiter=DELIM
: Items end with NUL or the given character; no quote or backslash processing, and no logical-EOF processing. The last of -0 and -d wins. `-d` takes a single character or a backslash escape (`\n`, `\t`, `\0`, `\x41`, ...). A digit escape that is above 255 or has characters after it, and an unknown escape, are reported as such; a longer string is `Invalid input delimiter specification ab: the delimiter must be either a single character or an escape sequence starting with \`. With `-0`, a trailing item without NUL is still used.

-a, --arg-file=FILE
: Read items from FILE instead of standard input. The commands then get xargs' standard input (without -a theirs is /dev/null). FILE `-` is standard input. A missing file is `xargs: Cannot open input file 'FILE': REASON`, status 1.

-E EOF-STR, -e[EOF-STR], --eof[=EOF-STR]
: Logical end-of-file string: an input item equal to EOF-STR, and everything after it, is ignored. `-E ''` and a bare `-e` (no string) mean there is none. The default is no end-of-file string. Ignored with -0 and -d.

-I R, -i[R], --replace[=R]
: Replace R in the initial arguments with each input line (one command per item). `-i` alone uses `{}`. Input lines are not split at blanks. With an empty R, as in GNU xargs, an empty argument after the command name becomes the input line, and any other argument ends the run with `command too long`. (GNU xargs does not finish when the input item is empty too; this xargs reports the same error.) `-I` runs one command per input line and cancels an earlier `-n` or `-L` (with a warning).

-L N, -l[N], --max-lines[=N]
: At most N non-blank input lines per command (`-l` alone means 1). A line that ends in a blank continues on the next line.

Batching and limits

-n N, --max-args=N, -s N, --max-chars=N, -x, --exit
: Limits on the argument count and command length. `-n N` at most N arguments per command; `-s N` at most N characters per command line (the default is the smaller of 128 KiB and what the system allows, as `--show-limits` reports); with `-x` xargs exits (status 1) if a command line would exceed `-s`, rather than splitting more finely.

-P N, --max-procs=N, --process-slot-var=VAR
: Run up to N commands at once (default 1; `-P 0` runs as many as possible). The slot number (0, 1, ...) of each running command is exported to it in environment variable VAR. Output of parallel commands can interleave.

-r, --no-run-if-empty, --show-limits
: Skip an empty run (do not run COMMAND if the input has no items); print the size limits (environment size, the POSIX limit, the command length actually usable and the buffer size in use) to standard error and carry on.

Interactivity and tracing

-p, --interactive, -t, --verbose, -o, --open-tty
: `-p` prints each command and asks on /dev/tty whether to run it; `-t` prints each command to standard error before running it; `-o` gives the child the terminal (/dev/tty) as standard input instead of /dev/null or xargs' stdin. -p and -o need a controlling terminal: otherwise -p says `xargs: failed to open /dev/tty for reading: No such device or address` (status 1) and -o says `xargs: '/dev/tty': No such device or address` (status 125).

--help, --version
: Print help or version to standard output and exit 0.

Option interactions and precedence

- `-I`, `-L` and `-n` are mutually exclusive: the later one wins and xargs prints a warning such as `xargs: warning: options --max-args and -L are mutually exclusive, ignoring previous --max-args value`. `-I` with a later `-n` likewise.
- `-0` and `-d` replace default splitting entirely: no quoting, no `-E`.
- Without `-x`, xargs makes batches smaller to fit `-s`; with `-x` a batch that would not fit is an error (`argument list too long`).
- `-P N` > 1 with `-n`/`-L` is the usual parallel idiom; with a single batch there is nothing to run in parallel.
- `-t` output goes to standard error before each command, quoting arguments that contain blanks (`echo 'x y'`).
- Options of the form `-eSTR`, `-iR`, `-lN` take their value attached (no space); `-E STR`, `-I R`, `-L N` take it as the next word.

# OPERANDS

COMMAND
: The program to run, searched for in PATH (a name with a slash is used as it is). Default `echo`. A command that cannot be found in PATH is `xargs: NAME: No such file or directory` (status 127).

INITIAL-ARGS
: Arguments placed before the items read from the input. With `-I`, each occurrence of the replace string in them (and in COMMAND) is replaced with the item.

# INPUT

Standard input, or the file of `-a`, read as bytes. In default mode: items end at blanks and newlines; a pair of `'...'` or `"..."` quotes groups text including white space (and may not span lines: `unmatched single quote` or `unmatched double quote` error, status 1); a backslash escapes the next character. Under `-0` or `-d` nothing is special. A NUL byte in default mode cannot be passed to a command: `xargs: WARNING: a NUL character occurred in the input.  It cannot be passed through in the argument list.  Did you mean to use the --null option?` and the item is cut at the NUL. Blank lines are ignored. An error while reading ends xargs with a message and status 1; the whole items read before it still run, a cut-off one does not.

# OUTPUT

Standard output

Whatever the commands print; xargs adds nothing (so output of parallel commands can interleave).

Standard error

Diagnostics prefixed `xargs:`, the `-t` trace lines, the `-p` question (on the terminal), and `--show-limits` text.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success: every command ran and returned 0. |
| 1 | An error occurred in xargs itself (bad option, unmatched quote, argument line too long, unreadable input file, ...). |
| 123 | Some invocation of the command exited with status 1 to 125 (not 255); all invocations still ran. |
| 124 | A command exited with status 255; xargs stopped (`xargs: CMD: exited with status 255; aborting`). |
| 125 | A command was killed by a signal (`xargs: CMD: terminated by signal N`); xargs stopped. |
| 126 | The command was found but could not be run (for example not executable). |
| 127 | The command was not found. |

If input is empty and -r is given, the status is 0. xargs itself stops at the first status 124, 125, 126 or 127; with status 123 it carries on to the end of the input.

# ENVIRONMENT

The environment of xargs is passed unchanged to the commands, plus VAR when `--process-slot-var=VAR` is given. PATH is used to find COMMAND. The size of the environment counts against the command-line limit (it is shown by `--show-limits`). Messages are in English and input is read as bytes; the locale only decides whether `-t` and `-p` show a UTF-8 character as it is or escaped.

# FILES

`/dev/tty` with `-p` and `-o`. The argument file of `-a`. `/proc/PID/limits` is read on Linux to learn the stack limit that bounds the command length.

# EXAMPLES

Basic use

    $ printf 'a b c\nd e\n' | xargs echo
    a b c d e

All items in one command line.

At most two arguments per command

    $ printf 'a b c\nd e\n' | xargs -n2 echo
    a b
    c d
    e

One line per command

    $ printf 'a b c\nd e\n' | xargs -L1 echo
    a b c
    d e

Substitute each line (`-I`)

    $ printf 'a b c\nd e\n' | xargs -I{} echo "<{}>"
    <a b c>
    <d e>

Show what runs (`-t`)

    $ printf 'a b c\nd e\n' | xargs -t echo
    echo a b c d e
    a b c d e

Safe file names with find (spaces and quotes)

    find . -name '*.tmp' -print0 | xargs -0 rm -f --
    find src -type f -print0 | xargs -0 grep -l TODO

(Without `-print0` and `-0`, a name like `a b.txt` is split in two: `ls: cannot access 't/a': No such file or directory`.)

Do nothing if there is nothing to do

    $ : | xargs echo hi
    hi
    $ : | xargs -r echo hi
    $

Stop at a marker line

    $ printf 'a b\nSTOP\nc\n' | xargs -E STOP echo
    a b

Other delimiters

    printf 'a,b,c' | xargs -d, -n1 echo
    printf 'a\0b c\0' | xargs -0 -n1 echo

Parallel with slot numbers

    $ printf '1 2 3 4\n' | xargs -n1 -P2 --process-slot-var=SLOT sh -c 'echo slot $SLOT arg $0' | sort
    slot 0 arg 1
    slot 0 arg 3
    slot 1 arg 2
    slot 1 arg 4

(the pairing of slot and item can differ between runs).

Exit status

    $ printf 'a\n' | xargs sh -c 'exit 3'; echo $?
    123

Command with a fixed final argument (put it after the replace string)

    printf 'a\nb\n' | xargs -I{} cp {} /backup/

Reading from a file; the command keeps the terminal

    xargs -a files.txt -o vi

Limits

    xargs --show-limits </dev/null

# DIAGNOSTICS

xargs: unmatched single quote; by default quotes are special to xargs unless you use the -0 option
: The input has an unbalanced `'` (or `"`: `unmatched double quote`), typically an apostrophe in a file name. Use `-0` or `-d '\n'`. Status 1.

xargs: NAME: No such file or directory
: COMMAND was not found in PATH. Status 127. Check the spelling and `which NAME`.

xargs: /etc/passwd: Permission denied
: The file exists but is not executable. Status 126.

xargs: sh: exited with status 255; aborting
: The command returned 255 (the convention for "stop"). Status 124.

xargs: sh: terminated by signal 9
: The command was killed. Status 125.

xargs: invalid number "x" for -n option, value -1 for -P option should be >= 0
: A bad numeric argument, followed by `Try 'xargs --help' for more information.` Status 1.

xargs: unrecognized option '--foo'
: A bad option. Status 1.

xargs: Cannot open input file 'nofile': No such file or directory
: `-a` file missing. Status 1.

xargs: argument line too long, xargs: cannot fit single argument within argument list size limit
: `-s` is smaller than the command plus one argument. Raise `-s`, or shorten arguments. Status 1.

xargs: argument list too long
: With `-x`, a batch of `-n` arguments does not fit into `-s`. Lower `-n` or raise `-s`. Status 1.

xargs: command too long
: With `-I`, the replaced command is longer than the limit (or `-I ''` with a non-empty argument). Status 1.

xargs: WARNING: a NUL character occurred in the input ...
: NUL bytes in default mode; add `-0`. Not fatal.

xargs: warning: options --max-args and -L are mutually exclusive, ignoring previous --max-args value
: Options that cannot be combined: the later one wins. Not fatal.

xargs: failed to open /dev/tty for reading: No such device or address
: `-p` or `-o` with no terminal (cron, ssh without -t, a CI job). Status 1.

xargs: error reading the input; its last, cut-off item was not used
: A read error mid-stream; whole items before it ran. Status 1.

# SECURITY CONSIDERATIONS

Default parsing splits on white space and interprets quotes and backslashes, so a file name can inject extra arguments (a name containing a space becomes two, a name beginning with `-` becomes an option). Always use `-0` with `find -print0` for names you do not control, and put `--` before the file arguments of COMMAND (`xargs -0 rm -f --`). xargs does not use a shell: COMMAND is run directly, so shell syntax in the input is not interpreted unless COMMAND is `sh -c`; passing items to `sh -c` as part of the script text (`sh -c "do $0"`) is dangerous, pass them as positional parameters instead.

# RESOURCE USAGE

xargs holds one batch of arguments in memory (bounded by `-s`, at most 128 KiB by default) and one process record per running child (`-P`). The commands' standard input is /dev/null unless `-a` or `-o` is used.

# SIGNALS

A child killed by a signal ends xargs with status 125. A SIGINT sent to the whole foreground process group (Ctrl-C) reaches xargs and its children alike.

# CONCURRENCY AND ATOMICITY

With `-P N`, up to N commands run at the same time; xargs starts the next as soon as one ends, reuses the lowest free slot number for `--process-slot-var`, and returns when all have finished. The outputs of concurrent commands are not synchronised.

# COMPATIBILITY

Standards

POSIX.1-2024 xargs and GNU findutils 4.10.0. Reference: GNU findutils xargs 4.10.0. Consulted 2026-11-07: the findutils manual "xargs invocation"; POSIX.1-2024 xargs, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/xargs.html. Behaviour was checked by differential tests against the installed binary run with LC_ALL=C (`sh test/test_xargs.sh`).

See docs/compatibility/xargs.md for details.

# LIMITATIONS

- -x combined with an argument that cannot fit differs from GNU in some edge cases (the exact point at which GNU aborts is not reproduced).
- With -P, whichever command ends first frees its slot (and its --process-slot-var number, the lowest free one being used next), as in GNU xargs. On systems other than Linux and Windows xargs still waits for the commands in the order they were started, so a slow one holds up the rest; this has not been run on Windows.
- -p and -o need a controlling terminal, which the test suite does not have; the error path is checked only by hand.

# TROUBLESHOOTING

A name with spaces is split

Use `-0` with `find -print0`, or `-d '\n'` when each line is one name.

"unmatched single quote"

An apostrophe in the input; see above, use `-0` or `-d '\n'`.

The command is not run at all

Empty input with `-r`. Remove `-r` or check the producer.

The command runs once with no arguments

Empty input without `-r` (GNU-compatible). Add `-r`.

The status is 123 but output looked fine

At least one invocation returned a nonzero status; add `-t` to see the commands and run the failing one by hand.

Too many processes

`-P 0` starts as many as it can. Use a number.

Interleaved output in parallel runs

Have each command write to its own file, or use `-n` with a wrapper that prints atomically.

# CAVEATS

`xargs rm` on a wrongly parsed list can delete the wrong files; try `xargs -t echo rm ...` first. If the command fits in one line (`-s` default) it runs once, so an `-n`-less xargs runs `COMMAND` possibly with thousands of arguments.

# DIFFERENCES FROM GNU

- An error reading the input ends xargs with a message and status 1; the whole items read before it still run, a cut-off one does not.
- With `-o` and no controlling terminal GNU xargs goes on to fail an internal assertion; here the message and status 125 are all.

# SEE ALSO

find(1), parallel(1), docs/compatibility/xargs.md, docs/architecture.md

# VERSION

This manual describes util-core 0.7.0.
