# NAME

cp - copy files and directories

# SYNOPSIS

    cp [OPTION]... [-T] SOURCE DEST
    cp [OPTION]... SOURCE... DIRECTORY
    cp [OPTION]... -t DIRECTORY SOURCE...
    cp --help | --version

# DESCRIPTION

Copy files and directories.

# OPTIONS

-a, --archive
: Same as `-dR --preserve=all`.

--attributes-only
: Copy attributes, not data.

--backup[=CONTROL], -b, -S, --suffix
: Backups (`none`, `simple`, `existing`, `numbered`); VERSION_CONTROL and SIMPLE_BACKUP_SUFFIX are honoured.

--copy-contents, -d, -H, -L, -P
: Symlink and special-file handling.

-f, -i, -n, -u, --update[=WHEN]
: Overwrite policy (`all`, `none`, `none-fail`, `older`).

-l, -s
: Hard or symbolic links instead of copies.

-p, --preserve[=LIST], --no-preserve=LIST
: mode, ownership, timestamps, links, context, xattr, all.

--parents, -R/-r, -t, -T, -v, -x, --debug
: Directories, destination handling, verbosity.

--reflink[=WHEN], --sparse=WHEN, --remove-destination, --strip-trailing-slashes, --keep-directory-symlink
: As documented by GNU.

--help, --version
: Print help or version and exit.

--json-in
: Take the files from JSON records on standard input, one array or one object per line, as `ls --json` and `find -json` write them: each file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands. Nothing is read as JSON without this option. Not in GNU cp. A `path` containing U+FFFD with no `path_bytes` is refused. The destination directory must be given with `-t`.

# OPTION REFERENCE

Every option as `cp --help` lists it, with its long names. Descriptions follow the built-in help.

-a, --archive
: same as -dR --preserve=all

--attributes-only
: don't copy the file data, just the attributes

--backup[=CONTROL]
: make a backup of each existing destination file

-b
: like --backup but does not accept an argument

--copy-contents
: copy contents of special files when recursive

-d
: same as --no-dereference --preserve=links

--debug
: explain how a file is copied.  Implies -v

-f, --force
: if an existing destination file cannot be opened, remove it and try again (this option is ignored when the -n option is also used)

-i, --interactive
: prompt before overwrite (overrides a previous -n option)

-H
: follow command-line symbolic links in SOURCE

-l, --link
: hard link files instead of copying

-L, --dereference
: always follow symbolic links in SOURCE

-n, --no-clobber
: (deprecated) do not overwrite an existing file and do not fail; overrides a previous -i or -u. Equivalent to --update=none. See also --update.

-P, --no-dereference
: never follow symbolic links in SOURCE

-p
: same as --preserve=mode,ownership,timestamps

--preserve[=ATTR_LIST]
: preserve the specified attributes

--no-preserve=ATTR_LIST
: don't preserve the specified attributes

--parents
: use full source file name under DIRECTORY

-R, -r, --recursive
: copy directories recursively

--reflink[=WHEN]
: control clone/CoW copies. See below

--remove-destination
: remove each existing destination file before attempting to open it (contrast with --force)

--sparse=WHEN
: control creation of sparse files. See below

--strip-trailing-slashes
: remove any trailing slashes from each SOURCE argument

-s, --symbolic-link
: make symbolic links instead of copying

-S, --suffix=SUFFIX
: override the usual backup suffix

-t, --target-directory=DIRECTORY
: copy all SOURCE arguments into DIRECTORY

-T, --no-target-directory
: treat DEST as a normal file

--update[=UPDATE]
: control which existing files are updated; UPDATE={all,none,none-fail,older(default)}

-u
: equivalent to --update[=older].  See below

-v, --verbose
: explain what is being done

--keep-directory-symlink
: follow existing symlinks to directories

-x, --one-file-system
: stay on this file system

-Z
: set SELinux security context of destination file to default type

--context[=CTX]
: like -Z, or if CTX is specified then set the SELinux or SMACK security context to CTX

--json-in
: take the files from JSON on standard input (not in GNU)

--help
: display this help and exit

--version
: output version information and exit

# DIFFERENCES FROM GNU

- When the destination cannot store a source's POSIX ACL, the failure is
  reported as GNU reports it, but the group and other permissions are narrowed
  so that nobody gains access. GNU 9.7 leaves the owning group with the ACL's
  mask.
- A recursive copy creates and changes everything below the destination operand
  by name in the directory it made or examined, so replacing a directory of the
  destination with a symbolic link while cp runs does not redirect the copy. A
  symbolic link that appears at a destination file after cp examined it is not
  written through, and is reported as such.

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

Reference: GNU coreutils 9.7 (`/usr/bin/cp --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "cp invocation" (`info '(coreutils) cp invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/cp-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), cp, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/cp.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_cp.sh`).

See docs/compatibility/cp.md for details.

# LIMITATIONS

- Only the C locale: names, quotes and messages are the English/ASCII ones.
- POSIX ACLs travel with the mode (`-p`, `-a`, `--preserve=mode`, and mv between file systems): the source's access ACL and a directory's default ACL are copied, as in GNU. If the destination cannot store them the copy is reported (`preserving permissions for ...`) and, unlike GNU 9.7, which leaves the ACL mask as the owning group's permission, the group and other bits are narrowed so that nobody gains access. Extended attributes (`user.*`, and `security.*` and `trusted.*` where the caller may set them) are copied by `-a`, `--preserve=xattr` and `mv` between file systems, on files and directories; a file system without them, or an attribute the caller may not set outside `user.*`, is skipped without a word, and any other failure is reported (`preserving extended attributes for ...`). SELinux contexts are not copied separately (`--preserve=context` fails as on a kernel without SELinux; `-Z` and `--context` are accepted and ignored). ACLs and extended attributes are handled on Linux only.
- `--reflink` clones with the FICLONE ioctl (Linux). When `--reflink=always` fails, an existing destination is left as it was; GNU 9.7 empties it. Without a clone, data is copied with read/write rather than `copy_file_range`, so `--debug` states what GNU would report.
- Sparse files: holes are detected with SEEK_DATA/SEEK_HOLE and recreated; `--sparse=always` turns blocks of zeros into holes.
- Reading a FIFO source blocks until a writer appears, exactly like GNU.

# SEE ALSO

docs/compatibility/cp.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.2.

