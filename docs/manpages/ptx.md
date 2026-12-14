# NAME

ptx - produce a permuted index of file contents

# SYNOPSIS

    ptx [OPTION]... [INPUT]...
    ptx --help | --version

# DESCRIPTION

Produce a permuted index of file contents.

# OPTIONS

-A, -R, -r
: Auto, right-side or input references.

-w, -g, -F, -M, -O, -T, -G, -f
: Width, gap, truncation flag, macro name, roff, TeX, traditional, ignore case.

-i, -o, -b
: Ignore, only and break files.

-S, -W
: End-of-sentence and word regular expressions.

--help, --version
: Print help or version and exit.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

# OPTION REFERENCE

Every option as `ptx --help` lists it, with its long names. Descriptions follow the built-in help.

-A, --auto-reference
: output automatically generated references

-G, --traditional
: behave more like System V 'ptx'

-F, --flag-truncation=STRING
: use STRING for flagging line truncations. The default is '/'

-M, --macro-name=STRING
: macro name to use instead of 'xx'

-O, --format=roff
: generate output as roff directives

-R, --right-side-refs
: put references at right, not counted in -w

-S, --sentence-regexp=REGEXP
: for end of lines or end of sentences

-T, --format=tex
: generate output as TeX directives

-W, --word-regexp=REGEXP
: use REGEXP to match each keyword

-b, --break-file=FILE
: word break characters in this FILE

-f, --ignore-case
: fold lower case to upper case for sorting

-g, --gap-size=NUMBER
: gap size in columns between output fields

-i, --ignore-file=FILE
: read ignore word list from FILE

-o, --only-file=FILE
: read only word list from this FILE

-r, --references
: first field of each line is a reference

-t, --typeset-mode
: - not implemented -

-w, --width=NUMBER
: output width in columns, reference excluded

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

Reference: GNU coreutils 9.7 (`/usr/bin/ptx --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "ptx invocation" (`info '(coreutils) ptx invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/ptx-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), ptx, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/ptx.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_ptx.sh`).

See docs/compatibility/ptx.md for details.

# LIMITATIONS

- `-S`/`-W` expressions are translated from GNU's Emacs-style syntax to extended syntax and use the project's regex engine; POSIX character classes such as `[[:alpha:]]` behave differently from glibc in this syntax and are not tested.
- With `-W` patterns that can match the empty string GNU loops forever; so do we.
- `--help` omits the "GNU coreutils online help" footer.

# SEE ALSO

docs/compatibility/ptx.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.0.

