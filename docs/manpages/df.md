# NAME

df - report file system space usage

# SYNOPSIS

    df [OPTION]... [FILE]...
    df --help | --version

# DESCRIPTION

Report file system space usage.

df shows, for each mounted file system, how big it is, how much is used, how much is still available to you, the percentage in use and where it is mounted. Use it to answer "is my disk full?", "which file system holds this directory?", "how many inodes are left?" and to monitor free space in scripts. With no operand it lists every mounted file system that it considers real (pseudo file systems such as proc, sysfs, tmpfs duplicates, and inaccessible mounts are hidden unless **-a** is given); with FILE operands it shows only the file system that contains each file or directory.

df reads the table of mounts from `/proc/self/mountinfo` and asks the kernel about each file system with `statfs(2)`. It does not look at individual files; use `du(1)` for that.

```text
 /proc/self/mountinfo --> select mounts (operands / -t / -x / -l / -a)
                               |
                       statfs(2) per mount point
                               |
   Size  = total blocks       * fragment size
   Used  = (total - free blocks) * fragment size
   Avail = blocks free to non-root users * fragment size  <- you can write
   Use%  = Used / (Used + Avail), rounded UP to a whole percent
                               |
      scale by -B/-k/-m/-h/-H, choose columns (--output -i -T -P) --> stdout
```

Because root keeps a reserve (typically 5% on ext4), `Size` is larger than `Used + Avail`, and `Use%` can read 100% while `Size - Used` still shows free space. On copy-on-write file systems such as btrfs or ZFS, the figures are file system-wide estimates, and the inode counts may be 0 (shown as `-` in the percentage), as above.

## Output columns

```text
Filesystem   Type   Size  Used Avail Use% Mounted on
/dev/sdb1    btrfs  3.7T  2.2T  1.6T  59% /stuff
   |          |      |     |     |    |      +-- mount point containing the file
   |          |      |     |     |    +-- percent of space used by non-root view
   |          |      |     |     +-- available to unprivileged users
   |          |      |     +-- in use
   |          |      +-- total size of the file system
   |          +-- only with -T (or --output=fstype)
   +-- device or source of the mount
```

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

# OPTION DETAILS

## Selecting file systems

-a, --all
: Include pseudo file systems (proc, sysfs, cgroup, ...), duplicates of one device mounted several times, and mounts that cannot be queried (shown with `-` or `0` sizes). Without it these are hidden, and only the first mount of a device is shown.

-l, --local
: Only local file systems; network file systems (NFS, CIFS, sshfs, ...) are skipped. The decision uses the file system type and the source name; the server is not contacted first.

-t TYPE, --type=TYPE, -x TYPE, --exclude-type=TYPE
: Show only (or leave out) file systems of this type; repeatable. A type in both lists: `df: file system type 'a' both selected and excluded`. If nothing is left: `df: no file systems processed` (status 1).

-T, --print-type
: Add the `Type` column.

--sync, --no-sync
: Accepted for compatibility; df does not call `sync` on Linux. Default is no sync.

## Units and form

-B SIZE, --block-size=SIZE, -k, -m, -h, --human-readable, -H, --si
: Units for sizes: `-k` 1024-byte blocks (default), `-m` 1 MiB, `-BSIZE` any integer with suffix `K M G T P E Z Y R Q` (1024), `KB MB ...` (1000) or `KiB`, `-h` automatically chosen power of 1024 (`3.7T`), `-H`/`--si` powers of 1000 (`4.1T`). Sizes round **up**, so figures may not add up exactly. The last of these options wins. Defaults: DF_BLOCK_SIZE, then BLOCK_SIZE, then BLOCKSIZE; POSIXLY_CORRECT selects 512 byte blocks. A header names the unit (`1K-blocks`, `1M-blocks`, `Size`). Errors: `df: invalid -B argument 'bogus'`.

-i, --inodes
: Show inode counts (`Inodes IUsed IFree IUse%`) instead of space. File systems without fixed inodes (btrfs, XFS dynamic) show 0 and `-`.

-P, --portability
: POSIX output: one line per file system, never wrapped, header `Filesystem 1024-blocks Used Available Capacity Mounted on`. Cannot combine with **--output**.

--output[=FIELD_LIST]
: Comma-separated columns, in the order given: `source`, `fstype`, `itotal`, `iused`, `iavail`, `ipcent`, `size`, `used`, `avail`, `pcent`, `file`, `target`. No list means all of them. A field twice: `df: option --output: field 'size' used more than once`; unknown field: `df: option --output: field 'bogus' unknown`; mixed with **-i**, **-T** or **-P**: `df: options -T and --output are mutually exclusive`.

--total
: Add a final `total` line summing everything shown (inodes or blocks), with `-` for the mount point.

--json[=lines]
: JSON (sizes in bytes, not scaled); see OUTPUT. Not with `-B -h -H -k -m -i -P -T --output`.

