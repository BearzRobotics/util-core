# NAME

mv - move (rename) files and directories

# SYNOPSIS

    mv [OPTION]... [-T] SOURCE DEST
    mv [OPTION]... SOURCE... DIRECTORY
    mv [OPTION]... -t DIRECTORY SOURCE...
    mv --json-in [OPTION]... -t DIRECTORY < records
    mv --help | --version

# DESCRIPTION

**mv** renames SOURCE to DEST, or moves one or more SOURCEs into an existing DIRECTORY. On the same file system a move is a single rename(2): it is atomic, keeps the inode (so hard links, ownership, timestamps and open file descriptors are unaffected) and costs the same for a 1-byte file as for a 1-TB tree.

When source and destination are on different file systems rename(2) fails with "Invalid cross-device link" and **mv** falls back to copy-then-delete: the tree is copied with the cp(1) engine (mode, ownership where permitted, timestamps, hard links, symbolic links as links, POSIX ACLs and extended attributes are preserved) and each source is removed only after its copy succeeded. A directory tree is therefore briefly present twice, an interruption can leave a partial copy at the destination with the source intact, and the result is a new inode. **--no-copy** forbids this fallback.

The form is chosen from the operands: with **-t DIRECTORY** every operand is a source; with **-T** exactly two operands are expected and DEST is never treated as a directory; otherwise, if the last operand is an existing directory (a symbolic link to a directory counts) all earlier operands are moved into it, and with exactly two operands that are not a directory it is a plain rename.

# CONVENTIONS

SOURCE and DEST are paths. **--** ends option processing. Long options may be abbreviated when unambiguous. Names in messages are quoted in the GNU style.

# OPTIONS

--backup[=CONTROL], -b
: Before overwriting an existing destination, rename it to a backup name. **-b** takes no argument and uses the default control; **--backup=CONTROL** selects it: **none** or **off** (never), **simple** or **never** (always `NAME~`), **existing** or **nil** (numbered if numbered backups already exist, else simple), **numbered** or **t** (always `NAME.~N~`). With no CONTROL, `$VERSION_CONTROL` is used if set, else **existing**. With **-v** the message becomes `renamed 'a' -> 'b' (backup: 'b~')`. An invalid value fails with "invalid argument ... for 'backup type'" and the list of valid names. Cannot be combined with **-n**, **--update=none**, **--update=none-fail** or **--exchange**.

-S, --suffix=SUFFIX
: Use SUFFIX instead of `~` for simple backups, and imply **-b**. Default `$SIMPLE_BACKUP_SUFFIX`, else `~`. An empty suffix, or one containing `/`, is replaced by `~`.

-f, --force
: Do not prompt before overwriting. Overrides an earlier **-i** or **-n**; the last of **-f**, **-i**, **-n** wins.

-i, --interactive
: Prompt `mv: overwrite 'DEST'? ` on standard error before replacing an existing destination. Anything but a first character `y` or `Y` means no. A declined question skips that source and the final status is 1.

-n, --no-clobber
: Never overwrite: an existing destination is left alone and that source is not moved. Implies **--update=none**. Silent, and does not by itself change the exit status (0 in testing).

-u, --update[=UPDATE]
: Replace the destination only under a condition. UPDATE is **all** (replace always, the default behavior without the option), **none** (never replace, silently), **none-fail** (never replace; skipping is an error, status 1, message `not replacing 'DEST'`), or **older** (replace only when the source's modification time is newer than the destination's). **-u** alone means **--update=older**. Prefixes of the words are accepted. A later **-n** forces **none**. An invalid word fails with the list of valid arguments.

-t, --target-directory=DIRECTORY
: Move all SOURCEs into DIRECTORY. DIRECTORY must exist and be a directory (`mv: target directory 'x': No such file or directory`). May be given only once ("multiple target directories specified"), and cannot be combined with **-T**.

-T, --no-target-directory
: Treat DEST as a normal file, never as a directory to move into. Exactly two operands are allowed (`extra operand 'x'` otherwise). This is how `mv -T a b` fails with "Directory not empty" instead of creating b/a when b is a non-empty directory.

--strip-trailing-slashes
: Remove trailing slashes from each SOURCE before moving. Needed for `mv link/ elsewhere` when `link` is a symbolic link to a directory: with a trailing slash the name refers to the directory it points to, and the rename fails with "Not a directory"; stripped, the link itself is moved.

--no-copy
: Fail with "Invalid cross-device link" instead of copying when a rename is not possible. Use it when a cheap atomic move is required or a silent multi-gigabyte copy would be a mistake.

--exchange
: Atomically swap SOURCE and DEST (Linux renameat2 RENAME_EXCHANGE); both must exist. Cannot be combined with **--backup**. Fails with "No such file or directory" when a name is missing, "one is inside the other" for a directory and its descendant, and on file systems without support. Needs exactly two operands.

