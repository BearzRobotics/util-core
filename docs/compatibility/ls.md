# ls: compatibility record

Status: implemented with the gaps listed below; differential tests pass against GNU ls 9.7 in the C locale. Date: 2026-11-19 (structured entries API, capability colouring, signal colour reset, memory-exhausted diagnostic)

## Reference

GNU coreutils 9.7 (`/usr/bin/ls --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "ls invocation" (`info '(coreutils) ls invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/ls-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), ls, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/ls.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_ls.sh`). Where POSIX and GNU differ, the text below says which one we follow.

## Library

Module `util_core.ls` (`src/lib/ls.zig`); the executable `src/commands/ls.zig` is a thin wrapper that parses arguments and words the diagnostics (decision 0004).

Two entry points: `run` writes the GNU text (or `--json`) to a writer; `walk` and `list` return the same listing as data (`Entry` values: name, directory, quoted display name, kind, size, blocks, mode, nlink, uid/gid and resolved names, inode, device numbers, atime/mtime/ctime/btime and the selected time with nanoseconds, link target, security context, ACL and capability flags, the `-F` indicator character, the LS_COLORS class and sequence) for callers that want no terminal formatting at all. They share the collection, filtering and sorting code with `run` (a collected file list is turned into `Entry` values at the point where the text writer would print it), honour the same `Options` (sort, `-a`/`-A`, `-R`, `-d`, `--hide`/`-I`, `-L`/`-H`, `--time`, quoting and indicator styles, colour), and ignore layout options. `--json` is written from the same `Entry` values. The text writer itself still prints from the internal file records, not from `Entry`, so that the GNU-verified column and long-format code is untouched.

## Supported options

- `-a, --all`: Do not ignore entries starting with `.`.
- `-A, --almost-all`: Like `-a` without the implied `.` and `..`.
- `--author`: With `-l`, print the author (the owner) of each file.
- `-b, --escape`: C-style escapes for nongraphic characters.
- `--block-size=SIZE`: Scale sizes by SIZE (K, M, KB, KiB, human-readable, si, a leading `'`); also from LS_BLOCK_SIZE, BLOCK_SIZE, BLOCKSIZE.
- `-B, --ignore-backups`: Ignore entries ending with `~`.
- `-c / -u`: With `-lt` sort by and show ctime / atime; with `-l` show it and sort by name; otherwise sort by it.
- `-C, -x, -m, -1, -l, --format=WORD`: Output format: columns, rows, comma list, one per line, long. `across`, `horizontal`, `commas`, `long`, `single-column`, `verbose`, `vertical` are accepted.
- `--color[=WHEN]`: Colour output by LS_COLORS (default colours when it is unset and TERM or COLORTERM allow it).
- `-d, --directory`: List directories themselves.
- `-D, --dired`: Emit the `//DIRED//` offsets for Emacs.
- `-f`: `-a -U`.
- `-F, --classify[=WHEN], --file-type, -p, --indicator-style=WORD`: Append type indicators.
- `--full-time, --time-style=STYLE`: `full-iso`, `long-iso`, `iso`, `locale`, `+FORMAT` (two lines for old and recent files); TIME_STYLE is honoured.
- `-g, -o, -G, --no-group, -n`: Long-format owner/group variations and numeric ids.
- `--group-directories-first`: Directories before files.
- `-h, --human-readable, --si, -k`: Size units.
- `-H, -L, --dereference-command-line-symlink-to-dir`: Symbolic link handling.
- `--hide=PATTERN, -I, --ignore=PATTERN`: Skip entries matching a shell pattern (`fnmatch` with FNM_PERIOD).
- `--hyperlink[=WHEN]`: OSC 8 hyperlinks (`file://HOST/PATH`).
- `-i, --inode`: Print inode numbers.
- `-N, -q, -Q, --quoting-style=WORD, --show-control-chars, --hide-control-chars`: Name quoting; `QUOTING_STYLE` is honoured.
- `-r, -R, -S, -t, -U, -v, -X, --sort=WORD, --time=WORD`: Ordering (`none`, `size`, `time`, `version`, `extension`, `name`, `width`); times `atime`, `ctime`, `mtime`, `birth`.
- `-s, --size`: Allocated size in blocks.
- `-T, --tabsize=COLS, -w, --width=COLS`: Tab stops and line width; COLUMNS and TABSIZE are honoured.
- `-Z, --context`: Security context (read from the `security.selinux` attribute; `?` when absent).
- `--zero`: End lines with NUL.
- `--help, --version`: Print help or version and exit.
- `--json` (extension, not in GNU; also `dir` and `vdir`): one JSON array of every listed file, one object per line, in the order the text form would print them. Each object has the `stat --json` fields (docs/compatibility/stat.md) preceded by `dir`, the directory the entry was listed in (null for a command-line operand); an entry whose metadata could not be read has only `dir`, `name` and a `type` of "unknown". It behaves like `-l` for stat purposes: symbolic links are not followed unless `-L`/`-H` is given, so a symlink to a directory is listed as a link, not descended into. Sorting, `-a`/`-A`, `-d`, `-R`, `-I`/`--hide`, `-B`, `-L`/`-H` and `--time` apply as usual. Layout, quoting, colour, indicator, size-unit and `--dired` options have no effect on the JSON. Listed in `--help` as a non-GNU line. Rules: `docs/decisions/0003-json-output.md`.

## Supported behaviour

- Algorithms follow GNU ls.c: entries are collected per directory, sorted with a stable merge sort (names compare bytewise, as in the C locale), and printed in columns using the same width search as GNU, including tab indentation and the quoted-name alignment space.
- The long format column widths, the `total` line, the six-month `recent` rule for dates, the `?` placeholders for entries that cannot be examined, device numbers, symlink targets and `+` for entries carrying an ACL attribute follow GNU.
- Quoting follows GNU's `--quoting-style` (all ten styles, extra quoted characters for `-F` indicators and `:` in directory headings).
- `-R` detects directory cycles through the device and inode of each directory being listed (`not listing already-listed directory`).
- Exit status is 0, 1 for minor problems (for example an unreadable subdirectory) and 2 for serious trouble (an unreadable command-line argument or a usage error).
- Colours use the LS_COLORS grammar of GNU (including extension globs with case folding rules, `ln=target`, escape sequences, and the known-terminal fallback when LS_COLORS is unset). An unparsable value disables colour with `unparsable value for LS_COLORS environment variable`.
- `dir` is `ls -C -b` and `vdir` is `ls -l -b`; they are separate commands sharing the implementation.

## Extensions

Per decision 0005 every departure from GNU is listed here.

- `--json`: a JSON array of the listed files in the order the text form prints them (fields as for `stat --json`). A long option GNU does not define, so it never changes the meaning of a GNU option; it is rejected (with a message) when combined with options that would define text layout or units, and is listed in `--help` as a non-GNU line. Off unless given; the default output is byte-for-byte GNU. Library callers get it through the `json` field of the options, default false. Covered by `test/test_ls_json.sh` (which also checks the GNU path through `test/test_ls.sh`). Rules: `docs/decisions/0003-json-output.md`.

- Diagnostic (decision 0005, 2026-11-19): when an allocation fails while listing, GNU's `xalloc_die` prints `ls: memory exhausted` and exits 2. Ours keeps listing what it could, then prints `ls: memory exhausted: the listing is incomplete` and exits 2 (the same status). Stdout up to that point is the (partial) listing, where GNU stops at once. Library users get the `out_of_memory` event. Covered by `test/test_ls_extras.sh`. Considered and not changed: `not listing already-listed directory` (GNU's wording is tested against GNU and is clear), write errors (already reported with the system's reason, as GNU does).

## Known deviations and gaps

- User and group names come from `/etc/passwd` and `/etc/group`, then from the name service cache daemon (nscd, nsncd or unscd) if one is running; no NSS module is loaded. GNU asks the C library, which knows more sources. With no such daemon, for accounts that exist only in LDAP, SSSD, systemd-homed or as systemd dynamic users, `ls -l` prints the numbers, and the JSON `user` and `group` fields are null.
- Only the C locale is modelled: names sort bytewise, only ASCII counts as printable (with `-q` every other byte becomes `?`), `locale` quoting uses `'`, and month names are English. GNU in a UTF-8 locale differs.
- Capability colouring (`ca=`) is implemented (a regular file with a `security.capability` attribute gets the `ca` colour, after setuid and setgid and before `ex`), but cannot be compared with the reference binary: the Ubuntu GNU ls 9.7 used here is built without libcap and never colours capabilities. Covered by `test/test_ls_extras.sh` against the documented rule only. A GNU ls built with libcap decides with `cap_get_file`; ours checks only that the attribute exists.
- SELinux contexts are read from the `security.selinux` attribute only; ACLs are detected through the `system.posix_acl_*` attributes, so `+` appears only when the file system exposes them.
- The terminal is not put into raw mode. SIGHUP, SIGINT, SIGPIPE, SIGQUIT, SIGTERM, SIGALRM and SIGTSTP are caught while colouring (unless ignored) and the colour is reset before the signal takes its default action; SIGTSTP stops the process and the listing continues after SIGCONT. The handlers record the signal and are acted on between names, as in GNU, so a signal that arrives while output is blocked takes effect when the write returns. Installed only by the command (`Options.restore_color_on_signal`), because they are process-wide; the `sys.catchSignals` family is a new row in decision 0002. The structured API installs none.
- `Entry` gives `link_target_ok` and the `-F` indicator only when an indicator style or colour needs the target's metadata (as in the text listing). `walk` always collects every field, so it stats each file even for names-only options.
- A directory's contents are not streamed: all names of one directory are held in memory (except for the `-U1` case, which GNU also streams).

## Tests

`sh test/test_ls.sh`: 1291 differential cases against GNU ls 9.7 (C locale) covering sorting, formats and widths, long format, time styles and zones, all quoting and indicator styles, ignore patterns, recursion and loop detection, dereference options, `--dired`, `--zero`, hyperlinks, LS_COLORS parsing and terminal output through `script`, plus `dir` and `vdir`.

`sh test/test_ls_json.sh`: 44 checks of `--json`: entries and order against GNU `ls -1` for about 30 option combinations (sorts, `-a`/`-A`, `-d`, `-R`, several operands, `--hide`, `-I`, `-B`, `-L`, `-H`), every metadata field against GNU `stat` for each listed path, `dir` and `vdir`, and that layout options do not change the output.

`sh test/test_ls_extras.sh`: 11 checks of the memory-exhausted diagnostic, capability colouring (needs `setcap` and `unshare -rm`, skipped otherwise) and the colour reset on SIGTERM. The structured API is covered by unit tests in `src/lib/ls.zig` (run through `zig build test`).

## Not yet done

- Not run under multicall dispatch.
- Not run on Windows or macOS.

## Locale

- In a UTF-8 locale printable characters of names are shown and measured in columns. Sorting is by bytes (no locale collation), `--quoting-style=locale` keeps ASCII quotes, and in column output a name that is not valid UTF-8 counts as width 0 where GNU 9.7 pads one column more.
