# NAME

tac - concatenate and print files in reverse

# SYNOPSIS

    tac [-br] [-s SEPARATOR] [FILE]...
    tac --help | --version

# OPTIONS

-b, --before
: The separator is attached to the beginning of the record that follows it.

-s, --separator=STRING
: Use STRING as the record separator (default newline). An empty string means NUL.

-r, --regex
: Interpret the separator as a regular expression, in the Emacs-style syntax GNU tac uses: `+` and `?` are operators, `\(` `\)` group, `\|` alternates, and `^` and `$` match at line boundaries. As in GNU the text is searched from the end, so `[0-9]+` finds each digit of `12` separately. The separator may not be empty.

--help, --version
: Print help or version and exit.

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

Reference: GNU coreutils 9.7 (`/usr/bin/tac --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "tac invocation" (`info '(coreutils) tac invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/tac-invocation.html). POSIX does not specify `tac`. Behaviour was also checked by differential tests against the GNU binary (`sh test/test_tac.sh`).

See docs/compatibility/tac.md for details.

# LIMITATIONS

- With `-r` every input is read whole into memory. GNU reads in pieces.
- With `-r`, an alternation takes its longest branch only up to 512 bytes past the first one that matches.
- A named regular file is read backwards in 64 KiB windows (memory stays proportional to the window and the longest record). Standard input, pipes and size-0 pseudo files are read fully into memory; GNU spools those to a temporary file.
- Error text for unreadable files follows GNU (`failed to open 'X' for reading`) but read errors mid-file are reported more generically.

# SEE ALSO

docs/compatibility/tac.md, docs/architecture.md

# VERSION

This manual describes util-core 0.4.0.

