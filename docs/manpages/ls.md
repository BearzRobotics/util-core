# NAME

ls - list directory contents

# SYNOPSIS

    ls [OPTION]... [FILE]...
    ls --help | --version

# DESCRIPTION

List directory contents.

# OPTIONS

-a, --all
: Do not ignore entries starting with `.`.

-A, --almost-all
: Like `-a` without the implied `.` and `..`.

--author
: With `-l`, print the author (the owner) of each file.

-b, --escape
: C-style escapes for nongraphic characters.

--block-size=SIZE
: Scale sizes by SIZE (K, M, KB, KiB, human-readable, si, a leading `'`); also from LS_BLOCK_SIZE, BLOCK_SIZE, BLOCKSIZE.

-B, --ignore-backups
: Ignore entries ending with `~`.

-c / -u
: With `-lt` sort by and show ctime / atime; with `-l` show it and sort by name; otherwise sort by it.

-C, -x, -m, -1, -l, --format=WORD
: Output format: columns, rows, comma list, one per line, long. `across`, `horizontal`, `commas`, `long`, `single-column`, `verbose`, `vertical` are accepted.

--color[=WHEN]
: Colour output by LS_COLORS (default colours when it is unset and TERM or COLORTERM allow it).

-d, --directory
: List directories themselves.

-D, --dired
: Emit the `//DIRED//` offsets for Emacs.

-f
: `-a -U`.

-F, --classify[=WHEN], --file-type, -p, --indicator-style=WORD
: Append type indicators.

--full-time, --time-style=STYLE
: `full-iso`, `long-iso`, `iso`, `locale`, `+FORMAT` (two lines for old and recent files); TIME_STYLE is honoured.

-g, -o, -G, --no-group, -n
: Long-format owner/group variations and numeric ids.

--group-directories-first
: Directories before files.

-h, --human-readable, --si, -k
: Size units.

-H, -L, --dereference-command-line-symlink-to-dir
: Symbolic link handling.

--hide=PATTERN, -I, --ignore=PATTERN
: Skip entries matching a shell pattern (`fnmatch` with FNM_PERIOD).

--hyperlink[=WHEN]
: OSC 8 hyperlinks (`file://HOST/PATH`).

-i, --inode
: Print inode numbers.

-N, -q, -Q, --quoting-style=WORD, --show-control-chars, --hide-control-chars
: Name quoting; `QUOTING_STYLE` is honoured.

-r, -R, -S, -t, -U, -v, -X, --sort=WORD, --time=WORD
: Ordering (`none`, `size`, `time`, `version`, `extension`, `name`, `width`); times `atime`, `ctime`, `mtime`, `birth`.

-s, --size
: Allocated size in blocks.

-T, --tabsize=COLS, -w, --width=COLS
: Tab stops and line width; COLUMNS and TABSIZE are honoured.

-Z, --context
: Security context (read from the `security.selinux` attribute; `?` when absent).

--zero
: End lines with NUL.

--help, --version
: Print help or version and exit.

--json[=lines]
: Print one JSON array of every listed file, one object per line, in the order the text form would print them (fields as for `stat --json`, plus `dir`, the directory listed; `path` is `dir` and `name` joined). Rejected with options that define text layout or units. Not in GNU ls. With `=lines` the same objects come one per line with no array around them, each as soon as it is known.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

# OPTION REFERENCE

Every option as `ls --help` lists it, with its long names. Descriptions follow the built-in help.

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
| 1 | Minor problems (for example, cannot access a subdirectory). |
| 2 | Serious trouble (for example, cannot access a command-line argument, or a usage error). |


# ENVIRONMENT

none (locale variables are ignored; behaviour is that of the C locale)

# STANDARD STREAMS

Results go to standard output; diagnostics go to standard error prefixed with the command name.

# DIFFERENCES FROM GNU

- Out of memory: GNU prints `ls: memory exhausted` and stops. This ls prints what it could list, then `ls: memory exhausted: the listing is incomplete`. The exit status is 2 in both. (Better diagnostics per the project's compatibility policy; stderr only.)
- `--json` is an extension (see OPTIONS). The library also offers the listing as data (`util_core.ls.list`); that is an API, not a command-line difference.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/ls --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "ls invocation" (`info '(coreutils) ls invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/ls-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), ls, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/ls.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_ls.sh`).

See docs/compatibility/ls.md for details.

# LIMITATIONS

- User and group names come from `/etc/passwd` and `/etc/group`, then from the name service cache daemon (nscd, nsncd or unscd) if one is running; no NSS module is loaded. GNU asks the C library, which knows more sources. With no such daemon, for accounts that exist only in LDAP, SSSD, systemd-homed or as systemd dynamic users, `ls -l` prints the numbers, and the JSON `user` and `group` fields are null.
- Only the C locale is modelled: names sort bytewise, only ASCII counts as printable (with `-q` every other byte becomes `?`), `locale` quoting uses `'`, and month names are English. GNU in a UTF-8 locale differs.
- Capability colouring (`ca=`) checks only that the `security.capability` attribute exists; it could not be compared with a GNU ls built with libcap.
- SELinux contexts are read from the `security.selinux` attribute only; ACLs are detected through the `system.posix_acl_*` attributes, so `+` appears only when the file system exposes them.
- The terminal is not put into raw mode. While colouring, ls catches SIGHUP, SIGINT, SIGPIPE, SIGQUIT, SIGTERM, SIGALRM and SIGTSTP and resets the colour between names before the signal takes effect, so a blocked write delays it.
- A directory's contents are not streamed: all names of one directory are held in memory (except for the `-U1` case, which GNU also streams).

# SEE ALSO

docs/compatibility/ls.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.0.

