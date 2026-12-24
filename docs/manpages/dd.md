# NAME

dd - convert and copy a file, block by block

# SYNOPSIS

    dd [OPERAND]...
    dd OPTION

# DESCRIPTION

**dd** copies an input to an output in fixed-size blocks, optionally converting the data on the way. It reads standard input and writes standard output unless **if=** and **of=** name files. It is used to copy and image disks and partitions, to create files of a given size, to extract part of a file by byte offset, to write bootable media, to benchmark throughput, and to convert between ASCII and EBCDIC or between upper and lower case.

Unlike other commands, **dd** has no dashed options except **--help** and **--version**. Everything is given as `NAME=VALUE` operands, in any order. A numeric VALUE may carry a multiplier suffix (see CONVENTIONS). When it finishes, **dd** prints a summary on standard error: records in and out (`N+M`: N full blocks plus M partial blocks), bytes copied, elapsed time and speed.

**dd writes to the output with no confirmation. `dd of=/dev/sdX` destroys the data on that device, and `dd if=a of=a` truncates a to zero length before reading it.** Check `if=` and `of=` twice, especially with a device or an existing file.

# CONVENTIONS

NAME=VALUE operands; unambiguous matching is exact (no abbreviation). **N** and **BYTES** are integers with an optional multiplier. A suffix multiplies: `c` 1, `w` 2, `b` 512, `kB` 1000, `K` or `KiB` 1024, `MB` 10^6, `M` or `MiB` 2^20, `GB`, `G`, then `T P E Z Y R Q` likewise. A `B` appended to a suffix means "count bytes" for a number that would otherwise be in blocks. Products use `x`: `bs=2x512` is 1024; `0x` gives a warning that it is a zero multiplier. Values must be non-negative integers (`invalid number: '-1'`); block sizes must be at least 1.

# OPERANDS

if=FILE
: Read from FILE instead of standard input. Without it, or with a pipe or terminal as input, reads may return less than a full block (see **iflag=fullblock**).

of=FILE
: Write to FILE instead of standard output. The file is **created if missing and truncated to zero length** (or to the **seek=** offset) before writing unless **conv=notrunc**. The summary goes to standard error, so `of=` is not needed to keep data and messages apart.

bs=BYTES
: Read and write up to BYTES bytes at a time; overrides **ibs** and **obs**. Default 512. With **bs=** and no conversion, each block read is written as read (no reblocking). Larger sizes (`bs=1M`, `bs=4M`) are much faster on disks and files.

ibs=BYTES, obs=BYTES
: Input and output block sizes (default 512 each). Setting them differently makes **dd** accumulate data in a buffer and rewrite it in obs-sized pieces: `ibs=3 obs=5` reads 3 bytes at a time and writes 5.

cbs=BYTES
: Conversion block size, the record length for **conv=block**, **unblock**, **ascii**, **ebcdic** and **ibm**. Without it these conversions are ignored for block/unblock.

count=N
: Copy only N input blocks (after skipping). With **iflag=count_bytes** or a `B` suffix, N counts bytes. A partial read still counts as a block (`3+1 records` with `count=` and a pipe; use **iflag=fullblock** for exact byte counts from pipes).

skip=N, iseek=N
: Skip N ibs-sized blocks at the start of the input (**iflag=skip_bytes** or `B` suffix: N bytes). A seekable input is seeked; others (pipes) are read and discarded. Skipping beyond the end of a regular file gives `dd: 'in': cannot skip to specified offset`.

seek=N, oseek=N
: Skip N obs-sized blocks at the start of the output (**oflag=seek_bytes** or `B` suffix: N bytes). With truncation, the file keeps the skipped region as a hole of zero bytes: `printf x | dd of=f seek=3 bs=1` produces `\0 \0 \0 x`. `dd if=/dev/zero of=big bs=1 seek=1G count=0` creates a 1 GiB sparse file.

conv=CONVS
: Comma-separated list of conversions:

    ascii      EBCDIC to ASCII (with unblock if cbs given)
    ebcdic     ASCII to EBCDIC (with block)
    ibm        ASCII to the alternate EBCDIC table (with block)
    block      pad each newline-terminated record with spaces to cbs bytes
    unblock    replace trailing spaces in each cbs-byte record by a newline
    lcase      upper case to lower case
    ucase      lower case to upper case
    swab       swap each pair of input bytes (odd final byte copied as is)
    sparse     seek over all-zero output blocks instead of writing them
    sync       pad every short input block with NULs (spaces with block/unblock)
               to ibs bytes
    noerror    keep going after a read error (usually with sync)
    notrunc    do not truncate the output file
    excl       fail if the output file already exists
    nocreat    do not create the output file
    fdatasync  write file data to the device before finishing
    fsync      write data and metadata to the device before finishing

