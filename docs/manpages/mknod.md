# NAME

mknod - make block or character special files, or FIFOs

# SYNOPSIS

    mknod [OPTION]... NAME TYPE [MAJOR MINOR]
    mknod --help | --version

# DESCRIPTION

**mknod** creates a file-system node of a special type: a block device file (`b`), a character device file (`c` or `u`) or a FIFO (`p`). A device file is a name for a kernel driver identified by a **major** number (the driver) and a **minor** number (the instance); programs that open it talk to that device. Creating block and character device nodes needs privilege (root, or `CAP_MKNOD`); ordinary users get `Operation not permitted`. A FIFO needs no privilege and no numbers (mkfifo(1) does the same job).

Normally you do not need **mknod** on a modern system: device nodes are provided by devtmpfs/udev. It is used when building minimal root file systems, containers, rescue media or chroot environments (see chroot(1)), for example creating `/dev/null` as `c 1 3`. Only the first character of TYPE is examined, so `pipe` means `p` and `char` means `c`.

# CONVENTIONS

MAJOR and MINOR are numbers: decimal (`7`), octal with a leading `0` (`0777`), hexadecimal with `0x` (`0x1f`), or binary with `0b` (`0b101`); an optional leading `+` or white space is accepted. A value that does not fit in 32 bits is rejected. **--** ends options.

# OPTIONS

-m, --mode=MODE
: Set the permission bits of the new node to MODE (chmod syntax, symbolic modes relative to a=rw), applied by chmod after creation so the umask does not remove bits MODE grants. Default 0666 minus the umask. Set-ID and sticky bits are refused: `mknod: mode must specify only file permission bits`; a bad mode: `mknod: invalid mode`.

-Z
: Accepted and ignored.

--context[=CTX]
: Accepted; with a CTX prints a warning once that SELinux/SMACK is unavailable.

--help, --version
: Print help or version on standard output and exit 0.

# OPERANDS

NAME
: Path of the node to create. Must not exist.

TYPE
: `b` block special file; `c` or `u` character special file; `p` FIFO. Anything else: `mknod: invalid device type 'q'`.

MAJOR MINOR
: Required for `b`, `c`, `u`; forbidden for `p` (`extra operand '1'` followed by the line `Fifos do not have major and minor device numbers.`). Values: see CONVENTIONS. `invalid major device number 'x'` / `invalid minor device number` for a non-number; `invalid device MAJOR MINOR` if the combined device number is not representable.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | The node was created. |
| 1 | Usage error, invalid mode, number, or type, or the node could not be created or its mode not set. |

# ENVIRONMENT

None; the umask is consulted. Locale variables are ignored.

# STANDARD STREAMS

Silent on success. Diagnostics on standard error (`mknod: NAME: reason`). Standard input is not read.

# EXAMPLES

Make a FIFO (no privilege needed):

    $ mknod p2x p
    $ mknod -m 600 private p

Create `/dev/null`-style and `/dev/console`-style nodes in a chroot (as root):

    mknod -m 666 /srv/chroot/dev/null c 1 3
    mknod -m 600 /srv/chroot/dev/console c 5 1

Use hexadecimal or octal numbers:

    mknod disk b 8 0x10

Unprivileged attempt:

    $ mknod c1 c 1 3
    mknod: c1: Operation not permitted

# TROUBLESHOOTING

`mknod: missing operand` / `mknod: missing operand after 'p'`
: Need NAME and TYPE. Each ends with "Try 'mknod --help' for more information."

`mknod: missing operand after 'c'` + `Special files require major and minor device numbers.`
: Add MAJOR and MINOR. `missing operand after '1'`: MINOR missing.

`mknod: extra operand '1'` + `Fifos do not have major and minor device numbers.`
: Type `p` takes no numbers. (`extra operand '3'` alone: too many numbers for b/c.)

`mknod: invalid device type 'q'`
: Use b, c, u or p.

`mknod: invalid major device number 'x'` / `'4294967296'`
: Not a number or beyond 32 bits.

`mknod: c1: Operation not permitted`
: Device nodes need root (or CAP_MKNOD). Some containers and `nodev`-mounted file systems also refuse; the node may be created but unusable on a `nodev` mount.

`mknod: /dev/null: File exists`
: The name exists; mknod never replaces. Remove it first.

`mknod: mode must specify only file permission bits`
: **-m** had s/t bits or a value above 0777.

# CAVEATS

A device node with the wrong numbers can expose raw disks or memory. Do not make nodes writable by everyone unless they are meant to be (`null`, `zero`, `random`). The number encoding for the combined device (`makedev`) is Linux's. On Redox mknod fails with an error that relibc creates only regular files. Block and character paths were verified here only down to the "Operation not permitted" diagnostic, since the development account has no privilege.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/mknod --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "mknod invocation" (`info '(coreutils) mknod invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/mknod-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), mknod, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/mknod.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_mknod.sh`).

See docs/compatibility/mknod.md for details.

# LIMITATIONS

- On Redox `mknod` fails with an error saying relibc's `mknodat()` creates only regular files.
- Creating block/character devices needs privilege that the development account lacks, so those paths were verified only down to the "Operation not permitted" diagnostic.
- `--help` omits the "GNU coreutils online help" footer.


# SEE ALSO

mkfifo(1), chroot(1), mknod(2), fifo(7), docs/compatibility/mknod.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.3.
