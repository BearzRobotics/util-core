# NAME

expand - convert tabs to spaces

# SYNOPSIS

    expand [-i] [-t TABLIST] [FILE]...
    expand --help | --version

# OPTIONS

-i, --initial
: Convert only tabs before the first non-blank of each line.

-t, --tabs=N | LIST
: Tab stops every N columns (default 8), or a comma/blank separated list. The last item may be prefixed `/` (then every N columns) or `+` (then every N columns after the last stop); GNU extensions, see src/tabs.zig.

--help, --version
: Print help or version and exit.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | All files processed. |
| 1 | A file could not be read, or invalid usage. |


# ENVIRONMENT

none

# STANDARD STREAMS

Normal output goes to standard output; diagnostics go to standard error prefixed with the command name.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/expand --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-06: the GNU manual node "expand invocation" (`info '(coreutils) expand invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/expand-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), expand, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/expand.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_expand.sh`).

See docs/compatibility/expand.md for details.

# LIMITATIONS

- Columns count bytes (C locale); multibyte and wide characters are not measured.
- `--help` text is GNU's, ASCII quotes in diagnostics.

# SEE ALSO

docs/compatibility/expand.md, docs/architecture.md

# VERSION

This manual describes util-core 0.5.0.

