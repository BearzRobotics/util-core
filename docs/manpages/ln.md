# NAME

ln - make hard links or symbolic links (shortcuts) between files

# SYNOPSIS

    ln [OPTION]... [-T] TARGET LINK_NAME
    ln [OPTION]... TARGET
    ln [OPTION]... TARGET... DIRECTORY
    ln [OPTION]... -t DIRECTORY TARGET...
    ln --json-in [OPTION]... -t DIRECTORY < records
    ln --help | --version

# DESCRIPTION

**ln** gives a file another name. By default it makes **hard links**: a second directory entry for the same inode, so both names are equally the file, share data, permissions and ownership, and the data lives until the last name is removed. Hard links cannot cross file systems and cannot name directories. With **-s** it makes **symbolic links** (symlinks, soft links): small files containing a path that the kernel resolves each time the link is used. A symbolic link may point anywhere, across file systems, to directories, or to something that does not exist (a dangling link); **ln -s does not check that the target exists** and does not rewrite the text you give it.

There are four forms. (1) `TARGET LINK_NAME`: create LINK_NAME (unless it is an existing directory, see below). (2) `TARGET`: create a link with TARGET's last path component in the current directory. (3) `TARGET... DIRECTORY` and (4) `-t DIRECTORY TARGET...`: create one link per TARGET inside DIRECTORY, named by the TARGET's last component. Operand roles are decided from the last operand: if it is a directory (or a symbolic link to one, unless **-n**) the links go into it.

# CONVENTIONS

TARGET is the existing thing (or, for **-s**, the text stored in the link); LINK_NAME is the new name. Remember the order is the same as cp(1): existing first, new second. **--** ends options.

# OPTIONS

-s, --symbolic
: Make symbolic links. The link contains TARGET exactly as written. A relative TARGET is resolved relative to the directory that contains the link, not your current directory; `ln -s a sub/l` produces a link `sub/l -> a` that is dangling unless `sub/a` exists (use **-r** or write `../a`).

-r, --relative
: With **-s**, compute the link text relative to the link's directory: `ln -sr a sub/rel` stores `../a`. Without **-s**: `ln: cannot do --relative without --symbolic`.

-f, --force
: Remove an existing destination before linking. Does nothing about directories, and refuses (`are the same file`) if removal would destroy the only name of the data.

-i, --interactive
: Ask `ln: replace 'DEST'? ` on standard error before removing an existing destination; first character `y` or `Y` means yes, anything else (or end of input) means no and the file is left, and the final status is 1. Of **-i** and **-f** the last one counts. With **-i** and no backup, an existing destination that is the same file as the source is refused ("same file", status 1) instead of asked about.

-b, --backup[=CONTROL]
: Rename an existing destination to a backup instead of failing (and instead of **-f** deleting it). **-b** takes no argument. CONTROL values: **none**/**off**, **simple**/**never** (`NAME~`), **existing**/**nil** (numbered if numbered backups exist, else simple), **numbered**/**t** (`NAME.~N~`, one more than the highest). Default control from `$VERSION_CONTROL`, else **existing**. Invalid words fail with "invalid argument ... for 'backup type'". A backup is enough to replace the destination: **-b** alone moves the old file to its backup name and makes the link (no **-f** needed).

-S, --suffix=SUFFIX
: Backup suffix for simple backups; implies **-b**. Default `$SIMPLE_BACKUP_SUFFIX`, else `~`. Empty or containing `/` means `~`.

-L, --logical
: With hard links, if TARGET is a symbolic link, link to what it points to.