--json-in
: Take FILE operands from JSON records on standard input.

# OPERANDS

FILE
: Any file or directory (or a device). df reports the file system that holds it, with `Mounted on` showing the mount point. The `File` column of `--output=file` shows the operand. An operand that does not exist: `df: nonexist: No such file or directory` and status 1; the others are still shown. A mount point that is covered by a later mount: `df: cannot access 'X': over-mounted by another device`. `-` is a file called `-`.

# INPUT

`/proc/self/mountinfo` (must be readable; if not, `df: cannot read table of mounted file systems: ...`) and `statfs` results. No standard input unless **--json-in**.

# OUTPUT

Standard output
: A header line and one line per file system, columns aligned, source name first. This df never wraps a long device name onto its own line. Order follows the mount table. With **--total** a last line.

Standard error
: Diagnostics prefixed `df: `.

JSON (**--json**)
: An array of objects (or one per line with `=lines`), one per file system, plus a `total` record with **--total**. Fields: `total` (true for the total record), `source`, `fstype`, `target`, `file` (the operand, or null), `block_size`, `size`, `used`, `avail`, `free` (all bytes; `free` includes the root reserve, `avail` does not), `use_percent`, `inodes`, `inodes_used`, `inodes_avail`, `inodes_use_percent` (null when the file system has no inode count).

# EXAMPLES

All were run (output from one machine).

The file system that holds the current directory:

    df .
    Filesystem      1K-blocks       Used  Available Use% Mounted on
    /dev/sdb1      3907016704 2257647064 1620587272  59% /stuff

Human-readable, with type:

    df -hT .
    Filesystem     Type   Size  Used Avail Use% Mounted on
    /dev/sdb1      btrfs  3.7T  2.2T  1.6T  59% /stuff

All real local file systems:

    df -hl

Inodes:

    df -i .

Only some columns, scriptable:

    df --output=source,size,avail,pcent,target -h /home /var

Check free space in a script (kilobytes, no header):

    avail=$(df --output=avail -k /var | tail -n 1)
    [ "$avail" -lt 1048576 ] && echo "less than 1 GiB left" >&2

Only one type, or everything but tmpfs:

    df -t ext4 -t xfs
    df -x tmpfs -x devtmpfs

Grand total over everything listed:

    df -h --total

POSIX output for parsers:

    df -P .

JSON:

    df --json .
    {"total":false,"source":"/dev/sdb1","fstype":"btrfs","target":"/stuff","file":".","block_size":4096,"size":4000785104896,...}

# DIAGNOSTICS

df: FILE: No such file or directory
: The operand does not exist (or `stat` failed with another message, e.g. Permission denied). Status 1; other operands still shown.

df: no file systems processed
: The filters (**-t**, **-x**, **-l**) or the operands left nothing. Status 1. Run `df -a` to see what exists, and check the type with `df -T`.

df: cannot read table of mounted file systems: REASON
: `/proc/self/mountinfo` is not available (no /proc in a chroot or container). Mount `/proc`. With `Warning: ` in front it is not fatal.

df: option --output: field 'X' unknown / used more than once
: A bad field name in **--output**; the valid list is above.

df: options -T and --output are mutually exclusive (also -i, -P)
: Use only one.

df: invalid -B argument 'X' / invalid suffix in -B argument / argument too large
: Bad **-B**.

df: file system type 'T' both selected and excluded
: **-t T** and **-x T** together.

df: --json cannot be combined with ...
: The listed options conflict with JSON.

# TROUBLESHOOTING

`df` and `du` disagree
: Reserved blocks, files deleted but still open (`lsof +L1`), other mounts hiding files below a mount point, snapshots and metadata. `du -x /` only sees reachable files.

100% used but `Size - Used` is not 0
: The root reserve. Non-root users see `Avail`. `tune2fs -m 1` changes it on ext4.

A file system is missing
: It is hidden because it is pseudo, a duplicate, or inaccessible; add **-a**. Or it is a bind mount of an already shown device.

Hangs on a dead NFS server
: `statfs` blocks. Restrict with **-l**, or give a path operand on a healthy file system. Hung mounts cannot be interrupted until they time out.

All zeros for a file system
: Pseudo or special file systems (proc, overlay views of nothing) report 0 blocks.

Inode percentage is `-`
: The file system has no inode limit (btrfs, some network file systems).

# CAVEATS

The numbers are a snapshot and change while you read them. Percentages are rounded up, so 99.1% is shown as 100%. Containers and overlay file systems report the underlying disk, not a quota.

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

DF_BLOCK_SIZE, BLOCK_SIZE, BLOCKSIZE
: Default block size when no unit option is given, tried in that order.

POSIXLY_CORRECT
: Makes the default block size 512 bytes.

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

du(1), ls(1), stat(1), findmnt(8), mount(8), lsof(8), docs/compatibility/df.md

# VERSION

This manual describes util-core 0.7.0.

