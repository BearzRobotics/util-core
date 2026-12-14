# NAME

ls - list directory contents

# SYNOPSIS

    ls [OPTION]... [FILE]...
    ls --help | --version

# DESCRIPTION

List directory contents.

ls shows the names of files and directories and, with the long format, their type, permissions, link count, owner, group, size and time. With no operand it lists the current directory; a directory operand lists what is inside it; a file operand lists just that file. Operands that are files are listed first, then each directory under its own heading (when more than one operand is given or **-R** is used). Use it to see what is in a folder, find the biggest or newest files (`-S`, `-t`), see hidden "dot" files (`-a`), inspect permissions (`-l`), find a symbolic link's target, or produce a machine-readable listing (`--json`).

This is GNU coreutils 9.7 `ls` compatible, with the C locale as its only locale model. `dir` is `ls -C -b` and `vdir` is `ls -l -b`; see dir(1) and vdir(1).

## What decides the output layout

```text
  stdout is a terminal? --yes--> -C columns, names quoted with shell-escape,
        |                        unprintable shown as ?, width from tty
        no
        v
     one name per line, literal names (no quoting, bytes as they are)

  explicit -l -C -x -m -1 --format=WORD override the above (last one wins);
  -o -g -n -Z -s -i -h ... only modify the chosen format.
  --json replaces layout, quoting and units altogether.
```

Defaults that depend on the output being a terminal (`ls` only, not `dir`/`vdir`): columns, quoting, `?` for control characters, and the colour of `--color=auto`. When you pipe `ls` into another program you get one literal name per line, which is why `ls | wc -l` counts entries but a name with a newline in it counts twice. For scripts use `find -print0`, `ls --zero`, or `ls --json`.

## Long format columns

```text
 -rwxrwxr-x 1 dakota dakota 5000 Dec 10 01:02 b.bin
 |^^^^^^^^^ | ^^^^^^ ^^^^^^ ^^^^ ^^^^^^^^^^^^ ^^^^^
 |  |        |   |      |     |        |        name (-> target for links)
 |  |        |   |      |     |        modification time (see --time)
 |  |        |   |      |     size in bytes (or major, minor for devices)
 |  |        |   |      group (omitted by -o; -g omits owner)
 |  |        |   owner (--author adds the author)
 |  |        link count
 |  permission bits: owner, group, others (rwx, s/S setuid/setgid, t/T sticky)
 type: - file, d dir, l link, p fifo, s socket, b block, c char, ...
```

An extra character after the permissions shows ACLs (`+`) or a security context (`.`), where detected. With **-i** the inode comes first, with **-s** the allocated blocks. The first line `total N` is the sum of blocks of the listed files, in 1 KiB units unless **--block-size** says otherwise. Recent files (within the last six months) show `Mon DD HH:MM`, older or future-dated files show `Mon DD  YYYY`; **--time-style** overrides this.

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

# OPTION DETAILS

## Which files are listed

-a, --all
: Include entries whose name starts with `.`, plus `.` and `..`. -A leaves out `.` and `..`. If both are given the last one wins (`ls -aA` omits `.` and `..`, `ls -Aa` shows them).

-d, --directory
: List a directory operand itself instead of its content; used with `*/` to list only directories (`ls -d */`), or with `-l` to see the permissions of a directory.

-R, --recursive
: List sub-directories, each under a `./path:` heading. Symbolic links to directories are not followed (unless **-L**). A loop is reported.

