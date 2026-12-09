# NAME

numfmt - convert numbers from/to human-readable strings

# SYNOPSIS

    numfmt [OPTION]... [NUMBER]...
    numfmt --help | --version

# DESCRIPTION

Convert numbers from/to human-readable strings.

# OPTIONS

--unit-separator=SEP
: Written between number and unit, and accepted there on input.

--from=UNIT, --to=UNIT
: none, auto, si, iec, iec-i scaling.

--from-unit=N, --to-unit=N
: Unit sizes.

--round=METHOD
: up, down, from-zero, towards-zero, nearest.

--padding=N
: Pad (negative = left-align).

--format=FORMAT
: printf-style %f with flags, width, precision.

--field=FIELDS, -d, --delimiter=X
: Fields to convert.

--header[=N]
: Pass the first N lines through.

--suffix=SUFFIX
: Accept and add a suffix.

--invalid=MODE
: abort, fail, warn, ignore.

-z, --zero-terminated
: NUL line delimiter.

--debug
: Print warnings about invalid input.

--grouping
: Group digits as the locale does; no effect in the C locale.

--json
: Print one JSON object per converted number instead of the converted lines: `input` (the field as read), `output` (the field as the text form prints it, padding and `--format` text included) and `value` (the number in the unit it is printed in, before `--to` scaling and rounding; omitted when a double cannot hold it exactly). Header lines and fields that `--field` does not select are not written. A field that cannot be converted is handled as `--invalid` says: `abort` stops without an object for it, the others write an object whose `output` is the input unchanged and which has no `value`; the diagnostic and exit status are those of the text form. Not in GNU numfmt.

--help, --version
: Print help or version and exit.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | All numbers converted. |
| 1 | Usage error. |
| 2 | A conversion failed (default, or --invalid=fail). |


# ENVIRONMENT

none (locale variables are ignored; behaviour is that of the C locale)

# STANDARD STREAMS

Results go to standard output; diagnostics go to standard error prefixed with the command name.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/numfmt --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "numfmt invocation" (`info '(coreutils) numfmt invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/numfmt-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), numfmt, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/numfmt.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_numfmt.sh`).

See docs/compatibility/numfmt.md for details.

# LIMITATIONS

- Only the C locale is supported (no thousands grouping).
- `--help` omits the "GNU coreutils online help" footer.

# SEE ALSO

docs/compatibility/numfmt.md, docs/architecture.md

# VERSION

This manual describes util-core 0.5.0.

