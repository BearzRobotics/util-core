# NAME

stat - display file or file system status

# SYNOPSIS

    stat [OPTION]... FILE...
    stat --help | --version

# DESCRIPTION

Display file or file system status.

# OPTIONS

-L, --dereference
: Follow symbolic links.

-f, --file-system
: Show file system status.

-c, --format=FORMAT / --printf=FORMAT
: Custom format (--printf interprets backslash escapes and prints no trailing newline).

-t, --terse
: Terse form.

--cached=MODE
: Accepted (statx sync flags are not passed on).

--help, --version
: Print help or version and exit.

--json
: Print one JSON object per operand, one per line (file-system fields with `-f`). `path` is the operand (null for `-`); a name that is not valid UTF-8 comes with `name_bytes` and `path_bytes`, its bytes in hexadecimal. Cannot be combined with `-c`, `--printf` or `-t`. Not in GNU stat.

--json-in
: Take the files from JSON records on standard input, one array or one object per line, as `ls --json` and `find -json` write them: each file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands. Nothing is read as JSON without this option. Not in GNU stat.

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

Reference: GNU coreutils 9.7 (`/usr/bin/stat --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "stat invocation" (`info '(coreutils) stat invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/stat-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), stat, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/stat.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_stat.sh`).

See docs/compatibility/stat.md for details.

# LIMITATIONS

- User and group names come from `/etc/passwd` and `/etc/group`, then from the name service cache daemon (nscd, nsncd or unscd) if one is running; no NSS module is loaded. GNU asks the C library, which knows more sources. With no such daemon, for accounts that exist only in LDAP, SSSD, systemd-homed or as systemd dynamic users, `%U` and `%G` print `UNKNOWN`, and the JSON `user` and `group` fields are null.
- `%C` reads the `security.selinux` attribute; without it GNU's `failed to get security context` diagnostic is reproduced.
- `%m` walks up the directory tree looking for a device change; bind mounts are not resolved through the mount table.
- With `-L`, `%m` of a link to a file is the mount point of the target. GNU 9.7 gives the mount point of the directory holding the link.
- `--help` omits the "GNU coreutils online help" footer.

# SEE ALSO

docs/compatibility/stat.md, docs/architecture.md

# VERSION

This manual describes util-core 0.4.0.

