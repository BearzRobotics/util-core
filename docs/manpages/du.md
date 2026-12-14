# NAME

du - estimate file space usage

# SYNOPSIS

    du [OPTION]... [FILE]...
    du [OPTION]... --files0-from=F
    du --help | --version

# DESCRIPTION

Estimate file space usage.

du reports how much disk space the files and directories below each operand take up. Use it to find out what is eating a disk (`du -h --max-depth=1 /var | sort -h`), to size a directory before copying it, to compare real disk use with apparent file length, or to count inodes. It walks each operand recursively and prints one line per directory (or per file with **-a**) as `SIZE<TAB>NAME`, after the entries below it, so the last line for an operand is its total.

By default sizes are **disk usage**: the number of 512-byte blocks the file system has allocated (`st_blocks`), shown in 1024-byte units. That is different from the **apparent size** (the length shown by `ls -l`, selected by **--apparent-size**/**-b**). A sparse file (see `truncate -s 1M sparse`) has a large apparent size and no disk usage; a 1-byte file uses a whole 4 KiB block.

```text
           disk usage (default)             apparent size (-b, --apparent-size)
 file  --> st_blocks * 512 bytes            st_size of files and symlinks,
 dir   --> its own blocks + all contents    0 for directories themselves
 each hard-linked inode is counted once     (no change; -l counts every link)
        |                                          |
        +------> --block-size / -k -m -h --si <----+   scale and round up
```

Each size is rounded **up** to the unit. A directory line includes everything below it unless **-S** is given; with **-d**/**-s** deeper lines are not printed, but still counted.

A file with several hard links is counted only once, in the first place it is met, so `du hard a/mid` prints only one of them; **-l** counts it each time. Symbolic links are not followed by default (the link itself is counted); **-L** follows all, **-D**/**-H** only those named on the command line.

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

# OPTION DETAILS

## What is counted

-a, --all
: Print a line for each file, not only for directories. Conflicts with **-s** (`du: cannot both summarize and show all entries`).

-s, --summarize
: One total line per operand (the same as `--max-depth=0`). With **-d N** as well: `du: warning: summarizing conflicts with --max-depth=N` and status 1.

-d N, --max-depth=N
: Print lines only for entries at most N levels below the operand (0 is the operand itself). Deeper entries are still included in the totals. `-d x` is `du: invalid maximum depth 'x'`.

--apparent-size, -A, -b, --bytes
: Use file length instead of allocated blocks; **-b** also sets `--block-size=1`. Directories count as 0 (plus the contents). Totals can be smaller or larger than disk usage.

--inodes
: Count inodes (files, directories, links) instead of space. Combined with **--apparent-size** or **-b** it warns `du: warning: options --apparent-size and -b are ineffective with --inodes`. `4 ./a`.

-l, --count-links
: Count a hard-linked file once for each name.

-S, --separate-dirs
: A directory's line excludes its subdirectories (they have their own lines); the operand line then shows only its own files.

-x, --one-file-system
: Skip directories on other file systems, compared by device number.

-L, --dereference / -P, --no-dereference (default) / -D, -H, --dereference-args
: Follow all symbolic links, none, or only links named as operands. Loops are not followed twice. With **-L** a link counts as its target; `du sl` counts the link (4) while `du sl/` or `du -D sl` counts the directory behind it.

--exclude=PATTERN, -X FILE, --exclude-from=FILE
: Skip files and directories whose name matches a glob. The pattern is matched against the whole path and against each suffix that follows a `/`, so `--exclude='*.o'` and `--exclude=build` both work. An excluded directory's contents are not counted. A missing `--exclude-from` file: `du: FILE: No such file or directory`, status 1 with usage hint.

-t SIZE, --threshold=SIZE
: Hide lines whose size is below SIZE; a negative SIZE hides lines above it (`-t -1K` shows entries up to 1 KiB). Hidden lines still count into their parents. SIZE accepts the unit suffixes of **-B**. Invalid: `du: invalid -t argument 'abc'`.

## Units

-B SIZE, --block-size=SIZE, -k, -m, -h, --human-readable, --si
: Scale: `-k` 1024 bytes (the default), `-m` 1048576, `-B SIZE` (integer and optional suffix `K M G T P E Z Y R Q` powers of 1024, `KB MB ...` powers of 1000, or `KiB`; `-B1M`), `-h` auto-scaled powers of 1024 with a letter (`4.0K`, `108K`), **--si** powers of 1000 (`103k`). Sizes are rounded up. Environment: DU_BLOCK_SIZE, BLOCK_SIZE, BLOCKSIZE (in that order), POSIXLY_CORRECT selects 512 byte blocks. `-B xx` is `du: invalid -B argument 'xx'`.

## Output form

-c, --total
: Add a final line `total` that sums all operands (each file counted once).

-0, --null
: End lines with NUL instead of newline. Needed for names with newlines.

--time[=WORD], --time-style=STYLE
: Show the latest modification time among the entries below. WORD: `mtime`, `atime`/`access`/`use`, `ctime`/`status`, `birth`/`creation`. STYLE: `full-iso`, `long-iso`, `iso`, `+FORMAT`. TIME_STYLE gives the default. A bad STYLE lists the valid ones and exits 1.

--files0-from=FILE, --json-in
: Read the operands from FILE (`-` for standard input), NUL separated, instead of the command line (the two cannot be combined). An empty name is `du: FILE:N: invalid zero-length file name` (status 1). Use it with `find ... -print0` when there are too many names for a command line. **--json-in** reads JSON records instead.

--chart[=N]
: Draw a chart of the N biggest entries (default 24). See below.

--json[=lines]
: JSON records instead of text; see OUTPUT.

# OPERANDS

FILE
: Files or directories. Without any, `.` is used. A file is reported as one line. A missing one: `du: cannot access 'NAME': No such file or directory` and exit status 1; the rest is still processed. `-` is a file named `-`. A name beginning with `-` needs `--` or `./`.

# INPUT

Only file metadata (`lstat`/`stat`) and directory listings; file content is never read. With **--files0-from** or **--json-in**, the list of names.

# OUTPUT

Standard output
: `SIZE<TAB>NAME` lines, directories after their contents. Names are printed as given, joined with `/`. Output is written as the walk progresses.

Standard error
: Diagnostics prefixed `du: ` (unreadable directories, bad options). Output already printed stays valid.

JSON form (**--json**)
: One array (or one object per line with `=lines`). Fields: `path`, `size` (bytes, never scaled), `inodes`, `time` and `time_nsec` (latest modification time below), `time_kind`, `total` (true for the final total record, whose path is `total`). Non-UTF-8 names add `path_bytes` in hex. It cannot be combined with `-h`, `--si`, `-k`, `-m`, `-B`, `-0` or `--time-style`.

Chart (**--chart**)
: Each operand gets a tree growing upwards, biggest at the bottom; each line has the size, the name, a bar and a percentage of the operand's total; `#` is the entry's own share, `-` the part that is its directory's share:

```text
 8.0K +-- mid   |---------------------------------------------------####|   7%
 100K | +-- big |    ###################################################|  92%
 100K +-+ b     |----###################################################|  92%
 108K +-+ a     |#######################################################| 100%
```

The width follows COLUMNS (default 80 on a pipe).

# EXAMPLES

All run in a scratch tree with `a/b/big` (100000 bytes), `a/mid` (5000), `c/small`.

Totals by directory:

    du
    100     ./a/b
    108     ./a
    4       ./c
    116     .

One human-readable total, and one per entry:

    du -sh .
    du -sh *

Biggest sub-directories first (the usual "what is eating my disk"):

    du -h --max-depth=1 /var 2>/dev/null | sort -rh | head

Real length instead of disk usage:

    du -s --apparent-size .
    du -b a/mid
    5000    a/mid

Grand total over several directories:

    du -c a c
    112     total

Only entries over 10 KiB, or only the small ones:

    du -h --threshold=10K -a
    du -a -t -1K

Skip build products:

    du -a --exclude='*.o' --exclude=build src

Does the file system run out of inodes?

    du --inodes -s .

Hard links are counted once; count each name with **-l**:

    du hard a/mid
    du -l hard a/mid

Last change time, ISO style:

    du --time --time-style=long-iso -s a

A list of names from `find`:

    find . -name '*.log' -print0 | du --files0-from=- -ch

Machine-readable:

    du --json=lines -s a c
    {"path":"a","size":110592,"inodes":4,"time":1797222632,"time_nsec":655857012,"time_kind":"mtime","total":false}

Chart of the largest items:

    du --chart=4 -h a c

# DIAGNOSTICS

du: cannot access 'NAME': No such file or directory
: The operand or an entry vanished or never existed. Status 1; the other operands are processed.

du: cannot read directory 'NAME': Permission denied
: A directory could not be opened. It is listed as `0 NAME` and its contents are not counted, so totals are too low; status 1. Run with the needed rights, or accept the figure.

du: warning: summarizing conflicts with --max-depth=N
: **-s** and **-d** together. Use only one. (Status 1.)

du: cannot both summarize and show all entries
: **-s** and **-a**. Use `du -a -d 0` or one of them.

du: invalid maximum depth 'x' / invalid -t argument 'abc' / invalid -B argument 'xx'
: Value could not be parsed.

du: invalid argument 'foo' for 'time style'
: Followed by the valid list.

du: FILE:N: invalid zero-length file name / du: extra operand ... cannot be combined with --files0-from
: A problem in the NUL list or mixing it with operands.

du: Circular directory structure (warning)
: A directory is its own ancestor via bind mounts or hard-linked directories; it is counted once.

du: cannot read directory '...': File name too long
: The walk exceeded 10000 levels or 64 KiB of path.

# TROUBLESHOOTING

`du` and `df` disagree
: `df` counts the whole file system (including deleted-but-open files, other mounts, reserved blocks, metadata). `du` counts only files it can reach. Check `du -x /` against `df /`, and open files with `lsof +L1`.

`du` says less than `ls -l` shows
: Sparse or compressed files (disk usage is smaller). Compare with **--apparent-size**.

`du` says more than `ls -l` shows
: Block rounding: every file takes whole blocks (4 KiB usually).

A directory shows `0`
: It could not be read (permission), or the file system reports no blocks (some network and union file systems).

Sizes differ between runs
: Files changed meanwhile, or hard links met in a different order (readdir order is not sorted).

Slow
: Large trees are walked entry by entry. Use **-x**, **-d**, or exclude big trees; avoid network file systems.

# CAVEATS

Hard links are charged to whichever name is walked first, so the same data can appear under different directories on different runs. Visit order is the file system's, not sorted. A directory still shows its own blocks even when it is empty (4 K on ext4/btrfs, 0 on some file systems). `du` counts what the file system reports; compression and deduplication make the number differ from what would be freed by deleting a file.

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

DU_BLOCK_SIZE, BLOCK_SIZE, BLOCKSIZE
: Default block size when **-B**, **-k**, **-m**, **-h** or **--si** is absent, tried in that order.

POSIXLY_CORRECT
: Selects 512-byte blocks as the default.

TIME_STYLE
: Default for **--time-style**.

TZ
: Time zone for **--time**.

COLUMNS
: Width for **--chart**.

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

df(1), ls(1), find(1), stat(1), sort(1), tree(1), truncate(1), docs/compatibility/du.md

# VERSION

This manual describes util-core 0.6.3.

