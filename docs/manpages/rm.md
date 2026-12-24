# NAME

rm - remove (unlink, delete) files or directories

# SYNOPSIS

    rm [OPTION]... [FILE]...
    rm --json-in [OPTION]... < records
    rm --help | --version

# DESCRIPTION

**rm** removes each FILE named on the command line. It deletes directory entries: a file's data is released only when its last hard link is gone and no process holds it open. **There is no trash and no undo.** Without options **rm** removes only non-directories (regular files, symbolic links, FIFOs, sockets, device nodes); a directory needs **-d** (empty directory) or **-r** (directory and everything below it).

A symbolic link is removed, never followed: `rm -r link-to-dir` deletes the link and leaves the target alone. Recursive removal is done relative to open directory descriptors, so renaming or replacing directories in the tree while **rm** runs cannot make it wander outside the tree, and path length (PATH_MAX) does not limit depth. Entries are removed in the order the directory lists them, children before the directory itself.

Failures do not stop the run. Every operand is attempted, each failure is reported on standard error, and the exit status is 1 if any failed. A directory that still holds something that could not be removed is left in place.

# CONVENTIONS

FILE operands are paths. **--** ends option processing, so `rm -- -x` removes a file called `-x`; `rm ./-x` works too. Operands are bytes; names need not be valid UTF-8. Names in messages are quoted in the GNU style (`'name'`, shell-quoted when they contain unusual characters).

# OPTIONS

-f, --force
: Ignore nonexistent files and arguments, never prompt. Also selects the "never ask" mode, so it cancels an earlier **-i** or **-I**. The last of **-f**, **-i**, **-I**, **--interactive** on the command line wins. With **-f** and no operands **rm** exits 0 silently (without it: "missing operand", status 1). **-f** does not hide other errors: permission denied, "Is a directory" and "Directory not empty" are still reported and still give status 1.

-i
: Prompt before every removal (same as **--interactive=always**). With **-r** the question "descend into directory" is asked before entering each directory that has something in it, then a removal question for every entry and for the emptied directory. An empty directory gets the one removal question.

-I
: Prompt once, and only when there are more than three operands or **-r** is given: `rm: remove 5 arguments recursively?` ("argument" is singular for one operand; "recursively" appears only with **-r**). A "no" ends the run with status 0 and nothing removed. After that, only write-protected files and directories are asked about, as without any option. Less intrusive than **-i**.

--interactive[=WHEN]
: **never** (also **no**, **none**) = no prompts; **once** = **-I**; **always** (also **yes**) = **-i**. Without WHEN it means **always**. Unambiguous prefixes (`--interactive=o`) are accepted. Anything else fails with "invalid argument ... for '--interactive'" (an empty WHEN: "ambiguous argument") and lists the valid words. Any form of **--interactive** cancels an earlier **-f** (but a later **-f** cancels it).

-r, -R, --recursive
: Remove directories and their contents recursively. Symbolic links are removed, not entered. Refuses `.` and `..` as the last component of an operand and refuses `/` (see **--preserve-root**).

-d, --dir
: Remove empty directories (like rmdir(1)). Without **-r**, a directory that is not empty fails with "Directory not empty". Combined with **-r**, **-r** governs.

-v, --verbose
: Print `removed 'path'` or `removed directory 'path'` on standard output for each successful removal, in removal order (contents before their directory). Prompts and errors still go to standard error.

--one-file-system
: With **-r**, do not cross onto another file system: a directory whose device differs from that of its command-line operand is skipped with "skipping 'path', since it's on a different device"; the parent is then kept and the status is 1.

--preserve-root[=all], --no-preserve-root
: Refuse to operate recursively on `/` (default). As in GNU, `/` is recognised by device and inode, so a bind mount of it, or a link to it with a trailing slash, is refused too, with or without /proc; if `/` cannot be examined nothing is removed ("failed to get attributes of '/'"). **--no-preserve-root** must be written in full (an abbreviation fails with "you may not abbreviate the --no-preserve-root option"). `=all` also refuses (with **-r** or **-d**) a directory operand that is on another device than its parent: "skipping 'path', since it's on a different device" and "and --preserve-root=all is in effect". Any other value fails with "unrecognized --preserve-root argument". The failsafe only applies with **-r**.

