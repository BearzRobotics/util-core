# NAME

mv - move (rename) files

# SYNOPSIS

    mv [OPTION]... [-T] SOURCE DEST
    mv [OPTION]... SOURCE... DIRECTORY
    mv [OPTION]... -t DIRECTORY SOURCE...
    mv --help | --version

# DESCRIPTION

Move (rename) files.

# OPTIONS

-b, --backup[=CONTROL], -S, --suffix
: Backups.

-f, -i, -n, -u, --update[=WHEN]
: Overwrite policy.

-t, -T, --strip-trailing-slashes, -v, --debug
: Destination handling and verbosity.

--no-copy
: Fail instead of copying across file systems.

--help, --version
: Print help or version and exit.

# DIFFERENCES FROM GNU

- When the destination cannot store a source's POSIX ACL, the failure is
  reported as GNU reports it, but the group and other permissions are narrowed
  so that nobody gains access. GNU 9.7 leaves the owning group with the ACL's
  mask.
- A move between file systems writes the destination tree by name in the
  directories it made, so replacing one with a symbolic link meanwhile does not
  redirect the copy (see cp(1)).

`--exchange` says why it failed where GNU 9.7 does not: `No such file or directory` for a missing name (GNU: `Unknown error -1`), and `one is inside the other` for a directory and its subdirectory (GNU: `Operation not supported`).

--json-in
: Take the files from JSON records on standard input, one array or one object per line, as `ls --json` and `find -json` write them: each file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands. Nothing is read as JSON without this option. Not in GNU mv. A `path` containing U+FFFD with no `path_bytes` is refused. The destination directory must be given with `-t`.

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

--json-in
: take the files from JSON on standard input (not in GNU)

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

none (locale variables are ignored; behaviour is that of the C locale)

# STANDARD STREAMS

Results go to standard output; diagnostics go to standard error prefixed with the command name.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/mv --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "mv invocation" (`info '(coreutils) mv invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/mv-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), mv, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/mv.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_mv.sh`).

See docs/compatibility/mv.md for details.

# LIMITATIONS

- `--exchange` needs Linux and a file system that supports it (renameat2).
- Only the C locale: names, quotes and messages are the English/ASCII ones.
- POSIX ACLs travel with the mode (`-p`, `-a`, `--preserve=mode`, and mv between file systems): the source's access ACL and a directory's default ACL are copied, as in GNU. If the destination cannot store them the copy is reported (`preserving permissions for ...`) and, unlike GNU 9.7, which leaves the ACL mask as the owning group's permission, the group and other bits are narrowed so that nobody gains access. Extended attributes (`user.*`, and `security.*` and `trusted.*` where the caller may set them) are copied by `-a`, `--preserve=xattr` and `mv` between file systems, on files and directories; a file system without them, or an attribute the caller may not set outside `user.*`, is skipped without a word, and any other failure is reported (`preserving extended attributes for ...`). SELinux contexts are not copied separately (`--preserve=context` fails as on a kernel without SELinux; `-Z` and `--context` are accepted and ignored). ACLs and extended attributes are handled on Linux only.

# SEE ALSO

docs/compatibility/mv.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.0.

