# NAME

locate - find files by name in a prebuilt database

# SYNOPSIS

    locate [OPTION]... PATTERN...
    locate --help | --version

# DESCRIPTION

Find files by name in a prebuilt database.

locate answers "where is that file?" almost instantly, without walking the disk. It reads a database of path names that `updatedb(8)` built earlier, filters the names against your patterns, and prints those that match. Because it reads a snapshot, it does not know about files created after the last `updatedb` run, and it still lists files that have since been deleted (use **-e** to filter those out). Use `find(1)` when you need current data or tests on size, time, owner or type.

```text
 updatedb ----walk file system----> locate database (LOCATE02 or slocate)
                                          |
 locate PATTERN... --read, decode---+--> match --> [-e/-E check] --> stdout
                                                          limit, count, JSON
```

## Which database is read

1. **-d**/**--database** if given (a colon separated list; `-` means standard input, readable once), otherwise
2. the environment variable LOCATE_PATH (same syntax), otherwise
3. `/usr/local/var/locatedb`.

An empty element of the list means the default database. All databases of the list are searched in order and the limit (**-l**) and count apply to the total. A database that cannot be opened is reported (`locate: 'NAME': No such file or directory`); the old bigram format, a truncated or corrupt file are reported as warnings and the file is skipped. The database format is recognised by its first bytes (`\0LOCATE02`, or slocate); updatedb writes both.

## Pattern semantics

Each PATTERN is tested against every stored path. There are three kinds, chosen per pattern:

- A pattern with no `*`, `?`, `[` or `\` is a plain substring: `locate foo` finds every path that contains `foo` anywhere.
- A pattern with any of those characters is a shell glob (`fnmatch`) that must match the whole name (the whole path, or with **-b** the last component). `*` and `?` also match `/`, and a leading dot is not special. `locate '*.md'` therefore finds all names ending in `.md`.
- With **-r** every pattern is a regular expression, and it may match anywhere in the name (unanchored; use `^` and `$`). The syntax is Emacs by default; see **--regextype**.

By default a name is printed if ANY pattern matches; with **-A** ALL patterns must match. Matching is case sensitive unless **-i** is given. In a UTF-8 locale a pattern and a name are also matched character by character, so that `?` and a bracket expression take a whole character, `-i` ignores the case of letters outside ASCII and a regular expression counts characters; otherwise matching is by bytes.

`-b` (basename) tests only the last path component, and a glob without metacharacters is matched as `*PATTERN*`, so `locate -b notes` finds `/x/notes.md`. Use **-w** (the default) for patterns that contain `/`.

# OPTIONS

-d, --database=PATH
: Colon-separated list of databases (default LOCATE_PATH, then /usr/local/var/locatedb).

-b, --basename / -w, --wholename
: Match the base name only, or the whole path (default).

-i, --ignore-case
: Case-insensitive matching.

-r, --regex / --regextype=TYPE
: Patterns are regular expressions of the given findutils dialect.

-A, --all
: All patterns must match (default: any).

-c, --count, -l N, --limit=N
: Print only a count, or stop after N matches.

-e, -E, --existing, --non-existing
: Only print entries that still exist (or no longer exist).

-S, --statistics, -0, --null, -p, --print
: Print database statistics; separate names with NUL instead of newline; `-p` (--print) prints the names as well as the count (`-c`) or statistics (`-S`).

-L, --follow, -P, -H, --nofollow
: With `-e`, follow symbolic links when checking that an entry still exists (`-L`, --follow; the default), or not (`-P`, `-H`, --nofollow).

-m, --mmap, -s, --stdio
: Accepted for compatibility with other locate implementations; they select how the database is read in those programs and have no effect here.

--max-database-age D
: Warning threshold for old databases, in days. As in GNU locate a negative number is accepted and never warns.

--json[=array|lines]
: Print the matching names as JSON objects `{"path": name}` (with `path_bytes`, in hex, when the name is not valid UTF-8) instead of text. FORM is `array` (the default: one array) or `lines` (one object per line, written as the names are found). The options that choose which names match (`-b`, `-i`, `-r`, `-A`, `-e`, `-E`, `-l`, `-d`) apply. With `-c` the output is one object `{"count": n}`. Names are never replaced by `?` as on a terminal. It cannot be combined with `-0` or `-S`. Not in GNU locate.

--help, --version
: Print help or version and exit.

# OPTION DETAILS

-d PATH, --database=PATH
: Colon separated databases. Replaces LOCATE_PATH and the built-in default; repeated **-d** keeps the last. `-d -` reads one database from standard input. A missing file prints `locate: 'PATH': No such file or directory`; observed: no further databases of the list are searched after such an error and the exit status is 0 (unverified against GNU).

-b, --basename / -w, --wholename, --wholepath
: Match against the last path component, or against the whole path (default). The last one given wins.

-i, --ignore-case
: Case-insensitive matching for globs, substrings and regular expressions.

-r, --regex, --regextype=TYPE
: Treat patterns as regular expressions. TYPE (a findutils name): `findutils-default` (same as `emacs`), `emacs`, `ed`, `grep`, `posix-basic`, `posix-extended`, `posix-egrep`/`egrep`, `posix-awk`/`awk`/`gnu-awk`, `posix-minimal-basic`, `sed`. **--regextype** alone does not turn **-r** on; give both. An unknown name gives `Unknown regular expression type 'foo'; valid types are ...`. In Emacs syntax `(` is a literal and `\(` is a group, so `-r '('` just matches nothing and `-r '\('` gives `Unmatched ( or \(`.

-A, --all
: A name must match every pattern.

-c, --count
: Print only the number of matching names. With **-l N** the count stops at N. Prints `0` and exits 1 if nothing matched. With **-p**, the names are printed as well as the count.

-l N, --limit=N
: Stop after N matches. N must be a non-negative decimal integer: `invalid -l argument 'abc'`, `-l argument 'N' too large`. `-l 0` prints nothing and exits 0.

-e, --existing / -E, --non-existing
: After a match, `stat` the path and print it only if it exists (**-e**) or if it does not (**-E**), which also finds stale entries. Existence is checked following symbolic links (**-L**, default) or not (**-P**, **-H**, **--nofollow**), so a dangling link counts as missing under **-L** only. Checking slows locate and shows the live state, not the snapshot. With an slocate database of non-zero security level, **-e** is forced and **-E** is not usable (warnings are printed).

-0, --null
: End each name with NUL instead of newline (use with `xargs -0`). Names are then printed byte for byte. The number printed by **-c** still ends in a newline.

-p, --print
: With **-c** or **-S**, also print the names (otherwise these suppress them).

-S, --statistics
: Print statistics about each database (format, size, number of names, name length, names containing whitespace, newlines or high-bit bytes, compression ratio) instead of searching. Patterns are not required with **-S**. `locate -S -d db1`.

--max-database-age D
: Warn when a database is older than D days (default 8): `locate: warning: database 'NAME' is more than 8 days old (actual age is 2539.0 days)`. It is a warning only; the search still runs and the status is not affected. Empty or non-numeric D is an error.

-L, --follow / -P, -H, --nofollow
: Symlink handling for **-e**/**-E**; see above. Without **-e** or **-E** they do nothing.

