# NAME

touch - change file timestamps, or create empty files

# SYNOPSIS

    touch [OPTION]... FILE...
    touch --json-in [OPTION]... < records
    touch --help | --version

# DESCRIPTION

**touch** updates the access time (atime) and modification time (mtime) of each FILE, by default both to the current time. A FILE that does not exist is created empty (mode 0666 minus the umask) unless **-c** or **-h** is given, which makes `touch` the usual way to create an empty file or to bump a file's timestamp so that `make` and backup tools notice (or ignore) it.

The new times come from, in order of precedence, **-r FILE** (another file's times), **-d STRING** (a date string, possibly relative to **-r**'s time), **-t STAMP** (POSIX time), or else the current time. **-a** and **-m** choose which of the two timestamps change; the other one is kept. The change time (ctime) of the file always becomes "now" and cannot be set; this is a property of the file system.

Times have nanosecond resolution when the file system supports it. The inode ctime update means that `touch -d` cannot hide that a file was modified.

# CONVENTIONS

Times are shown in the local time zone given by `TZ` (default: the system zone). **--** ends options. `-` as a file means standard output. Argument forms: see **-d** and **-t**.

# OPTIONS

-a
: Change only the access time. May be combined with **-m** (then both).

-m
: Change only the modification time.

--time=WORD
: Select which time to change, like **-a** or **-m**: **atime**, **access** or **use** mean access time; **mtime** or **modify** mean modification time. Unambiguous prefixes work (`--time=a`). Other words: `invalid argument 'bogus' for '--time'` followed by the valid list.

-c, --no-create
: Do not create files that do not exist; a missing file is silently skipped (status 0).

-d, --date=STRING
: Use STRING instead of the current time. STRING is a free-form GNU date string: `2020-01-02 03:04:05`, `2024-02-29 12:00:00.123456789`, `@86400` (seconds since the epoch), `yesterday`, `2 hours ago`, `last friday`, `2024-02-29 12:00:00 UTC`. Without a zone it is taken in `TZ`. With **-r**, relative words such as `+1 day` are applied to the reference file's times (`touch -r a -d '+1 day' b`). `-d now` with neither **-a** nor **-m** behaves as if **-d** were absent. An unparsable string fails with `touch: invalid date format 'garbage'`.

-t STAMP
: Use the POSIX time `[[CC]YY]MMDDhhmm[.ss]`: `202201020304.05` is 2022-01-02 03:04:05; `1301010000` is 2013-01-01 00:00 (two-digit year, 69-99 means 19xx and 00-68 means 20xx); `12312359.60` allows second 60 and rolls over to the next minute (2027-01-01 00:00:00 in the test). Invalid: `touch: invalid date format '99'`. Not combinable with **-d** or **-r**: `touch: cannot specify times from more than one source`.

-r, --reference=FILE
: Use FILE's access and modification times. Follows symbolic links unless **-h** is given, in which case the link's own times are used. A missing FILE: `touch: failed to get attributes of 'nonex': No such file or directory`.

-h, --no-dereference
: If FILE is a symbolic link, change the link's own timestamps instead of the file it points to; implies **-c**. Does nothing about the target. (`touch -h missing` fails with `setting times of 'missing': No such file or directory`, as GNU does.)

-f
: Ignored (historical).

--json-in
: Take the files from JSON records on standard input, one array or one object per line, as `ls --json` and `find -json` write them: each file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands. Nothing is read as JSON without this option. Not in GNU touch. A `path` containing U+FFFD with no `path_bytes` is refused.

--help, --version
: Print help or version on standard output and exit 0.

# OPERANDS AND SPECIAL VALUES

At least one FILE (`touch: missing file operand`). The name `-` means standard output: `touch - > file` sets the times of the file that standard output is open on (use `./-` for a file really called `-`). A directory can be touched (its times change; no file is created in it). The obsolete `touch MMDDhhmm file` form (a leading time operand) is **not** supported; use **-t**. Names are not expanded or interpreted.

# TIME SOURCE PRECEDENCE

    -t STAMP ----------------------> that time (error with -r or -d)
    -r FILE [-d STRING] -----------> FILE's times; STRING applied relative to
                                      each of them (-d may be relative)
    -d STRING (no -r) -------------> parsed relative to now
    nothing / -d now (both times) --> the current time, taken by the kernel
                                      (UTIME_NOW), so it is exact
    -a / -m / --time ---------------> which of the two times is written
                                      (the other one is left as it is)

