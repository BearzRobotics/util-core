# NAME

cp - copy files and directories

# SYNOPSIS

    cp [OPTION]... [-T] SOURCE DEST
    cp [OPTION]... SOURCE... DIRECTORY
    cp [OPTION]... -t DIRECTORY SOURCE...
    cp --json-in [OPTION]... -t DIRECTORY < records
    cp --help | --version

# DESCRIPTION

**cp** copies SOURCE to DEST, or several SOURCEs into DIRECTORY. By default it copies regular files only; directories need **-r**/**-R** (or **-a**). The copy is a new file with a new inode. Its data are copied (using a copy-on-write clone where the file system supports it, a copy offload where possible, and hole-preserving logic for sparse files); only the permission bits that the umask allows, minus special bits, are kept unless **-p**/**--preserve** or **-a** ask for more.

The destination form is chosen like in mv(1): with **-t** every operand is a source; with **-T** exactly two operands and DEST is always a file; otherwise if the last operand is an existing directory (symbolic link to a directory counts) the others are copied into it as `DIRECTORY/basename`, and with exactly two operands that are not a directory DEST is the new file name. Copying never modifies a source, with the single exception of **--remove-destination**/backup special cases on the destination.

A recursive copy builds the destination by name inside directories that cp itself created, so replacing a destination directory by a symbolic link during the copy does not redirect it. Failures on one file do not stop the others: each is reported and the final status is 1.

# CONVENTIONS

SOURCE, DEST, DIRECTORY are paths. **--** ends option processing, so `cp -- -f x` copies a file named `-f`. Long options may be abbreviated when unambiguous. Word arguments (**--update**, **--reflink**, **--sparse**, **--preserve**) accept unambiguous prefixes.

# OPTIONS

## What is copied

-r, -R, --recursive
: Copy directories recursively. Without it a directory operand is skipped with `cp: -r not specified; omitting directory 'src'` and the status is 1. Unless **-H**, **-L** or **-a** says otherwise, a recursive copy does not follow symbolic links (it copies them as links); a non-recursive copy follows them (copies the file they point to).

-a, --archive
: Same as **-dR --preserve=all**: recursive, symbolic links copied as links, hard links among the sources preserved, and mode, ownership (if privileged), timestamps, links and extended attributes preserved. Failing to preserve something requested this way is reported.

-d
: Same as **--no-dereference --preserve=links**.

-P, --no-dereference
: Never follow symbolic links in SOURCE: copy the link itself.

-L, --dereference
: Always follow symbolic links in SOURCE: copy what they point to.

-H
: Follow symbolic links named on the command line only.

--copy-contents
: With **-r**, read the contents of FIFOs and special files instead of recreating them. Without it `cp -r fifo copy` makes a new FIFO; without **-r** a FIFO source is read (and blocks until a writer appears, as in GNU).

--attributes-only
: Create the destination and give it the requested attributes (mode, ownership, timestamps, and so on) without copying any data. A new file has size 0; an existing destination keeps its contents.

-x, --one-file-system
: With **-r**, do not descend into directories on a different file system from the one the operand is on.

--parents
: Use the full source name under DIRECTORY: `cp --parents src/sub/f dst` creates `dst/src/sub/f`, making missing directories. The destination must be a directory; otherwise `with --parents, the destination must be a directory`.

--strip-trailing-slashes
: Remove trailing slashes from each SOURCE (so a symbolic link to a directory named `link/` is treated as the link).

-l, --link
: Make hard links instead of copying. Fails across file systems ("Invalid cross-device link") or where hard links are not permitted. Cannot be combined with **-s** (`cannot make both hard and symbolic links`).

-s, --symbolic-link
: Make symbolic links instead of copying. The link text is the source name as given, so a relative source is only meaningful when DEST is in the same directory (or the link is made relative to where it will live).

## Existing destinations

-f, --force
: If an existing destination cannot be opened for writing, remove it and try again. Ignored when **-n** is also used. Does not suppress errors about other problems.

-i, --interactive
: Ask `cp: overwrite 'DEST'? ` on standard error before replacing a destination. Only a first character `y` or `Y` means yes. A declined question skips the file and the status is 1. Overrides an earlier **-n**.

