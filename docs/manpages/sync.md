# NAME

sync - flush cached writes to persistent storage

# SYNOPSIS

    sync [OPTION] [FILE]...
    sync --help | --version

# DESCRIPTION

Operating systems keep recently written data in memory (the page cache) and write it to the disk a little later. **sync** forces that to happen now. Run it before removing a USB stick, powering off or snapshotting a volume, or when you need to be sure written data has reached the device.

With no FILE, **sync** asks the kernel to write out **all** modified buffers of all file systems (sync(2)). With one or more FILEs it flushes only those files, or, with **-f**, the whole file systems that contain them. Unlike the system-wide call, a flush of named files reports errors: a file that cannot be opened, or a write error found during the flush, is reported and gives exit status 1.

**sync** does not unmount anything and does not change any file. Note that a global `sync` can take long on a busy machine, and that a successful exit means the kernel accepted the request and the device reported completion; it cannot make a failing disk reliable.

# CONVENTIONS

FILE may be any file the process can open for reading or, if that fails, for writing: regular files, directories (syncing a directory flushes its entries), devices. Named files are opened non-blocking so that a FIFO with no writer does not hang. **--** ends options.

# OPTIONS

-d, --data
: Flush only the file's data and the metadata needed to retrieve it (fdatasync(2)); skip unneeded metadata such as timestamps. Needs at least one FILE (`sync: --data needs at least one argument`). Cannot be combined with **-f**.

-f, --file-system
: Flush the whole file system that contains each FILE (syncfs(2)), not just the file. With no FILE it behaves like a plain `sync`. Cannot be combined with **-d** (`sync: cannot specify both --data and --file-system`).

--help, --version
: Print help or version on standard output and exit 0.

# OPERANDS AND SPECIAL VALUES

    (none)         sync(2): flush everything                     [global]
    FILE...        fsync(2) on each file (data and metadata)
    -d FILE...     fdatasync(2) on each file (data only)
    -f FILE...     syncfs(2) on the file system holding each file

Each operand is processed independently; one failing does not stop the others.

# INPUT, OUTPUT AND STREAMS

Prints nothing on success. Diagnostics go to standard error. Standard input is not read. The program can block for as long as the device takes.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | The request was made, and (for named files) every file was flushed without error. A plain `sync` with no FILE always reports 0, as the system call has no result. |
| 1 | Usage error, or any FILE could not be opened, put back into blocking mode, synced or closed. |

# ENVIRONMENT

None. Locale variables are ignored.

# FILES

FILEs are opened read-only (or write-only if reading is not permitted) and are not modified. For `-f`, any file on the file system will do, for example the mount point.

# EXAMPLES

Make sure a freshly written file is on disk (data and metadata):

    cp image.bin /mnt/usb/ && sync /mnt/usb/image.bin

Only the data of a large log, faster than a full sync:

    sync --data app.log

Flush everything on the file system that holds a mount point (for example before a snapshot):

    sync -f /mnt/data

Flush a directory after creating files in it, so that the names themselves are durable:

    sync /srv/spool

Provoking the diagnostics (these do not flush anything):

    $ sync --data
    sync: --data needs at least one argument
    $ sync -d -f x
    sync: cannot specify both --data and --file-system
    $ sync nope
    sync: error opening 'nope': No such file or directory

# TROUBLESHOOTING

`sync: --data needs at least one argument`
: **-d** is for named files; add a FILE or drop the option.

`sync: cannot specify both --data and --file-system`
: Choose one of **-d** and **-f**.

`sync: error opening 'FILE': No such file or directory` / `Permission denied`
: The file does not exist or cannot be opened for reading or writing. Check the path with `ls -l`.

`sync: error syncing 'FILE': Input/output error` (or `Invalid argument`)
: The device reported a write error (data may be lost: look at `dmesg`), or the file type cannot be synced (some special files).

`sync: couldn't reset non-blocking mode 'FILE': ...`, `sync: failed to close 'FILE': ...`
: Rare; a failed close on some network file systems is where a delayed write error is reported.

It is slow or seems stuck: a global sync waits for every device. Use `sync -f FILE` or `sync FILE` for just what you need, and check `iostat` or `cat /proc/meminfo | grep Dirty` for the amount of dirty data.

# CAVEATS

Data are on stable storage only if the device honors flush requests (disk write caches, some USB bridges and virtual disks do not). `sync` does not wait for data written after it started. `sync FILE` flushes the file, not the directory entry that names it; sync the directory too if a new file's existence must survive a crash.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/sync --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "sync invocation" (`info '(coreutils) sync invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/sync-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), sync, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/sync.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_sync.sh`).

See docs/compatibility/sync.md for details.

# LIMITATIONS

- `--help` omits the "GNU coreutils online help" footer.


# SEE ALSO

dd(1), shred(1), fsync(2), sync(2), syncfs(2), docs/compatibility/sync.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.3.
