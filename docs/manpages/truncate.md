# NAME

truncate - shrink or extend the size of files (create sparse files)

# SYNOPSIS

    truncate OPTION... FILE...
    truncate -s SIZE FILE...
    truncate -r RFILE FILE...
    truncate -r RFILE -s RELATIVE-SIZE FILE...
    truncate --json-in OPTION... < records
    truncate --help | --version

# DESCRIPTION

**truncate** sets the length of each FILE with ftruncate(2). A file that is longer loses its tail (**the removed data are gone for good**); a file that is shorter is extended, and the added part is a **hole** that reads as zero bytes and (on file systems that support sparse files) occupies no disk space. That makes `truncate -s 10G f` an instant way to create a large sparse file such as a disk image, and `truncate -s 0 f` a way to empty a log without deleting it (the inode, permissions and open file descriptors survive, unlike with `rm`).

A FILE that does not exist is created (mode 0666 minus umask) unless **-c** is given. Either **-s** or **-r** (or both, with a relative size) is required, because the program has no default size. Nothing else about the file is modified except its size and its mtime/ctime, which the kernel updates when the size changes.

# CONVENTIONS

SIZE is an integer, optionally prefixed by a modifier and followed by a unit suffix. Units are bytes by default; `K M G T P E Z Y R Q` (also `KiB`...) mean powers of 1024, `KB MB GB ...` powers of 1000. A bare `b` is **not** a valid suffix (unlike dd(1), where `b` is 512). **--** ends options (needed for a name starting with `-`).

# OPTIONS

-s, --size=SIZE
: Set or adjust the size. A bare number is the new absolute size. A leading modifier changes the meaning (quote `<`, `>` and `%` from the shell):

    +N    extend by N bytes (current size + N)
    -N    reduce by N bytes (current size - N, minimum 0)
    <N    at most N: shrink to N only if the file is larger
    >N    at least N: extend to N only if the file is smaller
    /N    round the size down to a multiple of N
    %N    round the size up to a multiple of N

: `/0` and `%0` fail with `truncate: division by zero`. Blanks may come before SIZE and after `<`, `>`, `/` or `%`, but not after `+` or `-` (`- 1` is `Invalid number`). A suffix alone means one of it (`-s K` is 1024); `g` and `t` are accepted for `G` and `T`. **-s** takes the next argument as its value even if it starts with a dash, so `-s -3`, `-s-3` and `--size=-3` all work; `-s -- -3` does not (`--` becomes the size and `-3` is read as an option). A value that does not fit gives `Invalid number: '1Z': Value too large for defined data type`; a malformed one `truncate: Invalid number: 'abc'`.

-r, --reference=RFILE
: Use the size of RFILE (for something that is not a regular file, the position of its end; where there is none, `cannot get the size of 'RFILE'`). Alone, the new size of each FILE is RFILE's size. With **-s**, the **-s** value must be relative (carry a modifier) and is applied to RFILE's size, not to the size of FILE: `truncate -r d -s +1 e` makes `e` one byte longer than `d`. With a plain number: `truncate: you must specify a relative '--size' with '--reference'`. A missing RFILE: `truncate: cannot stat 'RFILE': No such file or directory`.

-c, --no-create
: Do not create files that do not exist; they are skipped silently with status 0.