-n, --no-clobber
: Never overwrite an existing destination; silent skip, status 0 (but **cp** prints `cp: warning: behavior of -n is non-portable and may change in future; use --update=none instead` on standard error). Equals **--update=none**; overrides an earlier **-i**/**-u**.

-u, --update[=UPDATE]
: UPDATE is **all** (replace always; the default without the option), **none** (never replace, silently), **none-fail** (never replace; a skipped file is reported as `not replacing 'DEST'` and the status is 1) or **older** (replace only when the source is newer than the destination; this is also what **-u** or **--update** without a value means). Accepts unambiguous prefixes.

--remove-destination
: Delete each existing destination before copying instead of opening it for writing. Use it to replace a file that is a hard link or a symbolic link (the link is replaced, not written through) or that is a running executable.

--backup[=CONTROL], -b
: Back up each existing destination before replacing it. **-b** takes no argument. CONTROL: **none**/**off**, **simple**/**never** (`NAME~`), **existing**/**nil**, **numbered**/**t** (`NAME.~N~`). With no CONTROL `$VERSION_CONTROL`, else **existing**. Not combinable with **-n** or **--update=none-fail** (`--backup is mutually exclusive with -n or --update=none-fail`). As in GNU, with **-f --backup** and SOURCE and DEST the same existing regular file, a backup is made.

-S, --suffix=SUFFIX
: Backup suffix, implies **-b**. Default `$SIMPLE_BACKUP_SUFFIX`, else `~`. An empty suffix or one containing `/` becomes `~`.

--keep-directory-symlink
: With **-r**, when the destination already has a symbolic link to a directory where a source directory is to go, copy into the link's target instead of replacing the link.

## Attributes

-p
: Same as **--preserve=mode,ownership,timestamps**.

--preserve[=ATTR_LIST]
: Preserve the listed attributes, a comma-separated list of **mode** (permissions, including POSIX ACLs), **ownership** (user and group, only if privileged, otherwise reported or silently skipped as in GNU), **timestamps**, **links** (hard links among the sources), **xattr** (extended attributes), **context** (fails: no SELinux support), **all**. With no list: mode, ownership, timestamps. An unknown word fails with the list of valid words.

--no-preserve=ATTR_LIST
: Do not preserve the listed attributes (same words). Applies after **--preserve** and **-a**, regardless of order.

-Z, --context[=CTX]
: Accepted. A CTX gives the warning `ignoring --context; it requires an SELinux-enabled kernel`.

## Data transfer

--reflink[=WHEN]
: **always** (the default with no WHEN): make a copy-on-write clone (FICLONE); fail with `failed to clone 'DEST' from 'SRC': Invalid cross-device link` (or Operation not supported) if impossible. **auto**: clone if possible, else normal copy (the default). **never**: always a normal copy. **--reflink=always** requires **--sparse=auto** (`--reflink can be used only with --sparse=auto`); **--sparse=never** turns **auto** into **never**.

--sparse=WHEN
: **auto** (default): detect holes in the source with SEEK_DATA/SEEK_HOLE and make the copy sparse too. **always**: also turn long runs of zero bytes into holes. **never**: write all zeros as data (the copy uses disk blocks even if the source was sparse).

-v, --verbose
: Print `'SRC' -> 'DEST'` for each copy on standard output (and `removed 'DEST'`, `(backup: 'DEST~')` when applicable; directories created are named in a recursive copy).

--debug
: Implies **-v**; also states how each file was copied: `copy offload: yes, reflink: unsupported, sparse detection: no`.

-t, --target-directory=DIRECTORY
: Copy all SOURCEs into DIRECTORY, which must exist. Only once. Not with **-T**.

-T, --no-target-directory
: DEST is never a directory to copy into. Exactly two operands (`extra operand`). `cp -T a dir` fails with "cannot overwrite directory 'dir' with non-directory"; `cp -rT src existing-dir` merges the contents of `src` into `existing-dir` rather than creating `existing-dir/src`.

--json-in
: take the files from JSON on standard input (not in GNU)

--help, --version
: Print help or version on standard output and exit 0.

# OPERANDS AND SPECIAL VALUES

`-` is a file name, not standard input; to copy standard input use `cat > file`. Copying a file onto itself fails with `'a' and 'a' are the same file` (status 1), also for two names of one inode. Copying a directory into itself fails with `cannot copy a directory, 'ld', into itself, 'dl/ld'`. Moving file contents is not done: use mv(1).

# OPTION PRECEDENCE AND DEFAULTS

    symbolic links:      -L | -H | -P | -d | -a   (last wins)
                         none given: recursive ? -P : -L   (-l makes -L)
    overwrite policy:    -n / -i / -f / -u / --update  (-n forces update=none,
                         -i overrides -n)
    preserve:            -a / -p / --preserve  then --no-preserve removes
    -n | --update=none[-fail]  with  -b | -S   ==> usage error
    -l with -s ==> usage error      --reflink=always with --sparse!=auto ==> error

    default attributes of a new file:  mode = source mode & ~umask
    with -p:                           mode kept exactly, owner/group, times
    default data path:  reflink (if auto & supported) -> copy offload ->
                        read/write loop; sparse holes kept when --sparse=auto

# INPUT, OUTPUT AND STREAMS

Standard output carries only **-v**/**--debug** lines, buffered and flushed before any prompt or diagnostic so ordering is as in GNU. Diagnostics and prompts use standard error; prompt answers come from standard input. Copying reads the source once, sequentially; an interrupted copy can leave a partial destination file (it is not created atomically). To copy atomically, copy to a temporary name and mv(1) it.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | All requested copies were made, or skipped by **-n**, **--update=none** or **--update=older**. |
| 1 | Any failure (missing source, permission, directory without **-r**, same file, declined **-i** question, **none-fail** skip, failed attribute preservation requested with **-a**/**--preserve**) or a usage error. |

# ENVIRONMENT

VERSION_CONTROL
: Default backup control for **-b**/**--backup** without an argument.

SIMPLE_BACKUP_SUFFIX
: Default suffix for simple backups.

POSIXLY_CORRECT
: If set (to anything), a dangling symbolic link at the destination is opened and the file it names is created, as POSIX requires; otherwise cp refuses to write through it.

Locale variables are ignored (C locale).

# FILES

Needs read permission on sources, and write and search permission on the destination directory (and write on an existing destination file unless **-f**, **--remove-destination** or backups apply). With **--parents**, missing intermediate directories are created with the mode of the corresponding source directories (subject to umask).

# EXAMPLES

Copy a file and keep its mode and times:

    cp -p a c

Copy a directory tree (**-v** shows what is made):

    $ cp -rv src dst
    'src' -> 'dst/src'
    'src/sub' -> 'dst/src/sub'
    'src/sub/f' -> 'dst/src/sub/f'

Make an exact archival copy including hard links among the sources:

    cp -a src srcA

Copy the contents of a directory into an existing one:

    cp -rT src existing

Keep a backup of what is replaced:

    $ cp -b n a          # makes a~
    $ cp --backup=numbered n a      # a.~1~, a.~2~, ...

Copy only files that are newer than the destination, or fail if anything is skipped:

    cp -u build/* /srv/www/
    cp --update=none-fail new.conf /etc/app.conf

Do not overwrite, without the -n warning:

    cp --update=none a b

Create hard links (no data copied) and symbolic links:

    cp -l a hardlink
    cp -s a symlink       # link text is "a"

Copy only the metadata (an empty file with the same mode and times):

    cp --attributes-only -p a shell

Fast copy-on-write clone, fall back to an ordinary copy if not possible; refuse to copy across clone boundaries:

    cp --reflink=auto big.img big2.img
    cp --reflink=always big.img big3.img

Copy a file whose name starts with a dash into a directory:

    cp -- -f dst/

Copy files listed as JSON records (needs -t):

    ls --json *.conf | cp --json-in -t backup

Copy a tree to a backup mount, preserving everything and not crossing mount points:

    cp -ax /home/me /mnt/backup/

# TROUBLESHOOTING

`cp: missing file operand` / `cp: missing destination file operand after 'a'`
: Too few operands. Followed by "Try 'cp --help' for more information." (status 1).

`cp: cannot stat 'nope': No such file or directory`
: The source does not exist. Check the name and the current directory.

`cp: -r not specified; omitting directory 'src'`
: Add **-r** (or **-a**).

`cp: cannot create regular file 'DEST': Permission denied`
: No write/search permission in the destination directory, or an existing read-only destination (**-f** removes and recreates it; look at `ls -ld`).

`cp: cannot open 'SRC' for reading: Permission denied`
: You cannot read the source. Check the file's mode and every directory above it.

`cp: target 'c': No such file or directory` or `Not a directory`
: More than two operands, but the last is not a directory. Create it, or use **-t**.

`cp: target directory 'nonex': No such file or directory`
: The directory given to **-t** does not exist.

`cp: cannot overwrite directory 'dst' with non-directory 'a'`
: Copying a file onto a directory name. Give `dst/` as destination or choose another name.

`cp: cannot copy a directory, 'ld', into itself, 'dl/ld'`
: The destination is inside the source tree (here it resolved through the symbolic link `dl`). Copy elsewhere.

`cp: 'a' and 'a' are the same file`
: Source and destination are the same inode; nothing was copied.

`cp: not replacing 'a'`
: **--update=none-fail** skipped an existing destination.

`cp: overwrite 'a'? ` and status 1
: **-i** and the answer was not `y` (or standard input was empty).

`cp: failed to clone 'DEST' from 'SRC': Invalid cross-device link`
: **--reflink=always** across file systems, or on one without clone support. Use **--reflink=auto**.

`cp: invalid argument 'bogus' for '--sparse'` (also `--no-preserve`, `--update`, `--reflink`)
: The message lists the accepted words.

`cp: cannot make both hard and symbolic links`, `--reflink can be used only with --sparse=auto`, `--backup is mutually exclusive with -n or --update=none-fail`
: Incompatible options; remove one.

`cp: cannot preserve security context without an SELinux-enabled kernel`
: **--preserve=context** (or **-a** is fine, it does not include context). Drop it.

`cp: preserving permissions for ...` or `preserving extended attributes for ...`
: The destination file system cannot store ACLs or xattrs; see LIMITATIONS.

Unexpectedly large copy of a sparse file: check **--sparse=never** or a destination file system without sparse support; `du -k` shows real usage.

A copy hangs with no output: the source is a FIFO with no writer; give **-r** (recreates the FIFO) or start the writer.

# CAVEATS

Overwriting is the default: `cp a b` silently replaces b. If DEST is a hard link to other names, writing through it changes all of them; use **--remove-destination** or **-b**. If DEST is a symbolic link, the file it points to is written (**-P**/**-d** copy links, not their targets). **-f** is not "force overwrite everything" and does not override **-n**. **-a** needs privilege to preserve ownership and prints errors when it cannot preserve what it was asked to.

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

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/cp --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "cp invocation" (`info '(coreutils) cp invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/cp-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), cp, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/cp.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_cp.sh`).

