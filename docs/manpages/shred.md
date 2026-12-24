# NAME

shred - overwrite a file repeatedly to make its contents hard to recover, and optionally delete it

# SYNOPSIS

    shred [OPTION]... FILE...
    shred --json-in [OPTION]... < records
    shred --help | --version

# DESCRIPTION

**shred** opens each FILE for writing in place and overwrites its data several times with patterns and random bytes, so that the old contents cannot be read back from the same disk blocks (even by hardware probing, in the classic threat model). With **-u** or **--remove** it then deletes the file, optionally after scrambling its name. A FILE of `-` means standard output (useful with a redirection that opened a file, `shred - >file`).

**This destroys data permanently and cannot be undone.** Use it only on files you intend to lose.

**shred assumes the file system overwrites data in place.** That is true for simple file systems on ordinary disks, but not for journaling file systems in data-journal mode, copy-on-write file systems (btrfs, ZFS, APFS, bcachefs), log-structured and flash file systems, SSDs and other devices with wear-levelling or remapping (the controller can keep old copies), network and compressed file systems, snapshots, backups, RAID with caching, or a file that was previously larger or fragmented (earlier blocks are not touched). On those, **shred** gives no guarantee; use full-disk encryption, the device's secure-erase function, or destroy the medium. Metadata (previous file names, timestamps in directory entries) may also persist.

By default the size of a regular file is rounded up to a multiple of the file system's block size (st_blksize; 4096 on most file systems), so a 10000 byte file becomes 12288 bytes long, because the unused tail of the last block is also on disk; **-x** keeps the exact size. Shredding never makes a file shorter unless it is being removed (**-u** truncates it to zero length just before the unlink).

# CONVENTIONS

Passes: each pass writes the whole file. Number suffixes for **-s**: `c`=1, `b`=512, `kB`=1000, `K`/`KiB`=1024, `M`, `G`, `T`, `P`, `E`, `Z`, `Y`, `R`, `Q` and so on (`MB`=10^6, `M`/`MiB`=2^20). **--** ends options.

# OPTIONS

-n, --iterations=N
: Overwrite N times instead of 3. `0` writes nothing (only useful with **-z** or **-u**). A non-number fails with `invalid number of passes: 'abc'`; an overflow with `Value too large for defined data type`. The passes are a mix of random data and fixed three-byte bit patterns (for example `000000`, `ffffff`, `555555`, `aaaaaa`, `249249`), picked and ordered from a fixed table following the GNU scheme with a random shuffle, so some passes are random (with 3 passes all three were random in a test; with 5 passes the sequence was random, ffffff, random, 000000, random). With **-v** each pass is named by its pattern or `random`.

-s, --size=N
: Shred exactly N bytes (suffixes accepted, see CONVENTIONS) instead of the whole file; N is used as given, without block rounding. Bytes beyond N are not touched, and an N larger than the file extends the file. For devices, use it to limit how much is overwritten. `invalid file size: '1x'` for a bad value.

-x, --exact
: Do not round the size up to the next full block. This is already the default for non-regular files (devices, FIFOs).

-z, --zero
: After the last overwrite pass add one more pass of zeros, to hide that the file was shredded.

-u
: After overwriting, deallocate and remove the file (**--remove=wipesync**).