# INPUT, OUTPUT AND STREAMS

Nothing is printed on success. Diagnostics go to standard error: `touch: cannot touch 'nodir/x': No such file or directory`, `touch: setting times of 'x': Operation not permitted`. Standard input is read only with **--json-in**.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Every file was touched (or deliberately skipped by **-c**/**-h** when missing). |
| 1 | Usage error, invalid date or time, missing reference, or any file could not be created or have its times set. |

# ENVIRONMENT

TZ
: Time zone used to interpret **-d** and **-t** without an explicit zone (`TZ=UTC touch -d '2024-02-29 12:00:00' f`). Other locale variables are ignored.

# FILES

To create a file you need write and search permission on its directory. To set the times to arbitrary values you must own the file (or be root, or have CAP_FOWNER). To set them to "now" without owning it, write permission on the file is enough. Existing files need no content access; their contents are never read or changed.

# EXAMPLES

Create an empty file, or update an existing one to now:

    touch notes.txt

Set both times to a moment, then only the access time:

    touch -d '2020-01-02 03:04:05' a
    touch -a -d 2021-05-06 a

POSIX stamp form (2022-01-02 03:04:05, local zone):

    touch -m -t 202201020304.05 a

Copy another file's times, or one day later than another file:

    touch -r a b
    touch -r a -d '+1 day' b

Update the time of a file only if it already exists (never create it):

    touch -c stamp-file

Set a symbolic link's own timestamps:

    touch -h -d 2010-01-01 sl

Time in a specific zone, without changing TZ for anything else:

    TZ=UTC touch -d '2024-02-29 12:00:00' f

Touch every file listed as JSON records, with the same date:

    ls --json n h | touch --json-in -d 2003-03-03

Create files whose names start with a dash:

    touch -- -x

# TROUBLESHOOTING

`touch: missing file operand`
: Give at least one FILE.

`touch: invalid date format 'garbage'`
: **-d** could not parse the string; test it with `date -d STRING`. For **-t** check the digit count: `[[CC]YY]MMDDhhmm[.ss]` has 8, 10 or 12 digits before the optional `.ss`.

`touch: cannot specify times from more than one source`
: **-t** cannot be mixed with **-d** or **-r**. (**-r** with **-d** is allowed.)

`touch: failed to get attributes of 'nonex': No such file or directory`
: The **-r** reference does not exist.

`touch: cannot touch 'nodir/x': No such file or directory`
: The directory part of the name is missing. `mkdir -p` it first.

`touch: cannot touch 'dd/new': Permission denied`
: No write permission on the directory (to create), or on the file when setting times to now.

`touch: setting times of 'f': Operation not permitted`
: You do not own the file, and asked for a specific time. Only the owner or root can set arbitrary times; `touch f` (to now) needs only write access.

`touch: invalid argument 'bogus' for '--time'`
: Use atime/access/use or mtime/modify.

`touch: setting times of 'brandnew': No such file or directory` with **-h**
: **-h** does not create files.

Time looks wrong by hours: the string was interpreted in `TZ` (local); add `UTC` or an offset (`-d '2024-02-29 12:00 +0000'`), or set `TZ=UTC`. `stat -c %y f` and `ls --full-time f` show the stored time with zone.

# CAVEATS

Times before 1970 and in the far future work when the file system supports them (`1969-12-31 23:59:59.5`, `1900-01-01` and `2040-01-01` were accepted in the test). File systems round times to their own resolution (for example 2 seconds on FAT). Setting a time in the future is allowed. **touch** does not preserve ctime. If `noatime` or `relatime` is set, ordinary reads do not update the atime, so only `touch -a` changes it.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/touch --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "touch invocation" (`info '(coreutils) touch invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/touch-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), touch, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/touch.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_touch.sh`).

See docs/compatibility/touch.md for details.

# LIMITATIONS

- The obsolete `touch MMDDhhmm file` form is not supported (GNU 9.7 itself only enables it for POSIX2 versions before 200112).
- `--help` omits the "GNU coreutils online help" footer.


# SEE ALSO

date(1), stat(1), ls(1), truncate(1), utimensat(2), docs/compatibility/touch.md, docs/architecture.md

# VERSION

This manual describes util-core 0.7.0.