See docs/compatibility/cp.md for details.

# LIMITATIONS

- Messages are English; quoting follows the locale's codeset (‘ ’ and printable non-ASCII names in a UTF-8 locale).
- POSIX ACLs travel with the mode (`-p`, `-a`, `--preserve=mode`, and mv between file systems): the source's access ACL and a directory's default ACL are copied, as in GNU. If the destination cannot store them the copy is reported (`preserving permissions for ...`) and, unlike GNU 9.7, which leaves the ACL mask as the owning group's permission, the group and other bits are narrowed so that nobody gains access. Extended attributes (`user.*`, and `security.*` and `trusted.*` where the caller may set them) are copied by `-a`, `--preserve=xattr` and `mv` between file systems, on files and directories; a file system without them, or an attribute the caller may not set outside `user.*`, is skipped without a word, and any other failure is reported (`preserving extended attributes for ...`). SELinux contexts are not copied separately (`--preserve=context` fails as on a kernel without SELinux; `-Z` and `--context` are accepted and ignored). ACLs and extended attributes are handled on Linux only.
- `--reflink` clones with the FICLONE ioctl (Linux). When `--reflink=always` fails, an existing destination is left as it was; GNU 9.7 empties it. Without a clone, data is copied with read/write rather than `copy_file_range`, so `--debug` states what GNU would report.
- Sparse files: holes are detected with SEEK_DATA/SEEK_HOLE and recreated; `--sparse=always` turns blocks of zeros into holes.
- Reading a FIFO source blocks until a writer appears, exactly like GNU.


# SEE ALSO

mv(1), ln(1), install(1), rm(1), dd(1), docs/compatibility/cp.md, docs/architecture.md

# VERSION

This manual describes util-core 0.7.0.
