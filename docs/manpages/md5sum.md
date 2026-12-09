# NAME

md5sum - compute and check MD5 message digests

# SYNOPSIS

    md5sum [-bctzw] [--tag] [--quiet|--status|--strict|--ignore-missing] [FILE]...
    md5sum --help | --version

# DESCRIPTION

Compute and check MD5 message digests.

# OPTIONS

-b, --binary
: Mark each input as binary in the output (` *`); the digest is unaffected.

-t, --text
: Text mode (default; ` ` flag).

-c, --check
: Read checksums from the FILEs and verify the files they name (untagged, tagged, and BSD-reversed lines; backslash-escaped names).

--tag
: BSD-style output `TAG (NAME) = DIGEST`; implies binary mode.

-z, --zero
: End lines with NUL and do not escape file names.

--ignore-missing, --quiet, --status, --strict, -w/--warn
: Check-mode controls, as GNU.

--help, --version
: Print help or version and exit.

--json
: Print one JSON object per input: file, path (null for standard input; `path_bytes` when not valid UTF-8), algorithm, digest or checksum, size. Cannot be combined with the check options. Not in GNU md5sum.

--json-in
: Take the files from JSON records on standard input, one array or one object per line, as `ls --json` and `find -json` write them: each file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands. Nothing is read as JSON without this option. Not in GNU md5sum. It cannot be combined with `--check`.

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

Reference: GNU coreutils 9.7 (`/usr/bin/md5sum --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "md5sum invocation" (`info '(coreutils) md5sum invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/md5sum-invocation.html). POSIX does not specify this utility. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_md5sum.sh`).

See docs/compatibility/md5sum.md for details.

# LIMITATIONS

- `--version` prints `NAME (util-core) 0.1.0`; `--help` is shorter than GNU's and names the tool as invoked.
- Digest hex is compared case-insensitively; GNU also accepts upper-case hex.

# SEE ALSO

docs/compatibility/md5sum.md, docs/architecture.md

# VERSION

This manual describes util-core 0.4.1.

