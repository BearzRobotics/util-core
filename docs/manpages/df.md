# NAME

df - report file system space usage

# SYNOPSIS

    df [OPTION]... [FILE]...
    df --help | --version

# DESCRIPTION

Report file system space usage.

# OPTIONS

-a, --all
: Include pseudo, duplicate and inaccessible file systems.

-B, --block-size=SIZE, -k, -m, -h, -H, --si
: Size units; DF_BLOCK_SIZE, BLOCK_SIZE and BLOCKSIZE are honoured.

-i, --inodes
: Inode information instead of block usage.

-l, --local
: Only local file systems.

--output[=FIELD_LIST]
: Choose columns: source, fstype, itotal, iused, iavail, ipcent, size, used, avail, pcent, file, target.

-P, --portability
: POSIX output format.

--sync, --no-sync
: Accepted; sync(2) is not needed on Linux.

--total
: Produce a grand total.

-t, --type=TYPE, -x, --exclude-type=TYPE, -T, --print-type
: Select, exclude and show file system types.

--help, --version
: Print help or version and exit.

--json[=lines]
: Print one JSON array of file system entries (sizes in bytes). Cannot be combined with `-B`, `-h`, `-H`, `-k`, `-m`, `-i`, `-P`, `-T` or `--output`. Not in GNU df. With `=lines` the same objects come one per line with no array around them.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

# OPTION REFERENCE

Every option as `df --help` lists it, with its long names. Descriptions follow the built-in help.

-a, --all
: include pseudo, duplicate, inaccessible file systems

-B, --block-size=SIZE
: scale sizes by SIZE before printing them; e.g., '-BM' prints sizes in units of 1,048,576 bytes; see SIZE format below

-h, --human-readable
: print sizes in powers of 1024 (e.g., 1023M)

-H, --si
: print sizes in powers of 1000 (e.g., 1.1G)

-i, --inodes
: list inode information instead of block usage

-k
: like --block-size=1K

-l, --local
: limit listing to local file systems

--no-sync
: do not invoke sync before getting usage info (default)

--output[=FIELD_LIST]
: use the output format defined by FIELD_LIST, or print all fields if FIELD_LIST is omitted

-P, --portability
: use the POSIX output format

--sync
: invoke sync before getting usage info

--total
: elide all entries insignificant to available space, and produce a grand total

-t, --type=TYPE
: limit listing to file systems of type TYPE

-T, --print-type
: print file system type

-x, --exclude-type=TYPE
: limit listing to file systems not of type TYPE

-v
: (ignored)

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
| 1 | An error occurred (or, for check-style modes, a check failed). |


# ENVIRONMENT

none (locale variables are ignored; behaviour is that of the C locale)

# STANDARD STREAMS

Results go to standard output; diagnostics go to standard error prefixed with the command name.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/df --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "df invocation" (`info '(coreutils) df invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/df-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), df, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/df.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_df.sh`).

See docs/compatibility/df.md for details.

# LIMITATIONS

- Only /proc/self/mountinfo is read (no /etc/mtab fallback); without it df fails with the `cannot read table of mounted file systems` diagnostic.
- Remote file system detection uses the same name rules as GNU but the file systems are never contacted before statfs.
- C locale only: control characters in names become `?` and wide characters are counted as bytes.

# SEE ALSO

docs/compatibility/df.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.1.