-B, --ignore-backups, -I PATTERN, --ignore=PATTERN, --hide=PATTERN
: Skip names matching a shell glob. `-I` and `--ignore` apply even with **-a**; `--hide` is overridden by **-a**/**-A**. Patterns match the base name, and a leading dot is not matched by `*` (FNM_PERIOD). Repeatable. **-B** skips names ending in `~`.

-H, --dereference-command-line-symlink-to-dir, -L, --dereference
: Show a symbolic link on the command line as its target (**-H**, only if the target is a directory; **-L** for every link, including those found while listing). A dangling link under -L: `ls: cannot access 'broken': No such file or directory`, status 2.

## Format

-l, -1, -C, -x, -m, --format=WORD
: Long, one per line, columns (down), rows (across), comma list. WORD: `long` (`verbose`), `single-column`, `vertical`, `across` (`horizontal`), `commas`. Last one wins. `-m` separates with `, ` and wraps at the width.

-w COLS, --width=COLS, -T COLS, --tabsize=COLS
: Line width for columns, rows and commas formats, and tab stop distance used to pad with tabs. Order of preference: option, the terminal's width if stdout is a terminal, COLUMNS, then 80. 0 means no limit. TABSIZE gives the default tab width (8). Invalid values: `ls: invalid line width: 'abc'`, `ls: invalid tab size: 'x'` (status 2). Bad COLUMNS/TABSIZE in the environment are warned about and ignored.

-o, -g, -G, --no-group, -n, --author
: Long format variants: `-o` no group, `-g` no owner, `-G` no group, `-n` numeric uid and gid, `--author` add the author column (same as owner).

-h, --human-readable, --si, -k, --block-size=SIZE
: Sizes in powers of 1024 (4.9K), powers of 1000 (**--si**, 5.0k), KiB blocks (**-k**), or a given unit: SIZE is an integer with an optional multiplier and suffix: `K M G T P E Z Y R Q` (1024), `KB MB ...` (1000), `KiB`, or `human-readable`/`si`; a leading `'` groups thousands. Defaults from LS_BLOCK_SIZE, then BLOCK_SIZE, then BLOCKSIZE, `-k` is 1024, otherwise 1024 blocks for `total` and bytes for sizes. POSIXLY_CORRECT selects 512 byte blocks. `ls -l --block-size=K b.bin` gives `5K`.

-s, --size, -i, --inode
: Print allocated blocks (in block-size units) and the inode number before each name.

-F, --classify[=WHEN], -p, --file-type, --indicator-style=WORD
: Append `/` dir, `*` executable, `@` link, `|` FIFO, `=` socket, `>` door. `-p` only `/`; `--file-type` all except `*`. WORD: `none`, `slash`, `file-type`, `classify`. `--classify=always|auto|never` (auto: only to a terminal).

-D, --dired
: Add `//DIRED//` byte offsets for Emacs dired. Incompatible with **--zero**: `ls: --dired and --zero are incompatible` (status 2).

-Z, --context
: Show the SELinux context from the `security.selinux` attribute, or `?`.

--zero
: Lines end in NUL, names are literal. Safe for names with newlines when read by `xargs -0`.

--hyperlink[=WHEN]
: Wrap names in OSC 8 terminal hyperlinks.

## Sorting

--sort=WORD, -S, -t, -v, -X, -U, -f, -r, --group-directories-first
: Default is by name, bytewise (C locale). `-S` size (largest first), `-t` time (newest first), `-v` natural version order (`file2` before `file10`), `-X` by extension, `-U` unsorted (directory order), `--sort=width`, `none`, `size`, `time`, `version`, `extension`, `name`. `-r` reverses. `-f` is `-a -U`. `--group-directories-first` puts directories first, keeping the other sort within each group. Ties are broken by name.

--time=WORD, -c, -u
: Which time is shown by `-l` and used by `-t`: `mtime` (default), `atime`/`access`/`use`, `ctime`/`status`, `birth`/`creation`. `-c`, `-u` are short for ctime and atime. With `-l` they show that time and keep the name sort unless `-t` is used; without `-l` or `-t`, `-c` and `-u` sort by that time.

--time-style=STYLE, --full-time
: `full-iso` (`2024-03-05 10:11:12.000000000 -0500`), `long-iso` (`2024-03-05 10:11`), `iso` (`03-05 10:11` for recent files, `2024-03-05` for old ones), `locale` (default; `Mar  5  2024` / `Dec 10 01:02`), or `+FORMAT` using strftime (`+%s` gives epoch seconds; a newline in FORMAT splits it into a format for old and one for recent files). A `posix-` prefix is accepted. TIME_STYLE gives a default. `--full-time` is `-l --time-style=full-iso`. Times use TZ.

## Names and colour

-b, --escape, -N, --literal, -q, --hide-control-chars, --show-control-chars, -Q, --quote-name, --quoting-style=WORD
: How names are written. WORD: `literal`, `shell`, `shell-always`, `shell-escape`, `shell-escape-always`, `c`, `c-maybe`, `escape`, `locale`, `clocale`. Default when stdout is a terminal is `shell-escape`, otherwise `literal`; `dir` and `vdir` use `escape`. `-Q` is `c` (double quotes), `-b` is `escape` (backslash escapes, as in `nl\nname`). `-q` shows `?` for nonprintable bytes (the default on a terminal), `--show-control-chars` keeps them. QUOTING_STYLE gives a default (an invalid value is warned about and ignored).

--color[=WHEN]
: `always`, `auto` (default when only `--color`; terminal and `TERM`/`COLORTERM` allow it), `never`. Colours come from LS_COLORS, else a built-in table (directories bold blue, links cyan, executables green, ...). Broken links use the `or` code. See dircolors(1) for the format. `--color=always` is for pipes to a pager (`less -R`); it writes escape sequences into the output.

--json[=array|lines], --json-in
: `--json` writes the listing as JSON; layout, quoting and size-unit options are overridden and the options that select and order files (`-a -A -d -R -S -t -r -U ...`) still apply. `=lines` is one object per line. Fields are listed in `stat(1)`. `--json-in` takes the files from JSON records on standard input.

# OPERANDS

FILE
: Zero or more files or directories. No operand means `.`. A name that does not exist: `ls: cannot access 'NAME': No such file or directory` (status 2) and the others are still listed. `-` is not standard input: it is a file called `-`. Use `--` or `./-x` for names that start with a dash. File operands are printed first, then directories, each sorted separately; with several directory operands each has a `NAME:` header and a blank line between them.

# INPUT

ls reads no input except directory entries, file metadata, `/etc/passwd`, `/etc/group`, the nscd socket for names, the `security.selinux`, `system.posix_acl_*` and `security.capability` attributes, and with **--json-in** records from standard input.

# OUTPUT

Standard output
: The listing. Written through an 8 KiB buffer, as the files are examined, so a huge directory (with **-U**) starts to appear before it is read completely; sorted listings need the whole directory first. All names of one directory are held in memory.

Standard error
: Messages prefixed `ls: `, and nothing else.

Dates are in the TZ time zone and English month names. In long format the six-month rule uses the current time, so the same file may print differently next month.

# EXAMPLES

All were run in a scratch directory.

Everything, with details and human sizes:

    ls -lah

Newest files first; oldest first:

    ls -lt
    ls -ltr

Largest files first:

    ls -lS

Show an exact timestamp, or in ISO form:

    ls -l --full-time a.txt
    -rw-rw-r-- 1 dakota dakota 6 2024-03-05 10:11:12.000000000 -0500 a.txt
    ls -l --time-style=long-iso a.txt
    ls -l --time-style=+%s a.txt

List only the directories in the current directory:

    ls -d */

