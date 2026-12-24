# NAME

dir - list directory contents in columns

# SYNOPSIS

    dir [OPTION]... [FILE]...
    dir --help | --version

# DESCRIPTION

List directory contents in columns.

`dir` is `ls` with a fixed starting format: `ls -C -b`. Names are always arranged in columns, even when standard output is a pipe or a file (plain `ls` writes one name per line then), and names are always written with C-style backslash escapes (`nl\nname`, `sp\ ace`), so the output is the same on a terminal and in a pipe and a name can never contain a raw newline or control character. Every other option of `ls(1)` is accepted and means the same thing; an explicit format option (`-1`, `-l`, `-C`, `-x`, `-m`, `--format=WORD`) or `--quoting-style=WORD` given on the command line overrides the starting format. `vdir(1)` is the sibling program.

Because the escapes are applied by default, `dir` is a better choice than `ls` for listings that are captured by scripts or logs: no terminal-dependent quoting, no `?` substitution.

```text
  dir [OPTION]... [FILE]...
     |
     +--> behaves as: ls -C -b [OPTION]... [FILE]...
                            ^^^^^^^^^^^
                            your options come after and win
```

See `ls(1)` for the full per-option description, for the long format columns, sorting rules, time styles, colour, JSON output and the environment variables LS_COLORS, COLUMNS, TABSIZE, TIME_STYLE, QUOTING_STYLE, LS_BLOCK_SIZE, BLOCK_SIZE, TZ. They apply unchanged to `dir`. The differences are only the three defaults above; in particular the terminal-only behaviour of `ls` (columns, `shell-escape` quoting, `?` for control characters) is not used.

# OPTIONS

(all ls options)
: Same as `ls`; `ls -C -b`: columns with C-style escapes.

--help, --version
: Print help or version and exit.

--json
: As for ls: one JSON array of the listed files. Not in GNU dir.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

# OPERANDS

FILE
: Files or directories, as for `ls`. No operand means the current directory. Files are shown first, then each directory under a `NAME:` heading when more than one operand or `-R` is used. A name that starts with `-` needs `--` or `./`. `-` is a file called `-`, not standard input.

# OUTPUT

Standard output
: The listing, columns sized to the terminal width, or to COLUMNS, or 80 when neither is known. Names are escaped; the layout is identical on a terminal and in a pipe.

Standard error
: Diagnostics prefixed `dir: `.

--json (not in GNU dir) writes the same JSON as `ls --json`, and **--json-in** reads such records; both override the layout.

# EXAMPLES

All of these were run.

    dir
    a.txt  b.bin  broken  ff  link	lock  nl\nname	sp\ ace  sub

One name per line (also what `ls` does in a pipe):

    dir -1

Long listing from `dir`, same as `vdir`:

    dir -l

Narrow output with a chosen width:

    dir -w 20

Quote with double quotes instead of backslashes:

    dir -Q a.txt 'sp ace'
    "a.txt"  "sp ace"

Colours (only written when asked for, even on a terminal use --color=auto):

    dir --color=always | less -R

# DIAGNOSTICS

dir: cannot access 'nonexist': No such file or directory
: An operand does not exist. The others are still listed; status 2.

dir: cannot open directory 'DIR': Permission denied
: The directory cannot be read. Status 2 (1 for a subdirectory under `-R`).

dir: invalid option -- 'z'
: Unknown option, followed by `Try 'dir --help' for more information.` Status 2.

Other messages (bad `--sort`/`--time-style` value, `invalid line width`, `--dired and --zero are incompatible`) are the ones of `ls(1)` with the program name `dir`.

# TROUBLESHOOTING

Names show backslashes
: That is the default quoting (`escape`). Use `--quoting-style=literal` (or `-N`) for raw names, or `-q` for `?`.

Output is not in columns / not long
: A later `-1` or `-l` (or `--format=...`) overrides the starting format.

No colours
: `dir` does not enable colour by itself; add `--color=auto` or `--color=always`.

# OPTION REFERENCE

Every option as `dir --help` lists it, with its long names. Descriptions follow the built-in help.

-a, --all
: do not ignore entries starting with .

-A, --almost-all
: do not list implied . and ..

--author
: with -l, print the author of each file

-b, --escape
: print C-style escapes for nongraphic characters

--block-size=SIZE
: with -l, scale sizes by SIZE when printing them; e.g., '--block-size=M'; see SIZE format below

-B, --ignore-backups
: do not list implied entries ending with ~

-c
: with -lt: sort by, and show, ctime (time of last change of file status information); with -l: show ctime and sort by name; otherwise: sort by ctime, newest first

-C
: list entries by columns

