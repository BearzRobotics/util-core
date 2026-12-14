# NAME

ln - make links between files

# SYNOPSIS

    ln [OPTION]... [-T] TARGET LINK_NAME | TARGET | TARGET... DIRECTORY | -t DIRECTORY TARGET...
    ln --help | --version

# DESCRIPTION

Make links between files.

# OPTIONS

-s, --symbolic
: Symbolic links.

-f, --force
: Replace existing destinations.

-i, --interactive
: Prompt (reads y/n from standard input).

-b, --backup[=CONTROL]
: Back up replaced files (`none`, `simple`, `numbered`, `existing` and their aliases); `-S SUFFIX` (which also turns backups on) and `SIMPLE_BACKUP_SUFFIX` set the simple suffix; one that is empty or contains `/` means `~`. Backups are named as by cp, mv and install: `existing` is numbered when any numbered backup exists, and `numbered` takes the highest number plus one.

-L, -P
: Hard links follow / do not follow symbolic-link sources.

-n, --no-dereference
: Treat a symlink-to-directory destination as a file.

-r, --relative
: With -s, make the link relative to its own directory.

-t DIR, -T
: Target directory / treat the destination as a normal file.

-v, --verbose
: Print each link as GNU does (`'dest' => 'src'`, `->` for symbolic ones, `'backup~' ~ 'dest' => 'src'` with backups).

-d, -F
: Ignored.

--help, --version
: Print help or version and exit.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. The names are the sources: give the destination with `-t DIRECTORY`. Nothing is read as JSON without this option. Not in GNU. A `path` containing U+FFFD with no `path_bytes` is refused.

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

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | An error occurred (or, for check-style modes, a check failed). |


# ENVIRONMENT

`VERSION_CONTROL` chooses the backup type when `--backup` gives none; `SIMPLE_BACKUP_SUFFIX` sets the simple backup suffix. Locale variables are ignored; behaviour is that of the C locale.

# STANDARD STREAMS

Results go to standard output; diagnostics go to standard error prefixed with the command name.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/ln --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "ln invocation" (`info '(coreutils) ln invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/ln-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), ln, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/ln.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_ln.sh`).

See docs/compatibility/ln.md for details.

# DIFFERENCES FROM GNU

- With -i and no backup, a destination that holds the source's data is refused ("'SRC' and 'DEST' are the same file", status 1), as it is with -f. GNU 9.7 asks and then destroys the data.
- For a hard link (without -L and without a backup), a TARGET that is a symbolic link leading to LINK_NAME is refused the same way when LINK_NAME is the file's only name (`ln -f link file`). GNU 9.7 replaces the file by a link that points at itself, losing the data.

# LIMITATIONS

- `--help` is shorter than GNU's.

# SEE ALSO

docs/compatibility/ln.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.1.

