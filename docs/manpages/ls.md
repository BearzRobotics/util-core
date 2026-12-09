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

This manual describes util-core 0.5.0.