-v, --verbose
: Print one line per item on standard output: `renamed 'a' -> 'b'` for a rename; for a cross-device copy `created directory`, `copied 'a' -> 'b'` and `removed 'a'` / `removed directory 'a'` lines.

--debug
: Implies **-v** and adds how files were copied (`copy offload: yes, reflink: unsupported, sparse detection: no`) for the copy fallback.

-Z, --context
: Accepted and ignored (SELinux contexts are not handled).

--json-in
: take the files from JSON on standard input (not in GNU)

--help, --version
: Print help or version on standard output and exit 0.

# OPERANDS AND SPECIAL VALUES

Moving a file onto itself (`mv same ./same`, or two names of one inode) fails with `'same' and './same' are the same file`. Moving a directory into itself or one of its descendants fails with `cannot move 'd1' to a subdirectory of itself, 'd1/x'`. A directory cannot replace a non-directory and a non-directory cannot replace a directory. Replacing an empty directory by a directory works; a non-empty one gives "Directory not empty". `.` and `..` cannot be sources. Standard input is never used as an operand.

# PRECEDENCE

    -f   -i   -n        last one on the command line wins
    -n  ==> --update=none  (overrides an earlier -u)
    -b/-S + (-n | --update=none[-fail] | --exchange)  ==> usage error
    -t and -T together  ==> error
    -t given            ==> every operand is a source
    -T given            ==> exactly 2 operands, DEST is a file
    else last operand is a directory ==> move into it
    else exactly 2 operands ==> rename

# INPUT, OUTPUT AND STREAMS

Verbose lines are written to standard output (buffered, flushed before any prompt or diagnostic so ordering is preserved). Prompts and errors go to standard error; answers are read from standard input. If the destination is not writable and standard input is a terminal (and not **-f**), the question is `mv: replace 'x', overriding mode 0444 (r--r--r--)? `.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Every source was moved or deliberately skipped (**-n**, **--update=none**, **--update=older**). |
| 1 | Any failure, a declined **-i** prompt, **--update=none-fail** skipping, or a usage error (missing operand, bad option, bad argument). |

With several sources an error on one does not stop the others.

# ENVIRONMENT

VERSION_CONTROL
: Default backup control for **--backup** and **-b** without an argument. Invalid values are errors, reported as coming from `$VERSION_CONTROL`.

SIMPLE_BACKUP_SUFFIX
: Default suffix for simple backups when **-S** is not given.

Locale variables are ignored (C locale).

# FILES

Needs write and search permission on the directories that contain the source and the destination (the source's parent loses an entry; the destination's parent gains one). A sticky source directory also needs ownership.

# EXAMPLES

Rename a file, showing the result:

    $ mv -v a b
    renamed 'a' -> 'b'

Keep the file that would be overwritten:

    $ mv -vb a b
    renamed 'a' -> 'b' (backup: 'b~')

Numbered backups:

    $ mv -v --backup=numbered a b
    renamed 'a' -> 'b' (backup: 'b.~1~')

Move several files into a directory (the form that is safe when the list comes from a pipeline):

    mv -v -t dst b b~

Move a directory tree to another file system (copy then delete):

    $ mv -v tree /dev/shm/dest/
    created directory '/dev/shm/dest/tree'
    ...
    removed directory 'tree'

Refuse to copy across file systems:

    $ mv --no-copy one /dev/shm/
    mv: cannot move 'one' to '/dev/shm/one': Invalid cross-device link

Only replace older files, and fail loudly if something is skipped:

    mv -u new.conf /etc/app/new.conf
    mv --update=none-fail a b

Swap two names atomically (for example swapping a live directory and its replacement):

    mv --exchange current staging

Move a file named with a leading dash:

    mv -- -odd ./odd

Move the files listed by ls --json (needs -t):

    ls --json *.log | mv --json-in -t archive

# TROUBLESHOOTING

`mv: missing file operand` / `mv: missing destination file operand after 'a'`
: Too few operands. Give a source and a destination, or **-t DIR** and sources. Each is followed by "Try 'mv --help' for more information." and status 1.

`mv: cannot stat 'nope': No such file or directory`
: The source does not exist. Check the spelling and the working directory.

`mv: target 'c': No such file or directory` (also `Not a directory`)
: Three or more operands were given but the last is not an existing directory. Create it, or fix the order of arguments (the target is last, or use **-t**).

`mv: cannot move 'a' to 'dd/a': Permission denied`
: No write/search permission in the destination directory, or in the source's directory. `ls -ld dd .`; `chmod u+w dd`.

`mv: cannot overwrite 'dst': Directory not empty` / `cannot overwrite directory 'x' with non-directory`
: A non-empty directory (or a type mismatch) is in the way. Remove it, or move into it with `mv src dst/`.