Mark file types:

    ls -F
    b.bin*  broken@  ff|  link@  sub/

Unquoted, quoted and escaped names with awkward characters:

    ls -b          # nl\nname  sp\ ace
    ls -Q          # "nl\nname"  "sp ace"
    ls --zero | xargs -0 wc -c

Hide some files:

    ls --hide='*.bin' -I 'sp*'

Directories first, in one column:

    ls -1 --group-directories-first

Long listing as JSON for a script:

    ls -l --json a.txt
    ls --json=lines | jq -r .name

Pass a listing to another utility safely:

    ls --json | stat --json-in

Link targets and broken links:

    ls -l link broken
    ls -lL broken       # dangling: ls: cannot access 'broken': ...

# DIAGNOSTICS

ls: cannot access 'NAME': No such file or directory
: The operand does not exist, or is a dangling link while **-L**/**-H** applies. Status 2.

ls: cannot open directory 'NAME': Permission denied
: No read permission on a directory operand (status 2); for a subdirectory found by **-R** the status is 1. Add read rights (`chmod u+r`) or list with `-d`. Use `ls -ld NAME` to see its mode.

ls: invalid option -- 'z' / Try 'ls --help' for more information.
: Unknown option. Status 2.

ls: invalid argument 'foo' for '--sort' (and Valid arguments are: ...)
: Bad value for `--sort`, `--format`, `--color`, `--quoting-style`, `--time`, `--indicator-style`. Same for `--time-style`: `invalid argument 'bogus' for 'time style'`. Status 2.

ls: invalid line width: 'abc' / invalid tab size: 'x'
: Bad **-w**/**-T** argument.