: Combining two of ascii/ebcdic/ibm, block with unblock, lcase with ucase or excl with nocreat is an error (`cannot combine ...`).

iflag=FLAGS, oflag=FLAGS
: Comma-separated open/read flags for the input or output: **append** (output; add `conv=notrunc`), **direct** (bypass the cache; a short last block is written without it), **directory** (fail unless it is a directory), **dsync** and **sync** (synchronized I/O for data, or data plus metadata), **nonblock**, **noatime**, **noctty**, **nofollow** (do not follow a final symbolic link), **nocache** (drop the file from the cache at the end; Linux only; with `count=0`, a pipe or terminal that cannot be told so is an error), **fullblock** (**iflag** only: keep reading until a full ibs block or EOF, so pipes give exact blocks; for output it is an error), **count_bytes** (iflag: count is in bytes), **skip_bytes** (iflag: skip is in bytes), **seek_bytes** (oflag: seek is in bytes). `direct` with `nocache` is an error. Flags that need an open file apply to files named with `if=`/`of=`; for standard streams only fcntl flags are set. An unknown flag: `dd: invalid input flag: 'x'`.

status=LEVEL
: **none** prints only errors; **noxfer** hides the final transfer statistics but keeps the record counts; **progress** adds a periodically refreshed line (at most once a second, between blocks) with bytes, elapsed time and speed. The default prints the records and the summary. The last LEVEL wins.

--help, --version
: The only dashed options. Print help or the version on standard output and exit 0.

# INPUT, OUTPUT AND STREAMS

Data go from input to output untouched except for the conversions. The statistics and all diagnostics go to standard error, so `dd ... | next` is clean. Summary form:

    3+1 records in
    3+1 records out
    1000 bytes (1.0 kB) copied, 0.000585797 s, 1.7 MB/s

`N+M` is N complete and M partial blocks. A partial **record in** means a short read (end of file, pipe, tape or device); partial **out** a short last write. Sizes with units in parentheses show decimal (`kB`) and binary (`KiB`) forms. Bytes below 1000 are shown as `5 bytes copied`.

# SIGNALS

| Signal | Behavior |
|---|---|
| SIGUSR1 (and SIGINFO where it exists) | Print the current I/O statistics to standard error and keep copying. With `POSIXLY_CORRECT` set the usual effect of the signal applies instead. |
| SIGINT | Print the statistics and then end dd (unless SIGINT was ignored). |

Example: `kill -USR1 $(pgrep -x dd)` while copying a large image prints `413397+0 records in ...` and the copy goes on.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | The copy completed. |
| 1 | A usage or operand error, or a failure to open, read, write, seek or close a file. Read errors reported under `conv=noerror` are messages on standard error; read them, because the copy goes on. |

Operand errors (`unrecognized operand`, `invalid number`, `invalid conversion`, `cannot combine`) occur before anything is read or written, so no file is touched.

# ENVIRONMENT

POSIXLY_CORRECT
: Makes SIGUSR1 keep its default effect (terminate) instead of printing statistics. Locale variables are ignored.

# FILES

`if=` and `of=` files. Writing a device needs write permission on it (usually root). `/dev/zero` (endless zeros), `/dev/urandom` (random), `/dev/null` (discard) and `/dev/full` (always fails with ENOSPC) are the common sources and sinks. When experimenting with endless sources always give `count=` and set `ulimit -v`.

# EXAMPLES

Create a 4 KiB file of zeros and show the statistics:

    $ dd if=/dev/zero of=z1 bs=1k count=4
    4+0 records in
    4+0 records out
    4096 bytes (4.1 kB, 4.0 KiB) copied, 0.000263649 s, 15.5 MB/s

Quiet version:

    dd if=/dev/zero of=z2 bs=1M count=1 status=none

Extract bytes 6 to 10 of a file (1-byte blocks, slow but simple), or use byte counts with large blocks:

    dd if=in of=out bs=1 skip=6 count=5
    dd if=in bs=1M iflag=skip_bytes,count_bytes skip=6 count=5 status=none

Create a sparse 1 GiB file instantly:

    dd if=/dev/zero of=big bs=1 seek=1G count=0

Copy and not store zeros (sparse output):

    dd if=disk.img of=copy.img bs=1M conv=sparse

Overwrite part of a file without truncating it:

    dd if=in of=out seek=2 bs=1 conv=notrunc

