# NAME

mkfifo - make FIFOs (named pipes)

# SYNOPSIS

    mkfifo [OPTION]... NAME...
    mkfifo --json-in [OPTION]... < records
    mkfifo --help | --version

# DESCRIPTION

**mkfifo** creates a FIFO special file (a "named pipe") for each NAME. A FIFO is an entry in the file system that works as a one-way byte channel between processes: whatever one process writes is read, in order, by another process that opens the same name. It stores no data on disk. Opening a FIFO for reading blocks until a writer opens it (and the reverse) unless you open it read-write or non-blocking, so a FIFO is mostly used to connect two long-running commands, for example a logger and a reader, or `tee` into a second consumer.

**mkfifo** only creates the name. It does not open the FIFO, so it never blocks. Each NAME is attempted independently; failures are reported and counted.

# CONVENTIONS

NAME is a path whose directory exists and is writable. **--** ends option processing. Modes are chmod(1) syntax.

# OPTIONS

-m, --mode=MODE
: Set the permission bits of each FIFO to MODE (chmod syntax). Symbolic modes are relative to a=rw (0666), not to 0666 minus the umask: `-m a+x` gives prwxrwxrwx and `-m 600` gives prw-------. The mode is applied by an explicit chmod after creation, so the umask does **not** remove bits that MODE grants. A mode with set-ID or sticky bits is refused with `mkfifo: mode must specify only file permission bits`; an unparsable one with `mkfifo: invalid mode`. Both are detected before anything is created. Without **-m** the mode is 0666 minus the umask (0644 for umask 022).

-Z
: Accepted and ignored (no SELinux).

--context[=CTX]
: Accepted. With a CTX, a warning `mkfifo: warning: ignoring --context; it requires an SELinux/SMACK-enabled kernel` is printed once and the FIFO is still created.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU. A `path` containing U+FFFD with no `path_bytes` is refused.

--help, --version
: Print help or version on standard output and exit 0.

# OPERANDS

One or more NAMEs; none gives `mkfifo: missing operand` and `Try 'mkfifo --help' for more information.` (status 1). An existing name of any type is an error; **mkfifo** never replaces anything.

# INPUT, OUTPUT AND STREAMS

No output on success. Diagnostics (`mkfifo: cannot create fifo 'NAME': reason`) go to standard error. Standard input is read only with **--json-in**.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Every FIFO was created. |
| 1 | Usage error, invalid mode, or at least one FIFO could not be created or have its mode set. The others are still attempted. |

# ENVIRONMENT

None; the process umask is consulted. Locale variables are ignored.

# FILES

Needs write and search permission on the directory that will hold the FIFO. Some file systems cannot hold FIFOs (FAT, some network and sandbox file systems) and fail with "Operation not permitted" or "not supported".

# EXAMPLES

Create and use a FIFO between two commands:

    $ mkfifo pipe1
    $ ls -l pipe1
    prw-r--r-- 1 me me 0 ... pipe1
    $ gzip -c < pipe1 > out.gz &      # reader blocks until a writer opens pipe1
    $ cat bigfile > pipe1             # writer; gzip receives the data
    $ rm pipe1                        # a FIFO is removed like any file

Private FIFO regardless of umask:

    mkfifo -m 600 control

Several at once, then clean up:

    mkfifo a b c && rm a b c

A FIFO whose name starts with a dash:

    mkfifo -- -p

From a JSON record naming the new FIFO:

    printf '{"path":"ctl"}\n' | mkfifo --json-in

# TROUBLESHOOTING

`mkfifo: missing operand`
: Give at least one name.

`mkfifo: cannot create fifo 'p1': File exists`
: The name exists. Remove it first, or choose another.

`mkfifo: cannot create fifo 'nodir/p7': No such file or directory`
: The directory part does not exist; `mkdir -p` it first.

`mkfifo: cannot create fifo 'x': Permission denied`
: No write permission in the directory.

`mkfifo: cannot create fifo 'x': Operation not permitted`
: The file system does not support FIFOs. Create it on a Unix file system such as /tmp.

`mkfifo: mode must specify only file permission bits` / `mkfifo: invalid mode`
: **-m** with 4755, 1777 or a typo. Use up to three octal digits or symbolic permissions without s/t.

`mkfifo: cannot set permissions of 'x': ...`
: The FIFO was created but the chmod for **-m** failed.

A command using the FIFO hangs: an open for reading waits for a writer (and vice versa). Start the other end, or inspect with `fuser pipe1` / `lsof pipe1`.

# CAVEATS

A FIFO left behind keeps blocking whatever opens it. `cp -r` recreates FIFOs as FIFOs (unless **--copy-contents**); `cp` without **-r** reads from them and blocks. On Redox `mkfifo` fails with an error saying relibc's mknodat creates only regular files.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/mkfifo --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "mkfifo invocation" (`info '(coreutils) mkfifo invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/mkfifo-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), mkfifo, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/mkfifo.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_mkfifo.sh`).

See docs/compatibility/mkfifo.md for details.

# LIMITATIONS

- On Redox `mkfifo` fails with an error saying relibc's `mknodat()` creates only regular files.
- `--help` omits the "GNU coreutils online help" footer.


# SEE ALSO

mknod(1), mkdir(1), pipe(7), fifo(7), mkfifo(3), docs/compatibility/mkfifo.md, docs/architecture.md

# VERSION

This manual describes util-core 0.7.0.