-P, --physical
: With hard links, link to the symbolic link itself. This is the default on Linux; `ln s hs` where `s` is a symlink gives a second name for the symlink, not for its target. Last of **-L**/**-P** wins.

-n, --no-dereference
: If LINK_NAME is a symbolic link to a directory, treat it as an ordinary file rather than as the directory to link into. This makes `ln -sfn NEW current` replace the `current` symlink atomically-ish instead of creating `NEW`-named links inside the old target directory. Without it, `ln -s a dl` where `dl -> sub` creates `sub/a`.

-t, --target-directory=DIRECTORY
: Create the links inside DIRECTORY. Must be a directory (`ln: target 'x' is not a directory`, or `failed to access 'x': ...`). Not with **-T**.

-T, --no-target-directory
: Treat LINK_NAME as a normal file even if it is a directory. Exactly two operands. `ln -T a d` where d is a directory fails with "File exists" instead of linking `d/a`. Combining with **-f**: `ln -sfT a dl` replaces `dl` when it is a symbolic link.

-v, --verbose
: Print each link made on standard output, in GNU's wording: `'LINK' => 'TARGET'` for hard links, `'LINK' -> 'TARGET'` for symbolic links, and with a backup `'LINK~' ~ 'LINK' -> 'TARGET'`.

-d, -F, --directory
: Try to hard link a directory instead of refusing it beforehand. Linux does not allow it, not even to the superuser.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. The names are the sources: give the destination with `-t DIRECTORY`. Nothing is read as JSON without this option. Not in GNU. A `path` containing U+FFFD with no `path_bytes` is refused.

--help, --version
: Print help or version on standard output and exit 0.

# OPERANDS AND SPECIAL VALUES

With one operand, the link is created in the current directory under the target's basename: `ln /usr/share/x/file` makes `./file`; if that is the same name already there you get `failed to create hard link './a': File exists`. A hard link to a directory fails with `d: hard link not allowed for directory`; with **-d** it is attempted, and the system refuses it. A hard link whose target does not exist fails with `failed to access 'nope': No such file or directory`. A dangling symbolic link is fine. `ln -s '' name` fails (empty target). `-` is just a file name.

# INPUT, OUTPUT AND STREAMS

Standard output: only **-v** lines. Standard error: diagnostics and the **-i** question. Standard input: the answer to **-i**, or JSON records with **--json-in**.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Every link was created. |
| 1 | A link could not be made (file exists, no such target, same file, permission denied, cross-device, hard link to a directory, **-i** declined) or a usage error. Other operands are still processed. |

# ENVIRONMENT

VERSION_CONTROL
: Backup control when **--backup** or **-b** gives none.

SIMPLE_BACKUP_SUFFIX
: Suffix of simple backups when **-S** is not given.

Locale variables are ignored (C locale).

# FILES

Creating a link needs write and search permission in the directory that will hold it. A hard link may also be refused by kernel policy (on Linux, `fs.protected_hardlinks` limits hard links to files you do not own).

# EXAMPLES

Hard link, then see that both names are one inode:

    $ ln -v a h
    'h' => 'a'
    $ ls -li a h

Symbolic link and verbose output:

    $ ln -sv a s
    's' -> 'a'

A relative symbolic link in another directory (text becomes `../a`):

    ln -sr a sub/rel

Repoint a "current" symlink at a new release, replacing the old link and not following it:

    ln -sfn releases/2026-12-13 current

Link several files into a directory:

    ln -s -t bin /opt/tool/a /opt/tool/b      # bin/a -> /opt/tool/a, bin/b ...

Replace and keep what was there:

    $ ln -sb b s -v
    's~' ~ 's' -> 'b'

Ask first:

    ln -si new existing

A file whose name starts with a dash:

    ln -s -- -x lx

Link files named in JSON records into a directory (needs -t):

    ls --json *.c | ln --json-in -s -t ../src-links

# TROUBLESHOOTING

`ln: missing file operand` and `Try 'ln --help' for more information.`
: No operands. With only **-t** or **-T** and one operand: `missing destination file operand after 'a'` (with **-T**).

`ln: failed to create hard link 'h': File exists` / `failed to create symbolic link 's': File exists`
: LINK_NAME already exists. Choose another name, or add **-f** (replace), **-b** (keep a backup) or **-i** (ask). If LINK_NAME is a directory (or link to one) the link goes inside it; use **-T** to make that an error, or **-n** to not follow a symlink.

`ln: failed to access 'nope': No such file or directory`
: A hard link needs an existing TARGET. For a symbolic link to a path that does not exist (yet), use **-s**.

`ln: d: hard link not allowed for directory`, or with **-d** `failed to create hard link 'x' => 'd': Operation not permitted`
: Hard links to directories are not possible; use **-s**.

`ln: failed to create hard link 'x' => 'y': Invalid cross-device link`
: Hard links cannot cross file systems (mounts). Use **-s**, or copy.

`ln: failed to create hard link ...: Operation not permitted`
: The file system or `fs.protected_hardlinks` forbids it (or the target is not yours). Use **-s**.

`ln: failed to create symbolic link 'sub/x': Permission denied` / `No such file or directory`
: The directory is not writable, or the directory part of LINK_NAME does not exist (symbolic link: only the directory part must exist, not the target).

`ln: 'a' and './a' are the same file`
: Source and destination are one inode, and replacing would lose the data (this applies to **-f** and **-i**, and to a hard link whose TARGET is a symlink that leads to LINK_NAME).

`ln: cannot do --relative without --symbolic`, `cannot combine --target-directory and --no-target-directory`
: Incompatible options.

`ln: target 'c': No such file or directory` / `target 'a' is not a directory`
: Three or more operands (or **-t**) but the last is not a directory. Create it or fix the order.

A symbolic link that does not work (`ls -L` fails on it): the text is relative to the link's own directory. `readlink -f LINK` shows where it resolves; recreate with **-sr** or an absolute target.

# CAVEATS

Deleting through any hard link name only removes that name. Editing through any hard link changes the single shared file (some editors replace the file instead and silently break the link). A symbolic link's permissions are irrelevant; those of the target apply. Backup and replace are two steps (rename, then link): not atomic; for an atomic swap of a "current" symlink make the new link under a temporary name and mv(1) it over (`mv -T`).

# OPTION REFERENCE

Every option as `ln --help` lists it, with its long names. Descriptions follow the built-in help.

-b
: like --backup but does not accept an argument

--backup[=CONTROL]
: make a backup of each existing destination file

-d, -F, --directory
: allow the superuser to attempt to hard link directories (note: will probably fail due to system restrictions, even for the superuser)

-f, --force
: remove existing destination files

-i, --interactive
: prompt whether to remove destinations

-L, --logical
: dereference TARGETs that are symbolic links

-n, --no-dereference
: treat LINK_NAME as a normal file if it is a symbolic link to a directory

-P, --physical
: make hard links directly to symbolic links

-r, --relative
: with -s, create links relative to link location

-s, --symbolic
: make symbolic links instead of hard links

-S, --suffix=SUFFIX
: override the usual backup suffix

-t, --target-directory=DIRECTORY
: specify the DIRECTORY in which to create the links

-T, --no-target-directory
: treat LINK_NAME as a normal file always

-v, --verbose
: print name of each linked file

--help
: display this help and exit

--version
: output version information and exit

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/ln --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "ln invocation" (`info '(coreutils) ln invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/ln-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), ln, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/ln.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_ln.sh`).

See docs/compatibility/ln.md for details.

# DIFFERENCES FROM GNU

- With -i and no backup, a destination that holds the source's data is refused ("'SRC' and 'DEST' are the same file", status 1), as it is with -f. GNU 9.7 asks and then destroys the data.
- For a hard link (without -L and without a backup), a TARGET that is a symbolic link leading to LINK_NAME is refused the same way when LINK_NAME is the file's only name (`ln -f link file`). GNU 9.7 replaces the file by a link that points at itself, losing the data.

# LIMITATIONS

- `--help` is shorter than GNU's.


# SEE ALSO

link(1), unlink(1), ls(1), readlink(1), cp(1), mv(1), rm(1), symlink(7), link(2), symlink(2), docs/compatibility/ln.md, docs/architecture.md

# VERSION

This manual describes util-core 0.7.0.
