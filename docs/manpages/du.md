# NAME

du - estimate file space usage

# SYNOPSIS

    du [OPTION]... [FILE]...
    du [OPTION]... --files0-from=F
    du --help | --version

# DESCRIPTION

Estimate file space usage.

# OPTIONS

-A
: Short for `--apparent-size`.

-a, --all
: Write counts for all files, not just directories.

--apparent-size, -b, --bytes
: Apparent sizes (`st_size` of regular files and symbolic links; 0 otherwise).

-B, --block-size=SIZE, -k, -m, -h, --si
: Size units, including the `human-readable` and `si` specifications; DU_BLOCK_SIZE, BLOCK_SIZE and BLOCKSIZE are honoured.

-c, --total
: Produce a grand total.

-d, --max-depth=N, -s, --summarize
: Limit the depth of printed entries.

-D, -H, --dereference-args, -L, --dereference, -P, --no-dereference
: Symbolic link handling.

-l, --count-links
: Count hard-linked files each time.

-S, --separate-dirs
: Directories exclude the size of their subdirectories.

-t, --threshold=SIZE
: Hide entries smaller (positive SIZE) or larger (negative SIZE) than SIZE.

--time[=WORD], --time-style=STYLE
: Show the latest modification (or atime, ctime) time; `full-iso`, `long-iso`, `iso`, `+FORMAT`; TIME_STYLE is honoured.

--inodes
: Count inodes instead of blocks.

-x, --one-file-system
: Skip directories on other file systems.

--exclude=PATTERN, -X, --exclude-from=FILE
: Skip entries matching a shell pattern (matched against the whole path and every suffix that follows a slash).

-0, --null, --files0-from=F
: NUL-terminated output and input lists.

--help, --version
: Print help or version and exit.

--chart[=N]
: Draw the N (default 24) biggest files and directories below each argument as a tree that grows upwards from it, each with its size, a bar and its percentage; the light part of a bar is its directory's share. Sizes are as with `-h` unless a unit option or `--inodes` says otherwise. `-s`, `-d`, `-x`, `-t`, `--exclude` and `-A` apply; `--json`, `-0`, `-c` and `--time` do not combine with it. The width is `COLUMNS`, the terminal's, or 80; lines are ASCII outside a UTF-8 locale. Not in GNU du.

--json[=lines]
: Print one JSON array with one object per line du would print (`path`, `size` in bytes, `inodes`, `time`, `total`). The `total` record names no file. A path that is not valid UTF-8 comes with `path_bytes`, its bytes in hexadecimal. Cannot be combined with `-h`, `--si`, `-k`, `-m`, `-B`, `-0` or `--time-style`. Not in GNU du. With `=lines` the same objects come one per line with no array around them, each as soon as it is known.

--json-in
: Take the files from JSON records on standard input, one array or one object per line, as `ls --json` and `find -json` write them: each file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands. Nothing is read as JSON without this option. Not in GNU du. It cannot be combined with `--files0-from`.

# OPTION REFERENCE

Every option as `du --help` lists it, with its long names. Descriptions follow the built-in help.

-0, --null
: end each output line with NUL, not newline

-a, --all
: write counts for all files, not just directories

-A, --apparent-size
: print apparent sizes rather than device usage; although the apparent size is usually smaller, it may be larger due to holes in ('sparse') files, internal fragmentation, indirect blocks, and the like

-B, --block-size=SIZE
: scale sizes by SIZE before printing them; e.g., '-BM' prints sizes in units of 1,048,576 bytes; see SIZE format below

-b, --bytes
: equivalent to '--apparent-size --block-size=1'

-c, --total
: produce a grand total

-D, --dereference-args
: dereference only symlinks that are listed on the command line

-d, --max-depth=N
: print the total for a directory (or file, with --all) only if it is N or fewer levels below the command line argument;  --max-depth=0 is the same as --summarize

--files0-from=F
: summarize device usage of the NUL-terminated file names specified in file F; if F is -, then read names from standard input

-H
: equivalent to --dereference-args (-D)

-h, --human-readable
: print sizes in human readable format (e.g., 1K 234M 2G)

--inodes
: list inode usage information instead of block usage

-k
: like --block-size=1K

-L, --dereference
: dereference all symbolic links

-l, --count-links
: count sizes many times if hard linked

-m
: like --block-size=1M

-P, --no-dereference
: don't follow any symbolic links (this is the default)

-S, --separate-dirs
: for directories do not include size of subdirectories

--si
: like -h, but use powers of 1000 not 1024

-s, --summarize
: display only a total for each argument

-t, --threshold=SIZE
: exclude entries smaller than SIZE if positive, or entries greater than SIZE if negative

--time
: show time of the last modification of any file in the directory, or any of its subdirectories

--time=WORD
: show time as WORD instead of modification time: atime, access, use, ctime or status

--time-style=STYLE
: show times using STYLE, which can be: full-iso, long-iso, iso, or +FORMAT; FORMAT is interpreted like in 'date'

-X, --exclude-from=FILE
: exclude files that match any pattern in FILE

--exclude=PATTERN
: exclude files that match PATTERN

-x, --one-file-system
: skip directories on different file systems

--json[=lines]
: print the result as JSON, or JSON lines (not in GNU)

--chart[=N]
: draw the N biggest files and directories (not in GNU)

--json-in
: take the files from JSON on standard input (not in GNU)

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

Reference: GNU coreutils 9.7 (`/usr/bin/du --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "du invocation" (`info '(coreutils) du invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/du-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), du, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/du.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_du.sh`).

See docs/compatibility/du.md for details.

# LIMITATIONS

- fts is not used: entries are visited in the order the file system returns them, and cycles reached through symbolic links under -L are skipped quietly as fts does while -P cycles produce the `Circular directory structure` warning.
- Trees deeper than PATH_MAX are measured. The walk stops, with `cannot read directory ...: File name too long`, below 10000 levels or 64 KiB of path; GNU has no such limit.
- The mount-point test behind `-x` compares device numbers only (GNU uses the same rule); bind mounts of one device are not special-cased.
- Times are formatted in the local zone from /usr/share/zoneinfo or TZ; leap seconds are not applied.

# SEE ALSO

docs/compatibility/du.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.2.