-o, --io-blocks
: Needs **-s**. Treat SIZE as a number of I/O blocks instead of bytes (using each file's own block size, normally 4096: `truncate -o -s 2 io` gives 8192 bytes).

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU. A `path` containing U+FFFD with no `path_bytes` is refused.

--help, --version
: Print help or version on standard output and exit 0.

# OPERANDS AND SPECIAL VALUES

One or more FILEs; none gives `truncate: missing file operand`. No **-s** or **-r**: `truncate: you must specify either '--size' or '--reference'`. Operands are processed independently: a failure on one does not stop the rest. Directories fail with `cannot open 'dr' for writing: Is a directory`. Non-regular files such as `/dev/null` usually fail (`failed to truncate '/dev/null' at 5 bytes: Invalid argument`). `-` is a plain file name, not standard output.

# SIZE ARITHMETIC

    current = size of FILE, or of RFILE when -r is given
    N       = number * unit  (* block size with -o)

    N               ->  N
    +N              ->  current + N
    -N              ->  max(current - N, 0)
    <N              ->  min(current, N)
    >N              ->  max(current, N)
    /N              ->  current - current mod N
    %N              ->  current rounded up to a multiple of N
    -r only         ->  size of RFILE

# INPUT, OUTPUT AND STREAMS

Nothing is printed on success. Errors on standard error: `truncate: cannot open 'x' for writing: Permission denied`. Standard input is read only with **--json-in**.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Every file now has the requested size, or was left alone by **-c**, **<** or **>**. |
| 1 | Usage error, invalid size, missing reference, or any file could not be opened, sized, or truncated. |

# ENVIRONMENT

None. Locale variables are ignored.

# FILES

The file is opened for writing (without truncation), so it needs write permission; creating it needs write and search permission on the directory. Its previous contents are otherwise untouched.

# EXAMPLES

Create a 1 MiB sparse file and see that it uses no blocks:

    $ truncate -s 1M d
    $ stat -c '%n %s %b' d
    d 1048576 0

Empty a log file without removing it:

    truncate -s 0 /var/log/app.log

Extend by 5 bytes, shrink by 3, make at least 20 or at most 5 bytes (quote the signs):

    truncate -s +5 a
    truncate -s -3 a
    truncate -s '>20' a
    truncate -s '<5' a

Round up to a multiple of 100 bytes:

    truncate -s '%100' a

Make one file the same size as another, or one byte larger:

    truncate -r d e
    truncate -r d -s +1 e

Create a 10 GB image file instantly:

    truncate -s 10G disk.img

Never create new files:

    truncate -c -s 4 maybe-there

A file whose name starts with a dash:

    truncate -s 8 -- ./-q

Shrinking cuts the tail; extending zero-fills:

    $ echo hi > data; truncate -s 1 data; cat data
    h
    $ truncate -s 4 data; od -c data
    0000000   h  \0  \0  \0

Truncate files listed as JSON records:

    ls --json f1 f2 | truncate --json-in --size=3

# TROUBLESHOOTING

`truncate: you must specify either '--size' or '--reference'`
: Give **-s** or **-r**.

`truncate: you must specify a relative '--size' with '--reference'`
: **-s** with **-r** needs a modifier (`+`, `-`, `<`, `>`, `/`, `%`). Without **-r** a bare number is fine.

`truncate: Invalid number: '1b'` (also `'abc'`, `'- 1'`)
: Use digits with an optional modifier and one of the K/M/G... suffixes. `b` is not accepted; write `512` or `1K`.

`truncate: Invalid number: '1Z': Value too large for defined data type`
: The value does not fit in 63 bits.

`truncate: division by zero`
: `/0` or `%0`.

`truncate: invalid option -- '1'`
: A negative size was written after `--`. Write `-s -1` or `--size=-1`.

`truncate: cannot open 'dr' for writing: Is a directory` / `Permission denied` / `No such file or directory`
: Not a regular file, not writable, or the directory part is missing (**-c** also silences a missing file only).

`truncate: failed to truncate 'f' at N bytes: No space left on device` (also `File too large`)
: The size exceeds what the file system, quota or `ulimit -f` allows.

`truncate: cannot get the size of 'f'` / `overflow extending size of file 'f'` / `overflow in N * M byte blocks for file 'f'`
: Arithmetic or stat problems with huge values.

`truncate: failed to truncate '/dev/null' at 5 bytes: Invalid argument`
: The file type cannot be resized.

# CAVEATS

Shrinking is irreversible. Not all file systems support sparse files; a 10 GB `truncate` on one that does not will actually allocate (or fail with ENOSPC). Sparse files copy as sparse with cp(1) by default; some archivers and tools expand them. A process that has the file mapped or open sees the size change under it (reads past the new end fail, mmap'd access may raise SIGBUS). `truncate` is not atomic with respect to other writers.

# OPTION REFERENCE

Every option as `truncate --help` lists it, with its long names. Descriptions follow the built-in help.

-c, --no-create
: do not create any files

-o, --io-blocks
: treat SIZE as number of IO blocks instead of bytes

-r, --reference=RFILE
: base size on RFILE

-s, --size=SIZE
: set or adjust the file size by SIZE bytes

--help
: display this help and exit

--version
: output version information and exit

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/truncate --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "truncate invocation" (`info '(coreutils) truncate invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/truncate-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), truncate, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/truncate.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_truncate.sh`).

See docs/compatibility/truncate.md for details.

# LIMITATIONS

- None known.


# SEE ALSO

dd(1), fallocate(1), shred(1), touch(1), cp(1), ftruncate(2), docs/compatibility/truncate.md, docs/architecture.md

# VERSION

This manual describes util-core 0.7.0.