`mv: cannot move 'lnk/' to 'lnk3': Not a directory`
: The source has a trailing slash and is a symbolic link; use **--strip-trailing-slashes** or drop the slash.

`mv: cannot move 'nw' to '/dev/shm/nw': Invalid cross-device link`
: Only with **--no-copy**. Without it a copy is made instead.

`mv: 'same' and './same' are the same file`
: Source and destination resolve to one inode. Nothing is done; status 1.

`mv: cannot move 'd1' to a subdirectory of itself, 'd1/x'`
: Destination is inside the source. Pick a path outside the tree.

`mv: not replacing 'old'`
: **--update=none-fail** found an existing destination.

`mv: overwrite 'b'? ` then status 1
: **-i** was in effect and the answer was not `y` (or standard input was empty or `/dev/null`). The source stays.

`mv: cannot combine --backup with --exchange, -n, or --update=none-fail`
: Choose one. **-n** and **--update=none** can never overwrite, so there is nothing to back up.

`mv: invalid argument 'bogus' for '--update'`
: Followed by the list all, none, none-fail, older.

`mv: --json-in needs a target directory: give it with -t`
: Records give sources only.

After an interrupted or failed cross-device move: the source is still there unless its copy had completed; a partial copy may exist at the destination. Compare with `diff -r`, delete the partial destination, and rerun.

# CAVEATS

A plain rename silently replaces an existing file at DEST unless **-i**, **-n**, **-u** or backup options are used. **-f** does not protect anything; it only turns off the question. Across file systems the move is not atomic and is not crash-safe. Hard links to a moved file on the same file system remain valid; a copy made across file systems is a new inode.

# DIFFERENCES FROM GNU

- When the destination cannot store a source's POSIX ACL, the failure is
  reported as GNU reports it, but the group and other permissions are narrowed
  so that nobody gains access. GNU 9.7 leaves the owning group with the ACL's
  mask.
- A move between file systems writes the destination tree by name in the
  directories it made, so replacing one with a symbolic link meanwhile does not
  redirect the copy (see cp(1)).

`--exchange` says why it failed where GNU 9.7 does not: `No such file or directory` for a missing name (GNU: `Unknown error -1`), and `one is inside the other` for a directory and its subdirectory (GNU: `Operation not supported`).

# OPTION REFERENCE

Every option as `mv --help` lists it, with its long names. Descriptions follow the built-in help.

--backup[=CONTROL]
: make a backup of each existing destination file

-b
: like --backup but does not accept an argument

--debug
: explain how a file is copied.  Implies -v

--exchange
: exchange source and destination

-f, --force
: do not prompt before overwriting

-i, --interactive
: prompt before overwrite

-n, --no-clobber
: do not overwrite an existing file

--no-copy
: do not copy if renaming fails

--strip-trailing-slashes
: remove any trailing slashes from each SOURCE argument

-S, --suffix=SUFFIX
: override the usual backup suffix

-t, --target-directory=DIRECTORY
: move all SOURCE arguments into DIRECTORY

-T, --no-target-directory
: treat DEST as a normal file

--update[=UPDATE]
: control which existing files are updated; UPDATE={all,none,none-fail,older(default)}

-u
: equivalent to --update[=older].  See below

-v, --verbose
: explain what is being done

-Z, --context
: set SELinux security context of destination file to default type


--help
: display this help and exit

--version
: output version information and exit

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/mv --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "mv invocation" (`info '(coreutils) mv invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/mv-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), mv, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/mv.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_mv.sh`).

See docs/compatibility/mv.md for details.

# LIMITATIONS

- `--exchange` needs Linux and a file system that supports it (renameat2).
- Messages are English; quoting follows the locale's codeset (‘ ’ and printable non-ASCII names in a UTF-8 locale).
- POSIX ACLs travel with the mode (`-p`, `-a`, `--preserve=mode`, and mv between file systems): the source's access ACL and a directory's default ACL are copied, as in GNU. If the destination cannot store them the copy is reported (`preserving permissions for ...`) and, unlike GNU 9.7, which leaves the ACL mask as the owning group's permission, the group and other bits are narrowed so that nobody gains access. Extended attributes (`user.*`, and `security.*` and `trusted.*` where the caller may set them) are copied by `-a`, `--preserve=xattr` and `mv` between file systems, on files and directories; a file system without them, or an attribute the caller may not set outside `user.*`, is skipped without a word, and any other failure is reported (`preserving extended attributes for ...`). SELinux contexts are not copied separately (`--preserve=context` fails as on a kernel without SELinux; `-Z` and `--context` are accepted and ignored). ACLs and extended attributes are handled on Linux only.


# SEE ALSO

cp(1), rm(1), ln(1), install(1), rename(2), docs/compatibility/mv.md, docs/architecture.md

# VERSION

This manual describes util-core 0.7.0.