--json-in
: Take the files from JSON records on standard input, one array or one object per line, as `ls --json` and `find -json` write them: each file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands. Nothing is read as JSON without this option. Not in GNU rm. A `path` containing U+FFFD with no `path_bytes` is refused. Questions (`-i`, `-I`) find standard input used up and are answered no. A directory listed before its contents needs `-r`, and `-f` to be quiet about what is then gone.

--help, --version
: Print help or version on standard output and exit 0.

# OPERANDS AND SPECIAL VALUES

A single `-` is an ordinary file name, not standard input. There is no glob expansion: the shell does it. Operands are processed in order; naming the same file twice gives one success and one "No such file or directory". An unknown option that is also the name of an existing file gets a hint (see TROUBLESHOOTING).

# DECISION ORDER FOR ONE OPERAND

    lstat(path) fails?
      |-- -f and ENOENT or ENOTDIR (`rm -f file/`) ... ignore silently
      `-- otherwise ............ "cannot remove ...: reason", status 1
    is a directory?
      |-- no -r, no -d ......... "Is a directory"
      |-- -d without -r ........ not empty: "Directory not empty", no question;
      |                          else ask if due, then rmdir
      `-- -r ................... refuse . .. /, --one-file-system check;
                                 not empty: ask "descend into ...?" if due
                                 (a "no" keeps it and everything above it);
                                 empty it; ask "remove directory?" if due; rmdir
    not a directory:
      |-- -i ................... always ask "remove ...?"
      |-- no -f, stdin is a terminal, file not writable, not a symlink
      |                          ask "remove write-protected ...?"
      `-- otherwise ............ no question
    unlink(); on failure report errno, status 1

A question about a directory is "due" with **-i**, and also when standard
input is a terminal, **-f** was not given and the directory is not writable
(the question then says "write-protected"). A directory that cannot be read is
removed if it is empty, without a question; when a question would be due,
**rm -r** instead reports "Permission denied" and leaves it, **rm -rd** asks
"remove ...?" first, and **rm -d** asks "attempt removal of inaccessible
directory?".

# INPUT, OUTPUT AND STREAMS

Standard output carries only **-v** lines. All prompts, errors and warnings go to standard error. A prompt is `rm: ` followed by the question, with no newline; the answer is read from standard input, and only the first character of the line counts: `y` or `Y` means yes; anything else, an empty line or end of input means no. When standard input is exhausted (for example `echo y | rm -ri dir`) later questions are answered no. By default (no **-f**, **-i** or **-I**) **rm** asks only about write-protected files and only when standard input is a terminal, so scripts and pipelines never block.

Write-protection is judged with access(2) for the current user, not by mode bits alone, and does not apply to symbolic links. Removing a file needs write and search permission on the containing directory, not on the file; the "write-protected" question is a courtesy that **-f** suppresses.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Everything requested was removed, or nothing was requested (**-f** with no operands, **-I** answered no, **--json-in** with no records). A declined **-i** question is not an error. |
| 1 | An operand could not be removed, a refused operand (`.`, `/`), a bad option or a missing operand. |

A directory kept because something in it could not be removed usually gets no message of its own. A directory in which a file was declined is still offered for removal (or removed) and reports "Directory not empty", status 1; one that was declined before rm went into it is left silently, as are the directories above it.

# ENVIRONMENT

None. Locale variables are ignored; messages are always the English (C locale) ones.

# FILES

Reads `/` for the preserve-root check, and standard input for answers or **--json-in** records.

# EXAMPLES

Remove files, ignoring ones that are already gone:

    rm -f build.log stale.tmp

Remove a directory tree and show what happens (contents are listed before the directory):

    $ rm -rv d
    removed directory 'd/sub'
    removed 'd/g'
    removed directory 'd'

Remove an empty directory only:

    rm -d empty-dir

Remove a file whose name starts with a dash:

    rm -- -x
    rm ./-x

Ask once for many files (prompts only if there are more than three operands):

    rm -I *.o

Ask about each file, answering from a script (each line answers one question):

    printf 'y\ny\n' | rm -i a b

Remove what ls lists as JSON records, safe with spaces and newlines in names:

    ls --json *.bak | rm --json-in -v

Stay on one file system when cleaning a mount point's cache:

    rm -r --one-file-system /mnt/data/cache

# TROUBLESHOOTING

`rm: missing operand` and `Try 'rm --help' for more information.` (status 1)
: No FILE was given. Add one, or use **-f** if an empty operand list is expected.

`rm: cannot remove 'nope': No such file or directory`
: The path does not exist (typo, wrong directory, already removed). Check with `ls -ld nope`. Use **-f** when absence is fine.

`rm: cannot remove 'd': Is a directory`
: Directories need **-r** (or **-d** if empty).

`rm: cannot remove 'd': Directory not empty`
: With **-d** the directory still has entries. Use **-r**, or look with `ls -A d`.

`rm: cannot remove 'x': Permission denied`
: You lack write and search permission on the containing directory (not on the file). Check `ls -ld .`; fix with `chmod u+w DIR`. In a sticky directory such as /tmp you must also own the file or the directory.

`rm: cannot remove 'x': Operation not permitted`
: Immutable or append-only attribute (see `lsattr`; `chattr -i` as root), or a sticky-bit directory owned by someone else.

`rm: cannot remove 'x': Read-only file system`, `Device or resource busy`
: The file system is mounted read-only, or the path is a mount point; remount or unmount first.

`rm: invalid option -- 'x'` followed by `Try 'rm ./-x' to remove the file '-x'.`
: The operand looks like an option but a file of that name exists. Use `rm -- -x`.

`rm: invalid argument 'foo' for '--interactive'`
: Use never, once or always.

`rm: refusing to remove '.' or '..' directory: skipping 'x/.'`
: With **-r**, an operand ending in `.` or `..` is never removed. Name the directory by its path from outside it.

`rm: it is dangerous to operate recursively on '/'` then `rm: use --no-preserve-root to override this failsafe`
: The operand is `/`, or another name for it (then the text adds "(same as '/')"). If you truly intend it, only **--no-preserve-root** disables the check.

`rm: skipping 'd/mnt', since it's on a different device`
: **--one-file-system** declined to cross a mount; the parent is kept, status 1.

