# NAME

locate - find files by name in a prebuilt database

# SYNOPSIS

    locate [OPTION]... PATTERN...
    locate --help | --version

# DESCRIPTION

Find files by name in a prebuilt database.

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
: Warning threshold for old databases.

--json[=array|lines]
: Print the matching names as JSON objects `{"path": name}` (with `path_bytes`, in hex, when the name is not valid UTF-8) instead of text. FORM is `array` (the default: one array) or `lines` (one object per line, written as the names are found). The options that choose which names match (`-b`, `-i`, `-r`, `-A`, `-e`, `-E`, `-l`, `-d`) apply. With `-c` the output is one object `{"count": n}`. Names are never replaced by `?` as on a terminal. It cannot be combined with `-0` or `-S`. Not in GNU locate.

--help, --version
: Print help or version and exit.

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

docs/compatibility/locate.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.1.