-m, --mmap, -s, --stdio
: Accepted and ignored.

--json[=array|lines]
: JSON output of the matching names. See OUTPUT. Not in GNU.

--
: Ends options; use for patterns that start with `-`: `locate -- -rc`.

# OPERANDS

PATTERN
: One or more patterns (see DESCRIPTION). At least one is required unless **-S** is given: `locate: pattern argument expected` and `Try 'locate --help' for more information.` (status 1). Quote globs so that the shell does not expand them against the current directory.

# INPUT

The database only, and standard input when `-d -` is used. The LOCATE02 format stores names sorted and front-coded (each entry says how many leading bytes it shares with the previous one), so locate decodes entries in order and must read the whole file for a full search; a limit stops early. A database is typically 1/3 to 1/10 the size of the name list. Format details are in locatedb(5).

# OUTPUT

Standard output
: One matching path per line, in database order (which is the sorted order produced by updatedb, so a plain `locate` is already sorted for each database). On a terminal unprintable bytes of a name are shown as `?`; in a pipe, a file, and with **-0** they are exact. **-c** prints one number. **-S** prints a report.

Standard error
: Warnings (old database, missing database, corrupt database) and usage errors, prefixed `locate: `.

JSON output
: `--json` / `--json=array` prints one array of objects `{"path":"..."}`. `--json=lines` prints one object per line while matching. A name that is not valid UTF-8 has `path_bytes`, the bytes in hexadecimal. With **-c** one object `{"count":4}` is printed. **--json** cannot be combined with **-0** or **-S** (`locate: --json cannot be combined with -0`).

# EXAMPLES

Build a small database and search it (these were run; paths shortened):

    updatedb --localpaths="$PWD/proj" --output="$PWD/proj.db"
    locate -d proj.db notes
    /home/me/proj/d/sub/notes.md

