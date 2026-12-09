# NAME

mkdir - make directories

# SYNOPSIS

    mkdir [-pvZ] [-m MODE] DIRECTORY...
    mkdir --help | --version

# OPTIONS

-m, --mode=MODE
: Set the mode of each created directory (chmod syntax, relative to a=rwx; the umask applies only to clauses without who). Does not affect parents made by -p. In a directory, set-ID bits the mode does not mention are kept as inherited (a numeric mode of fewer than five digits mentions only those it sets), so a set-group-ID parent keeps passing its group on; as in GNU, the umask shows in write bits a mode such as `g-s` leaves open. Parents made by -p keep an inherited set-group-ID bit.

-p, --parents
: Create missing parents (mode: umask-modified rwx plus u+wx); existing directories are not an error.

-v, --verbose
: Print `mkdir: created directory 'X'` on standard output for each directory created.

-Z, --context[=CTX]
: Accepted and ignored (no SELinux/SMACK support).

--help, --version
: Print help or version and exit.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU. A `path` containing U+FFFD with no `path_bytes` is refused.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Every directory was created (or already existed with -p). |
| 1 | Invalid usage or mode, or any directory could not be created. |


# ENVIRONMENT

none (the process umask is consulted)

# STANDARD STREAMS

Normal output goes to standard output; diagnostics go to standard error prefixed with the command name.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/mkdir --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "mkdir invocation" (`info '(coreutils) mkdir invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/mkdir-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), mkdir, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/mkdir.html. Behaviour was also checked by differential tests against the GNU binary (`sh test/test_mkdir.sh`). Where POSIX and GNU differ, the text below says which one we follow.

See docs/compatibility/mkdir.md for details.

# LIMITATIONS

- GNU 9.7 creates `-m +t` (also `o+t`, `a+t`) as 1755; we create 1777. The rule behind GNU's result was not determined, so it is not emulated.
- The umask is read with umask(2) on Linux; elsewhere 022 is assumed.
- -Z / --context are ignored.
- Windows: mode bits are not meaningful; untested.

# SEE ALSO

docs/compatibility/mkdir.md, docs/architecture.md

# VERSION

This manual describes util-core 0.5.0.