Convert case or swap bytes:

    dd if=in conv=ucase 2>/dev/null
    printf abcd | dd conv=swab 2>/dev/null        # badc

Fixed-width records:

    printf 'a b\nc\n' | dd conv=block cbs=6 status=none       # "a b   c     "
    printf 'ab    cd  \n' | dd conv=unblock cbs=8 status=none  # strips trailing blanks

Take exact 300 byte blocks from a pipe:

    producer | dd bs=300 iflag=fullblock of=/dev/null

Write an image to a device, with progress and a final flush (destructive; replace the device only after checking `lsblk`):

    dd if=image.iso of=/dev/sdX bs=4M status=progress conv=fsync

Back up a whole disk to a file, continuing over read errors and padding the bad blocks:

    dd if=/dev/sda of=disk.img bs=64k conv=noerror,sync status=progress

Wipe a file by overwriting with zeros (not secure on SSDs, see shred(1)):

    dd if=/dev/zero of=secret.dat bs=1M count=1 conv=notrunc

# TROUBLESHOOTING

`dd: unrecognized operand 'bogus'` + `Try 'dd --help' for more information.`
: Operands must be `NAME=VALUE`; a typo such as `bs 4k` also gives this. Dashed options other than `--help`/`--version` are rejected: `dd: unrecognized option '--foo'`.

`dd: invalid number: '1x'` / `'0'` / `'-1'` / `invalid number: 'X': Value too large for defined data type`
: The value is not a non-negative integer with a valid suffix, or a block size is zero.

`dd: invalid conversion: 'bogus'`, `invalid input flag: ...`, `invalid output flag: 'fullblock'`, `invalid status level: ...`
: Not one of the listed symbols. `fullblock` is input-only.

`dd: cannot combine any two of {ascii,ebcdic,ibm}` / `cannot combine block and unblock` / `lcase and ucase` / `excl and nocreat` / `direct and nocache`
: Mutually exclusive.

`dd: failed to open 'out': File exists`
: `conv=excl` and the file exists. (`No such file or directory` with `conv=nocreat`, or missing input or directory.)

`dd: failed to open 'x': Permission denied` / `Not a directory`
: Check permissions (`ls -l`); `Not a directory` means `iflag=directory` on a file.

`dd: error writing '/dev/full': No space left on device`
: Output full. Free space, or this is the point of /dev/full. Statistics still print.

`dd: error reading 'in': Input/output error`
: Hardware or media problem. Use `conv=noerror,sync` to continue (output is padded with zeros so offsets stay aligned) and look at `dmesg`.

`dd: 'in': cannot skip to specified offset`
: `skip=` is past the end of the input.

`0+1 records in` / `3+1 records in`
: Normal: a partial last block. For pipes where partial reads appear in the middle, add `iflag=fullblock`, otherwise `count=` counts short blocks.

The copy is slow: raise `bs=` (try 1M or 4M) and, for devices, avoid `conv=sync` or `oflag=sync`. Add `status=progress` to watch. If a pipe is the bottleneck consider a larger `ibs`/`obs`.

The output file is empty after `dd if=a of=a`: the output was truncated before it was read. Never use the same file for `if` and `of`; use `conv=notrunc` for in-place edits of different regions.

# CAVEATS

Silent data loss on a mistyped `of=`. Without `conv=fsync` or `oflag=sync` a successful exit only means the data reached the cache, not the disk. `conv=noerror` without `sync` shifts data after a read error. `iflag=direct`/`oflag=direct` need aligned sizes; alignment is not handled. `skip=` on a pipe reads and discards data. Statistics after `kill -USR1` go to standard error, not the output stream.

# SIGNALS

SIGUSR1 (and SIGINFO where it exists) makes a running dd print the I/O statistics to standard error and carry on; with POSIXLY_CORRECT set it keeps its usual effect. SIGINT, unless it was ignored, prints the statistics before ending dd. Windows has neither.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/dd --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "dd invocation" (`info '(coreutils) dd invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/dd-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), dd, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/dd.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_dd.sh`).

See docs/compatibility/dd.md for details.

# LIMITATIONS

- `status=progress` writes a line between blocks once at least a second has passed since the last one (as GNU does), so a shorter copy shows none, and none is written while a single read or write blocks.
- `iflag`/`oflag` flags that need an open file (`append`, `dsync`...) apply to files named with `if=`/`of=`; for standard streams only `fcntl` flags are set.


# SEE ALSO

cp(1), truncate(1), shred(1), head(1), od(1), sync(1), mkfifo(1), docs/compatibility/dd.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.3.
