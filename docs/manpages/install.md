# NAME

install - copy files and set attributes

# SYNOPSIS

    install [OPTION]... [-T] SOURCE DEST
    install [OPTION]... SOURCE... DIRECTORY
    install [OPTION]... -t DIRECTORY SOURCE...
    install [OPTION]... -d DIRECTORY...
    install --help | --version

# DESCRIPTION

Copy files and set attributes.

# OPTIONS

-b, --backup[=CONTROL], -S
: Backups.

-c
: Ignored.

-C, --compare
: Do not modify a destination that already matches.

-d, --directory, -D
: Create directories (with all parents).

-g, -o, -m
: Group, owner and mode.

-p, -s, --strip-program=PROGRAM
: Preserve timestamps; strip the installed file.

-t, -T, -v, --debug
: Destination handling and verbosity.

--help, --version
: Print help or version and exit.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. The names are the sources: give the destination with `-t DIRECTORY`. Nothing is read as JSON without this option. Not in GNU. A `path` containing U+FFFD with no `path_bytes` is refused.

# DIFFERENCES FROM GNU

- A symbolic link put in place of an installed file or a created directory
  before install sets its mode, owner or times is not followed.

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

Reference: GNU coreutils 9.7 (`/usr/bin/install --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "install invocation" (`info '(coreutils) install invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/install-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), install, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/install.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_install.sh`).

See docs/compatibility/install.md for details.

# LIMITATIONS

- Only the C locale; SELinux options are accepted and ignored.
- `-o`/`-g` can only name the caller's own ids unless run as root.

# SEE ALSO

docs/compatibility/install.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.0.