Case-insensitive, whole path, two patterns that must both match:

    locate -d proj.db -i -A sub report

Basename glob and regular expression:

    locate -d proj.db -b '*.md'
    locate -d proj.db -r 'sub/[a-z]*\.md$'

Count and limit:

    locate -d proj.db -c sub
    4
    locate -d proj.db -l 2 sub

Hide deleted files and use NUL separators for xargs:

    locate -d proj.db -e -0 '*.log' | xargs -0 ls -l

Find stale entries (still in the database, gone from disk):

    locate -d proj.db -E notes

Statistics of the database (names, size, compression):

    locate -d proj.db -S

Names as JSON, one object per line:

    locate -d proj.db --json=lines -l 1 sub
    {"path":"/home/me/proj/d/sub"}

Use several databases (system and per-user):

    LOCATE_PATH=/var/lib/plocate/locatedb:$HOME/.cache/my.db locate wanted

# DIAGNOSTICS

locate: pattern argument expected
: No pattern was given. Status 1.

locate: 'NAME': No such file or directory
: The database does not exist. Run `updatedb` (as a user who can write the location) or pass **-d** with an existing file. See OPTION DETAILS for how this affects the status.

locate: Old-format locate database 'NAME' is too short to be valid
: The file is not a LOCATE02 database (empty, truncated, or text). Also `old-format locate database NAME is not supported` for the old bigram format, and `locate database NAME is corrupt or invalid`. Rebuild it with updatedb. Status 1.

locate: warning: database 'NAME' is more than N days old (actual age is X days)
: Informational. Rerun updatedb (often from cron or a systemd timer) or raise **--max-database-age**.

locate: invalid -l argument 'abc' / --limit argument ... too large
: Bad **-l** value.

locate: Unknown regular expression type 'foo'; valid types are ...
: Bad **--regextype**.

locate: --json cannot be combined with -0 (or --statistics)
: Conflicting output options.

locate: invalid argument 'x' for '--json': use 'array' or 'lines'
: Bad form for **--json=**.

# TROUBLESHOOTING

A file I just created is not found
: The database is a snapshot. Run `updatedb`, or use `find`.

A deleted file is listed
: Same cause; use **-e** to filter, or rebuild.

Too many matches, e.g. `locate conf`
: A plain word is a substring match against the whole path, including directory names. Use **-b**, an anchored regex (`-r '/conf$'`) or a glob (`'*/conf'`).

Glob finds nothing
: The shell expanded it, or the pattern lacks `*`: a glob must match the entire name. Quote it, and add `*` at each end if you mean "contains".

No output and exit status 1 with no message
: Nothing matched. Check **-i**, and that the database holds the tree (`locate -S`).

Results include files other users should not see
: The database holds every name updatedb could read; see updatedb(8) about **--localuser**.

# SECURITY CONSIDERATIONS

The database is world readable by default, so any user can learn names of files that they cannot read. Build a database for a less privileged user with `updatedb --localuser=USER`. On a terminal locate masks control characters in names to prevent escape-sequence injection; in a pipe the names are exact, so treat them as untrusted when you pass them on (prefer **-0** and `xargs -0`).

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | A match was found (or only statistics/count requested). |
| 1 | No match, or an error occurred. |


# ENVIRONMENT

LOCATE_PATH (locate); FINDOPTIONS, SEARCHPATHS, NETPATHS, PRUNEPATHS, PRUNEFS, LOCATE_DB (updatedb). Locale variables are ignored.

# STANDARD STREAMS

Results go to standard output; diagnostics go to standard error prefixed with the command name.

As in GNU locate, when standard output is a terminal each unprintable character of a matching name is shown as `?`, so that a name in the database cannot send control sequences to the terminal. In the C locale that is every byte outside printable ASCII. Pipes, files and -0 get the names byte for byte.

# COMPATIBILITY

Reference: GNU findutils 4.10.0 (`locate`/`updatedb`). The oracle binaries are built from the findutils-4.10.0 source tarball by `tools/build-gnu-findutils.sh` into `~/.cache/util-core/findutils`; the suites skip if that is absent. Behaviour was checked against the GNU binaries run with LC_ALL=C.

See docs/compatibility/locate.md for details.

# LIMITATIONS

- The old (bigram) database format is not supported.

# SEE ALSO

updatedb(8), find(1), xargs(1), ls(1), locatedb(5), fnmatch(3), regex(7), docs/compatibility/locate.md

# VERSION

This manual describes util-core 0.6.3.