A directory you cannot read: **rm** first tries to remove it as if empty (not when it would have asked about it); if that fails you get `cannot remove 'dir': Permission denied` and the contents stay. Run `chmod u+rx dir` and retry.

Nothing was removed and no message appeared: an answer to a prompt was not `y`, or **--json-in** read no records.

# CAVEATS

Deletion is permanent. Hard-linked data survives under its other names. Unlinking does not erase blocks; to make data hard to recover use shred(1) first (and note that on journaling or copy-on-write file systems even that cannot be guaranteed). Be careful with shell variables in recursive commands: if the variable is empty a path such as `$DIR/` collapses to `/`. **--preserve-root** protects only `/` itself, not your home directory or `/usr`.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/rm --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "rm invocation" (`info '(coreutils) rm invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/rm-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), rm, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/rm.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_rm.sh`).

See docs/compatibility/rm.md for details.

# LIMITATIONS

- Names are quoted as in the C locale: in a UTF-8 locale a non-ASCII name is shown escaped, where GNU shows it as it is.
- **---presume-input-tty** (GNU's hidden option, for tests) is accepted: it makes rm behave as if standard input were a terminal.


# SEE ALSO

rmdir(1), unlink(1), shred(1), find(1), ls(1), mv(1), docs/compatibility/rm.md, docs/architecture.md

# VERSION

This manual describes util-core 0.7.0.
