# find: compatibility record

Status: implemented with the gaps listed below; differential tests pass against GNU find 4.10. Date: 2026-11-07

Library: `util_core.find` (`src/lib/find.zig`); `src/commands/find.zig` is the thin wrapper (decision 0004).

## Reference

GNU findutils 4.10.0 (`/usr/bin/find --version` on the development machine). Consulted 2026-11-07: the GNU find manual (https://www.gnu.org/software/findutils/manual/html_mono/find.html) and POSIX.1-2024 find, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/find.html. Behaviour was checked by differential tests against the GNU binary (`sh test/test_find.sh`). Where POSIX and GNU differ, the text below says which one we follow.

## Supported options

- `-H, -L, -P`: Symbolic link handling: command-line only, always, never (default).
- `-O level, -D opts`: Accepted; optimisation levels and debug options have no effect (-D help lists them).
- `-maxdepth N, -mindepth N, -depth/-d, -mount/-xdev, -noleaf, -ignore_readdir_race, -follow, -daystart, -warn/-nowarn`: Traversal options.
- `-name, -iname, -path/-wholename, -ipath, -lname, -ilname, -regex, -iregex, -regextype`: Name tests (fnmatch globs; regular expressions default to the Emacs syntax).
- `-type, -xtype, -size, -perm, -user, -group, -uid, -gid, -nouser, -nogroup, -links, -inum, -samefile, -empty, -fstype, -readable, -writable, -executable`: File property tests.
- `-atime, -ctime, -mtime, -amin, -cmin, -mmin, -used, -newer, -anewer, -cnewer, -newerXY`: Time tests; X and Y are a, c, m (and t for a date string); B (birth time) is rejected as GNU does here.
- `-print, -print0, -printf, -fprint, -fprint0, -fprintf, -ls, -fls`: Output actions; -printf supports all GNU directives and flags.
- `-exec, -execdir, -ok, -okdir (; and +), -delete, -prune, -quit`: Command, removal and control actions.
- `( ) ! -not -a -and -o -or ,`: Operators with GNU's precedence and error messages.
- `--help, --version`: Print help or version and exit.
- `-json` (extension action, not in GNU find): like `-print`, but one JSON object and a newline for each file that reaches it, so output streams one object per line. The object has the fields of `ls --json` (docs/compatibility/ls.md): `dir` and `name` are the path split at its last slash (a path with no slash has a null `dir`), then type, size, mode, owner, times and `link_target`. Symbolic links follow `-H`/`-L`/`-P` as `-ls` does. It counts as an action, so no implicit `-print` is added. Listed in `--help` as a non-GNU line. Rules: `docs/decisions/0003-json-output.md`.

## Supported behaviour

- Entries are visited in readdir order (fts without a comparison function); `-depth` visits directories after their contents.
- If the expression has no action other than -prune or -quit, `-print` is added.
- As GNU find, the walk works relative to the open directories: tests, `-delete` and the directory listing use the entry in the directory that was listed, and a directory replaced by a symbolic link during the walk is not followed under `-P` (it is reported, as is one replaced by another directory). Paths longer than PATH_MAX are walked. Unlike GNU, the walk stops with `File name too long` below 10000 levels (4000 in a debug build) or 64 KiB of path.
- `-exec ... +` batches arguments (up to 128 KiB per command line, as GNU find; less where the system's limit is lower) and runs the rest at the end; `-execdir` runs in the file's directory with a `./name` argument. That directory is the one the walk has open (for a start point, its parent as it was when the walk of that start point began), so renaming things in the tree cannot send the command elsewhere. A batched `-execdir ... +` runs when the walk moves to another directory, as in GNU find.
- As GNU does, `-execdir` and `-okdir` are refused, before anything is searched, when PATH has an empty element, `.` or any other relative directory, since the program would be looked up inside the searched tree. An unset PATH is accepted. On Windows the system would also look for a bare program name in the directory the command runs in; there find (and xargs) look the name up in the absolute PATH entries themselves, with PATHEXT, and start it by its full path. A name that PATH does not have is reported as not found (checked under wine, not on Windows itself).
- On a terminal, `-print`, `-fprint`, `-printf` and `-fprintf` show unprintable characters of path names and link targets as `?`, as GNU find does; other destinations and `-print0` are byte-exact. The set of printable characters in UTF-8 locales comes from util-core's Unicode tables, which can be older than the system's, so a recently assigned character may show as `?`. (`-json`, an extension, is JSON-escaped only.) The library does this only when `RunOptions.terminals` is set.
- Symbolic-link loops under -L are reported like GNU (`File system loop detected`), as are links that cannot be followed (a loop of links is left out; below a non-directory the link itself is tested; after another failure only the name is known). `-delete` of a link followed to a directory is refused (`Not a directory`), as GNU does.
- The minute tests (-amin/-cmin/-mmin/-used) round up and the day tests round down, as GNU's pred_timewindow does.

## Extensions

- `-json` action (not in GNU find): one JSON object per file, see "Supported options" above. Applies only when the action is given; listed in `--help` as a non-GNU line; the GNU path is unchanged. Covered by `test/test_find_json.sh` (which also compares the matched files with GNU `-print`).
- Library only (`util_core.find`): `find.walk` calls a visitor for every entry without any expression; `Expr.run` takes a `Confirm` callback for `-ok`/`-okdir` instead of reading the terminal. The executable never uses these differently from GNU.

## Known deviations and gaps

- On Windows only, `-delete` without a starting directory is refused (status 1, nothing is searched or deleted), where GNU takes the current directory: PowerShell drops an empty argument to a program named `find.exe`, which would turn `find $dir -delete` into that. `find . -delete` works. `-exec` and the other actions are not refused.
- User and group names come from `/etc/passwd` and `/etc/group`, then from the name service cache daemon (nscd, nsncd or unscd) if one is running; no NSS module is loaded. GNU asks the C library, which knows more sources. With no such daemon, for accounts that exist only in LDAP, SSSD, systemd-homed or as systemd dynamic users, `-user NAME` and `-group NAME` do not know them, `-nouser` and `-nogroup` take them for missing, and `-ls` and `-printf` give numbers.
- The locale decides only between bytes and UTF-8: in a UTF-8 locale names are matched as characters (`-name`, `-path`, `-lname`, `-regex`) and quoted as such in messages; other multibyte character sets are not handled.
- `-regex` accepts Emacs, POSIX basic and extended syntax by translating them to the regex-zig Perl dialect; leftmost-longest alternation is not emulated, which makes no difference here since the whole path must match.
- -context (SELinux), -D tracing output and the optimiser (-O) are not implemented.
- `-fstype` reads /proc/self/mountinfo; file systems not listed there report `unknown`.

## Tests

`sh test/test_find.sh`: about 2,200 differential cases against GNU find 4.10 on a fixture tree with symlinks, loops, fifos, odd names, old timestamps and unreadable directories (tests, -printf directives, -exec/-ok with scripted answers, -delete and file-system changes compared with run_tree, error messages and exit statuses).

`sh test/test_find_json.sh`: 37 checks of `-json`: the files matched and their order against GNU `find -print` for about 25 expressions (`-type`, `-name`, `-iname`, `-maxdepth`, `-mindepth`, `-depth`, `-prune`, `-size`, `-newer`, `-perm`, `-empty`, `-links`, `-path`, `-xtype`, `-not`, `-o`, several roots, `-L`, `-H`, `-P`), and size, mode, type, link count, inode, owner, link target and mtime for every file against GNU `find -printf`, with and without `-L`.

## Not yet done

- Not run under multicall dispatch.
- Not run on Windows or macOS.