--color[=WHEN]
: color the output WHEN; more info below

-d, --directory
: list directories themselves, not their contents

-D, --dired
: generate output designed for Emacs' dired mode

-f
: same as -a -U

-F, --classify[=WHEN]
: append indicator (one of */=>@|) to entries WHEN

--file-type
: likewise, except do not append '*'

--format=WORD
: across,horizontal (-x), commas (-m), long (-l), single-column (-1), verbose (-l), vertical (-C)

--full-time
: like -l --time-style=full-iso

-g
: like -l, but do not list owner

--group-directories-first
: group directories before files

-G, --no-group
: in a long listing, don't print group names

-h, --human-readable
: with -l and -s, print sizes like 1K 234M 2G etc.

--si
: likewise, but use powers of 1000 not 1024

-H, --dereference-command-line
: follow symbolic links listed on the command line

--dereference-command-line-symlink-to-dir
: follow each command line symbolic link that points to a directory

--hide=PATTERN
: do not list implied entries matching shell PATTERN (overridden by -a or -A)

--hyperlink[=WHEN]
: hyperlink file names WHEN

--indicator-style=WORD
: append indicator with style WORD to entry names: none (default), slash (-p), file-type (--file-type), classify (-F)

-i, --inode
: print the index number of each file

-I, --ignore=PATTERN
: do not list implied entries matching shell PATTERN

-k, --kibibytes
: default to 1024-byte blocks for file system usage; used only with -s and per directory totals

-l
: use a long listing format

-L, --dereference
: when showing file information for a symbolic link, show information for the file the link references rather than for the link itself

-m
: fill width with a comma separated list of entries

-n, --numeric-uid-gid
: like -l, but list numeric user and group IDs

-N, --literal
: print entry names without quoting

-o
: like -l, but do not list group information

-p, --indicator-style=slash
: append / indicator to directories

-q, --hide-control-chars
: print ? instead of nongraphic characters

--show-control-chars
: show nongraphic characters as-is (the default, unless program is 'ls' and output is a terminal)

-Q, --quote-name
: enclose entry names in double quotes

--quoting-style=WORD
: use quoting style WORD for entry names: literal, locale, shell, shell-always, shell-escape, shell-escape-always, c, escape (overrides QUOTING_STYLE environment variable)

-r, --reverse
: reverse order while sorting

-R, --recursive
: list subdirectories recursively

-s, --size
: print the allocated size of each file, in blocks

-S
: sort by file size, largest first

--sort=WORD
: change default 'name' sort to WORD: none (-U), size (-S), time (-t), version (-v), extension (-X), name, width

--time=WORD
: select which timestamp used to display or sort; access time (-u): atime, access, use; metadata change time (-c): ctime, status; modified time (default): mtime, modification; birth time: birth, creation; with -l, WORD determines which time to show; with --sort=time, sort by WORD (newest first)

--time-style=TIME_STYLE
: time/date format with -l; see TIME_STYLE below

-t
: sort by time, newest first; see --time

-T, --tabsize=COLS
: assume tab stops at each COLS instead of 8

-u
: with -lt: sort by, and show, access time; with -l: show access time and sort by name; otherwise: sort by access time, newest first

-U
: do not sort directory entries

-v
: natural sort of (version) numbers within text

-w, --width=COLS
: set output width to COLS.  0 means no limit

-x
: list entries by lines instead of by columns

-X
: sort alphabetically by entry extension

-Z, --context
: print any security context of each file

--zero
: end each output line with NUL, not newline

-1
: list one file per line

--json[=lines]
: print the result as JSON, or JSON lines (not in GNU)

--help
: display this help and exit

--version
: output version information and exit

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | Minor problems. |
| 2 | Serious trouble. |


# ENVIRONMENT

The same as `ls(1)`: LS_COLORS, TERM, COLORTERM, COLUMNS, TABSIZE, QUOTING_STYLE (overrides the escape default), TIME_STYLE, LS_BLOCK_SIZE, BLOCK_SIZE, BLOCKSIZE, POSIXLY_CORRECT, TZ. Locale variables only decide whether names are treated as UTF-8.

# STANDARD STREAMS

Results go to standard output; diagnostics go to standard error prefixed with the command name.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/dir --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "dir invocation" (`info '(coreutils) dir invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/dir-invocation.html). POSIX does not specify this utility. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_dir.sh`).

See docs/compatibility/dir.md for details.

# LIMITATIONS

- Same as `ls`.

# SEE ALSO

ls(1), vdir(1), dircolors(1), find(1), stat(1), docs/compatibility/dir.md

# VERSION

This manual describes util-core 0.7.0.