--remove[=HOW]
: Remove the file after overwriting; HOW says how to remove the directory entry: **unlink** (a plain unlink), **wipe** (first rename the file repeatedly with shorter and shorter names of `0`s and letters, to obscure its original name), **wipesync** (the default for **-u** and **--remove** without HOW: like wipe and also sync the directory after each rename; slow). With **-v** the renames are shown (`f2: renamed to 00`, `00: renamed to 0`). If the file cannot be renamed, a warning `warning: cannot rename, so the name is not fully wiped: REASON` is printed and the file is still removed. An invalid HOW fails with `invalid argument 'bogus' for '--remove'` and the list of valid words. Without **-u**/**--remove** the file is kept (so that shredding a device file such as /dev/sda does not delete it).

-f, --force
: If the file cannot be opened for writing because of its permissions, set its mode to 0200 (write for the owner only) and try again; the old mode is not restored if the file is kept. Without it, `failed to open for writing: Permission denied`.

-v, --verbose
: Show progress on standard error: `shred: f1: pass 1/3 (random)...`, with byte counts and percentages for long files at intervals (about every five seconds), and `removing`, `renamed to`, `removed` when deleting.

--random-source=FILE
: Take random bytes from FILE instead of the system's secure generator (the generator is a ChaCha8 stream seeded from the operating system's entropy). If FILE ends before enough bytes were read, **shred** stops immediately with `shred: 'FILE': end of file` (status 1); give a file at least as large as the data to be written, or a device like `/dev/urandom`. Only useful for reproducibility or testing; giving a predictable file weakens the shredding. Given twice with different files: `multiple random sources specified`. Missing file: `shred: nofile: No such file or directory`.

--json-in
: Take the files from JSON records on standard input, one array or one object per line, as `ls --json` and `find -json` write them: each file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands. Nothing is read as JSON without this option. Not in GNU shred. A `path` containing U+FFFD with no `path_bytes` is refused.

--help, --version
: Print help or version on standard output and exit 0.

# OPERANDS AND SPECIAL VALUES

FILE is opened with write access only; a symbolic link is followed and the file it points to is shredded (the link itself is not removed by **-u**; only the shredded file's own name is wiped). A directory fails with `failed to open for writing: Is a directory`; a FIFO or socket with `invalid file type`. `-` is standard output: it must be redirected to a file (`shred - >file`), otherwise errors such as `cannot shred append-only file descriptor` appear (descriptors opened in append mode, as with `>>`, cannot be shredded because writes would go to the end instead of overwriting). Hard-linked files: all names see the overwritten data; **-u** removes one name only.

# INPUT, OUTPUT AND STREAMS

No standard output. All progress and diagnostics go to standard error, prefixed `shred: ` and the quoted file name. The data written are 64 KiB chunks (smaller for repeating patterns that do not align); each pass is flushed (fdatasync and fsync) before the next, so an interrupted run leaves the file partly overwritten. Standard input is read only with **--json-in**.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Every file was shredded (and removed if requested). |
| 1 | Usage error, bad option value, or any file failed to open, write, sync or remove. Other files are still processed, except when a **--random-source** is exhausted, which is fatal. |

# ENVIRONMENT

None. Locale variables are ignored.

# FILES

Needs write permission on the file (or **-f** and ownership). **-u** needs write and search permission on the directory. Devices (`/dev/sdX`) need privilege and are never removed unless **-u** is given.

# EXAMPLES

Overwrite a file with the default three random-heavy passes and leave it in place (the size becomes a multiple of the block size):

    shred -v -n 2 secrets.txt

Overwrite, add a final zero pass and delete it, scrambling the name:

    shred -vzu secrets.txt

Overwrite exactly the file's own bytes (no block rounding):

    shred -xvn 1 secrets.txt

Fast but less thorough, only unlink at the end:

    shred -n 1 --remove=unlink big.log

Wipe the first megabyte of a disk image file or device (destructive!):

    shred -n 1 -s 1M disk.img

Shred what a program wrote through standard output:

    sensitive-tool - >out; shred -u out

Files from JSON records:

    ls --json *.key | shred --json-in -zu

A read-only file you own:

    shred -fu old-key.pem

# TROUBLESHOOTING

`shred: missing file operand` and `Try 'shred --help' for more information.`
: Name at least one FILE.

`shred: nope: failed to open for writing: No such file or directory`
: The file does not exist. (`Permission denied`: read-only file or directory; use **-f**, which changes the mode if you own the file, or fix permissions. `Is a directory`: shred does not recurse; use `find DIR -type f -exec shred -u {} +` or `ls --json` with **--json-in**.)

`shred: f1: error writing at offset N: No space left on device`
: The medium filled while extending the file; free space.

`shred: invalid number of passes: 'abc'` / `invalid file size: '1x'` / `invalid argument 'bogus' for '--remove'`
: Fix the value.

`shred: 'f1': end of file`
: The **--random-source** ran out of bytes; give a bigger or endless source (under `ulimit -v` when experimenting).

`shred: -: cannot shred append-only file descriptor`
: Standard output is in append mode or a pipe. Use `shred - >file` (truncating redirect).

`shred: f2: warning: cannot rename, so the name is not fully wiped: ...`
: Name wiping failed (for example no write permission on the directory); the file is still removed. GNU is silent here.

`shred: f: failed to remove: Permission denied`
: **-u** and no write access to the directory.

After a crash or interrupt the file may be partly overwritten and still present; rerun the same command.

# CAVEATS

Passes are written with ordinary buffered system calls and then synced; direct I/O is not requested, and the file system or device can still keep copies (see DESCRIPTION). Shredding a file does not shred its copies, backups, swap, caches, journal entries, snapshots or your shell's history. For whole devices prefer the drive's secure-erase or encryption.

# DIFFERENCES FROM GNU

- When `-u` cannot rename a file in order to wipe its name, shred prints a
  warning on standard error before removing it. GNU says nothing. The exit
  status is GNU's.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/shred --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "shred invocation" (`info '(coreutils) shred invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/shred-invocation.html). POSIX does not specify this utility. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_shred.sh`).

See docs/compatibility/shred.md for details.

# LIMITATIONS

- Random data and the order of the fixed patterns come from a ChaCha8 stream (a cryptographically secure generator) seeded with 32 bytes from the operating system, not from GNU's ISAAC. With `--random-source` they are the file's own bytes, so the resulting passes differ from GNU's for the same file.
- Direct I/O is not requested.


# SEE ALSO

rm(1), dd(1), truncate(1), sync(1), find(1), docs/compatibility/shred.md, docs/architecture.md

# VERSION

This manual describes util-core 0.7.0.