ls: ignoring invalid width in environment variable COLUMNS: 'x'
: A warning only.

ls: --dired and --zero are incompatible
: Conflicting options.

ls: extra operand 'a.txt' / file operands cannot be combined with --json-in
: **--json-in** given with operands.

ls: memory exhausted: the listing is incomplete
: Out of memory; what could be read is printed. Status 2.

# TROUBLESHOOTING

Names look different in a pipe and on the terminal
: By design: the terminal gets shell quoting and `?`; a pipe gets raw names. Force one with `--quoting-style=` and `-q`/`--show-control-chars`.

Files from other users show as numbers
: `ls -l` could not resolve the id: the account is in LDAP/SSSD and no nscd-style daemon runs. See LIMITATIONS.

Sorted differently from `ls` elsewhere
: Sorting is bytewise in the C locale: uppercase before lowercase, no locale collation. Use `-v` for natural number ordering.

Colours missing or wrong
: Check `--color=auto` needs a terminal and a non-`dumb` TERM; check LS_COLORS (`echo $LS_COLORS`), and `ls --color=always | cat -v`. Escape codes appear when piping with `always`.

Time shows year instead of hour
: The file is older than six months (or in the future). Use `--time-style=long-iso`.

# CAVEATS

Parsing `ls -l` output in scripts breaks on names with spaces, newlines or unusual quoting and on locale-dependent dates; use `--json`, `--zero`, `find -print0` or `stat -c`. A listing is a snapshot: files can change while ls is running.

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
| 1 | Minor problems (for example, cannot open a subdirectory found by -R). |
| 2 | Serious trouble: cannot access a command-line argument, cannot open a directory operand, invalid option or argument, write error, out of memory. |


# ENVIRONMENT

LS_COLORS
: Colours for `--color`; see dircolors(1). Empty or unset means built-in colours.

TERM, COLORTERM
: `--color=auto` turns on colour when COLORTERM is non-empty, or TERM is set and not `dumb`.

COLUMNS
: Line width when stdout is not a terminal and **-w** is not given. Default 80. Invalid: warning, ignored.

TABSIZE
: Tab stop for column padding. Default 8.

QUOTING_STYLE
: Default for **--quoting-style**.

TIME_STYLE
: Default for **--time-style** (`full-iso`, `long-iso`, `iso`, `locale`, `+FORMAT`, with optional `posix-` prefix).

LS_BLOCK_SIZE, BLOCK_SIZE, BLOCKSIZE, POSIXLY_CORRECT
: Default block size, in that order of preference; POSIXLY_CORRECT selects 512-byte blocks.

TZ
: Time zone for dates.

LANG, LC_ALL and the other locale variables
: Only the C locale (with UTF-8 name handling) is modelled; they select whether names are treated as UTF-8.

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

dir(1), vdir(1), dircolors(1), find(1), stat(1), tree(1), du(1), chmod(1), readlink(1), docs/compatibility/ls.md

# VERSION

This manual describes util-core 0.6.3.

