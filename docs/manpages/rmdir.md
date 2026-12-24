# NAME

rmdir - remove empty directories

# SYNOPSIS

    rmdir [OPTION]... DIRECTORY...
    rmdir --json-in [OPTION]... < records
    rmdir --help | --version

# DESCRIPTION

**rmdir** deletes each named directory, but only if it is empty. It is the safe counterpart of `rm -r`: it can never delete files, so a directory that still holds anything (including hidden files) is refused with "Directory not empty" and left alone. It does not remove files, symbolic links to directories (`rmdir link` fails with "Not a directory"), or the current directory.

With **-p** the command also removes the parent chain, so `rmdir -p a/b/c` is `rmdir a/b/c a/b a`, stopping at the first one that cannot be removed. All operands are processed even after a failure.

# CONVENTIONS

DIRECTORY operands are paths; **--** ends options. Trailing slashes are accepted (`rmdir d/`).

# OPTIONS

-p, --parents
: Remove DIRECTORY, then its parent, then the parent's parent, and so on, up to the first component without a slash (a relative path ends at its first component; an absolute path never removes `/`). The chain stops at the first failure, which is reported as `failed to remove directory 'PARENT': ...` and makes the status 1. Typical use: undo `mkdir -p`. A trailing slash on the operand is kept in messages (`x/y/` is reported as written).

-v, --verbose
: Before each removal attempt print `rmdir: removing directory, 'PATH'` on standard output (also for the attempts that then fail, and for each parent with **-p**). The prefix `rmdir: ` is part of the message. Failures still go to standard error.

--ignore-fail-on-non-empty
: Do not report, and do not count as a failure, a directory that cannot be removed because it is not empty (including one that has entries and is refused for another reason, such as a read-only parent). With **-p** the walk up still stops there, silently, with status 0. Other errors (permission denied, missing) are still errors.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU. A `path` containing U+FFFD with no `path_bytes` is refused.

--help, --version
: Print help or version on standard output and exit 0.

# OPERANDS AND SPECIAL VALUES

At least one operand (`rmdir: missing operand`). `.` and names ending in `.` (`a/.`) are refused by **rmdir** itself with `failed to remove '.': Invalid argument`, since the kernel would refuse it anyway. `..` fails with the system's message. `-` is a plain file name.

# INPUT, OUTPUT AND STREAMS

Standard output holds the **-v** lines only; diagnostics go to standard error (`rmdir: failed to remove 'a': Directory not empty`). Standard input is read only with **--json-in**.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Every directory was removed (or skipped under **--ignore-fail-on-non-empty**). |
| 1 | Any operand could not be removed (not found, not empty, not a directory, permission), a bad option, or no operand. |

# ENVIRONMENT

None. Locale variables are ignored.

# FILES

Removing a directory needs write and search permission on its **parent** directory; the directory itself need not be writable. A mount point fails with "Device or resource busy".

# EXAMPLES

Remove an empty directory, showing the action:

    $ rmdir -v e
    rmdir: removing directory, 'e'

Undo `mkdir -p`: remove the whole chain of empty directories:

    $ rmdir -pv a/b/c
    rmdir: removing directory, 'a/b/c'
    rmdir: removing directory, 'a/b'
    rmdir: removing directory, 'a'

The chain stops when a parent has other content (and the status is 1):

    $ rmdir -p a/b/c       # a also holds a file
    rmdir: failed to remove directory 'a': Directory not empty

Clean up what can be cleaned, ignoring directories that are in use:

    rmdir --ignore-fail-on-non-empty build/* ; echo $?

Remove directories listed in JSON records:

    ls --json -d a b | rmdir --json-in

# TROUBLESHOOTING

`rmdir: missing operand`
: Name a directory.

`rmdir: failed to remove 'nope': No such file or directory`
: Not there; check spelling and `pwd`.

`rmdir: failed to remove 'a': Directory not empty`
: Contents remain. List them with `ls -A a`. Remove them, or use `rm -r a` if you are sure. A directory holding only hidden files also counts as non-empty.

`rmdir: failed to remove 'f': Not a directory`
: The operand is a file or a symbolic link (also `lnk/`). Use `rm` or `unlink`.

`rmdir: failed to remove 'd': Permission denied`
: No write permission on the parent: `ls -ld .`, `chmod u+w .`. In a sticky directory you must own it.

`rmdir: failed to remove 'd': Device or resource busy`
: A mount point or another process's current directory on some systems. Unmount, or leave the directory first.

`rmdir: failed to remove '.': Invalid argument`
: Current directory cannot be removed this way. Move out and name it by path.

`rmdir: failed to remove directory 'a': Directory not empty` after `-p`
: The parents chain stopped (status 1); the directories deeper than the failure are already gone.

# CAVEATS

Partial progress is possible: with several operands or with **-p**, earlier removals are not undone when a later one fails.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/rmdir --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "rmdir invocation" (`info '(coreutils) rmdir invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/rmdir-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), rmdir, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/rmdir.html. Behaviour was also checked by differential tests against the GNU binary (`sh test/test_rmdir.sh`). Where POSIX and GNU differ, the text below says which one we follow.

See docs/compatibility/rmdir.md for details.

# LIMITATIONS

- `rmdir .` is refused by our code before calling the OS (the standard library treats EINVAL from rmdir as a programmer bug and panics); the message matches GNU's.
- `--help` text is shorter than GNU's; ASCII quotes in diagnostics.


# SEE ALSO

mkdir(1), rm(1), unlink(1), rmdir(2), docs/compatibility/rmdir.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.3.
