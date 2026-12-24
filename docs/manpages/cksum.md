# NAME

cksum - print or verify file checksums, CRCs and message digests (CRC-32, BSD sum, System V sum, MD5, SHA-1, SHA-2, BLAKE2b, SM3)

# SYNOPSIS

    cksum [-a ALGORITHM] [-l BITS] [--tag|--untagged] [--base64] [--raw] [-bz] [FILE]...
    cksum -c [-a ALGORITHM] [--ignore-missing] [--quiet] [--status] [--strict] [-w] [FILE]...
    cksum --json [-a ALGORITHM] [-l BITS] [FILE]...
    cksum --json-in [-a ALGORITHM] [-l BITS]
    cksum --help | --version

# DESCRIPTION

cksum computes a checksum of each FILE, or of standard input, using the algorithm selected with **-a**. The default is the POSIX CRC, which prints a 32-bit number and the byte count; the other legacy algorithms (`crc32b`, `bsd`, `sysv`) print a number and a size or block count, and the digest algorithms (`md5`, `sha1`, `sha224`, `sha256`, `sha384`, `sha512`, `blake2b`, `sm3`) print a hexadecimal (or base64) message digest. It is the one tool that covers all the sums in this group: it can replace sum(1), md5sum(1), sha1sum(1) through sha512sum(1) and b2sum(1).

Use it to detect accidental corruption, to compare two files, or to produce and verify checksum lists. CRCs and the BSD/System V sums are not cryptographic: anyone can build a different file with the same value. Use `sha256` or `blake2b` where an adversary matters.

With **-c** cksum reads lists of digests and verifies the files they name.

# CONVENTIONS

FILE of **-**, or no FILE, is standard input. **--** ends option processing. Long options may be abbreviated to a unique prefix. For the pairs **--tag/--untagged** and **-b/-t** the last one given wins. Numbers printed by the legacy algorithms are decimal.

# OPTIONS

-a, --algorithm=TYPE
: Select the algorithm. Accepted values (exact, lower case): `crc` (default; POSIX cksum CRC, includes the length in the calculation), `crc32b` (the CRC-32 used by zlib, gzip, PNG; plain, no length mixing), `sysv` (System V `sum -s`, 512-byte blocks), `bsd` (BSD `sum -r`, 1024-byte blocks), `md5`, `sha1`, `sha224`, `sha256`, `sha384`, `sha512`, `blake2b`, `sm3`. Anything else is an error listing the valid names. With **-c** it selects the algorithm for untagged lines (see below) and `bsd`, `sysv`, `crc`, `crc32b` are rejected.

--tag
: Tagged output, `ALGORITHM (NAME) = DIGEST` (for example `SHA256 (a.txt) = ...`). This is the default for digest algorithms. It has no effect on `crc`, `crc32b`, `bsd`, `sysv`, which always print the legacy form. Overrides an earlier **--untagged**.

--untagged
: Reversed, untagged format for digests, `DIGEST  NAME` (two spaces) or `DIGEST *NAME` with **-b**; the same shape md5sum(1) prints, so the output works with `sha256sum -c`. Overrides an earlier **--tag**.

-b, --binary / -t, --text
: Choose the marker in untagged output: `-b` writes `*` before the name, `-t` (default) a space. They do not change any digest. **-t** is only accepted together with **--untagged** (or **-c**) and otherwise fails with `--text mode is only supported with --untagged`. **--tag** with **-t** fails as in md5sum(1).

--base64
: Print digests in base64 (standard alphabet, with `=` padding) instead of hexadecimal. Only for digest algorithms. In check mode, base64 digests in the list are recognised automatically.

--raw
: Write only the raw bytes of the checksum, with no name, no tag and no newline: the digest bytes for digest algorithms, a 4-byte big-endian number for `crc`/`crc32b`, a 2-byte big-endian number for `bsd`/`sysv`. Only one input is allowed (`the --raw option is not supported with multiple files`). Takes precedence over **--base64**; cannot be combined with **--check** or **--json**.

-l, --length=BITS
: Digest length for `blake2b`: a multiple of 8; 0 or more than 512 means 512. Accepted only with `-a blake2b`; otherwise `--length is only supported with --algorithm=blake2b`. A non-multiple of 8 gives `invalid length: 'N'` and `length is not a multiple of 8`. A shortened digest is tagged `BLAKE2b-BITS`. With **-c** the length comes from each list line. See b2sum(1).

-c, --check
: Verify lists. Tagged lines (`SHA256 (NAME) = DIGEST`, `MD5 (...)`, `BLAKE2b-256 (...)`, ...) carry their algorithm, so a single list may mix algorithms. Untagged lines (`DIGEST  NAME`) have no algorithm, so **-a** is mandatory for them; without it such a line is "improperly formatted" and a list of only such lines fails with `no properly formatted checksum lines found`. Digests may be hex (any case) or base64. Cannot verify `crc`, `crc32b`, `bsd`, `sysv` lists (`--check is not supported with --algorithm={bsd,sysv,crc,crc32b}`).

--ignore-missing, --quiet, --status, --strict, -w, --warn
: Meaningful only with **-c**; same behaviour as in md5sum(1). **--ignore-missing** skips nonexistent files; **--quiet** hides `OK` lines; **--status** hides all output (exit status only); **--strict** makes improperly formatted lines fail the run; **-w** reports each such line with its number.

-z, --zero
: End each output line with NUL instead of newline. With digest lines file names are not escaped; legacy lines are never escaped. Not allowed with **-c**.

--debug
: Accepted and ignored (GNU reports the implementation in use; here nothing is printed).

--json
: One JSON object per input: `file`, `path` (null for implicit standard input; `path_bytes` hex when not valid UTF-8), `algorithm` (`crc`, `crc32b`, `bsd`, `sysv`, `md5`, ...; `blake2b` for any length), `digest` (lowercase hex string, or null for the legacy algorithms), `checksum` (the number for legacy algorithms, else null), `size` (bytes, for `crc`, `crc32b`, `bsd`, `sysv`; null for digests), `blocks` (for `bsd` 1024-byte, `sysv` 512-byte; else null). Cannot be combined with **-c**, **--raw**, **--base64**, **--tag**, **--untagged**, **-z**. A file that cannot be read gets a diagnostic on standard error and no object. Not in GNU cksum.

--json-in
: Take the files from JSON records on standard input, one array or one object per line, as `ls --json` and `find -json` write them: each file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands. Nothing is read as JSON without this option. Not in GNU cksum. It cannot be combined with `--check`.

--help, --version
: Print help (stdout, exit 0) or version (`cksum (util-core) 0.7.0`) and exit.

Option interactions and precedence

```text
-a (default crc)
   |-- crc, crc32b, bsd, sysv --> legacy line "SUM SIZE [NAME]"
   |        (--tag, --untagged, -b ignored; -t needs --untagged)
   `-- md5 ... sm3, blake2b --> digest line
            |-- --tag (default)  -> ALGO (NAME) = DIGEST
            `-- --untagged       -> DIGEST  NAME   (or DIGEST *NAME with -b)
   --base64 changes how DIGEST is written; --raw replaces the whole line.
```

# OPERANDS

FILE
: File to checksum, or with **-c** a list. `-` is standard input. Any number are allowed (except with **--raw**). A failing file does not stop the rest; the exit status is 1. Directories fail with `Is a directory`.

# INPUT

Any bytes; no conversion. Read in 128 KiB chunks with constant memory. Standard input is read until EOF.

# OUTPUT

Legacy algorithms:

    crc      CRC SIZE NAME          1219131554 3 abc
    crc32b   CRC SIZE NAME          891568578 3 abc
    sysv     SUM BLOCKS NAME        294 1 abc          (512-byte blocks)
    bsd      SUM(5 digits) BLOCKS(width 5) NAME
                                    16556     1 abc    (1024-byte blocks)

`SIZE` is the byte count for `crc`/`crc32b`; BLOCKS is rounded up. With no FILE operand the name is omitted: `printf abc | cksum` prints `1219131554 3`, and an empty input gives `4294967295 0`. A standard-input operand `-` is printed as `-`.

Digest algorithms use tagged or untagged lines as above. Names containing backslash, newline or carriage return are backslash-escaped (line starts with `\`) in digest lines unless **-z**.

Check mode prints `NAME: OK`, `NAME: FAILED`, `NAME: FAILED open or read`, and stderr summaries `WARNING: N computed checksum did NOT match` etc.

Standard output is buffered and flushed before every diagnostic so the order is stable.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success; in check mode every listed file matched. |
| 1 | Any error: unreadable file, usage error, bad option value, mismatch, unreadable listed file, list with no valid line, **--strict** with bad lines, nothing verified under **--ignore-missing**, write error. |

No other statuses are used, including for usage errors.

# ENVIRONMENT

None. Locale variables are ignored (C locale behaviour).

# FILES

Operands, and with **-c** the files named in the list (relative to the current directory).

# EXAMPLES

POSIX CRC and size, as POSIX cksum prints it:

    $ cksum a.txt
    3015617425 6 a.txt

Other legacy sums:

    $ cksum -a sysv a.txt
    542 1 a.txt
    $ cksum -a bsd a.txt
    36979     1 a.txt
    $ cksum -a crc32b a.txt
    909783072 6 a.txt

A digest, tagged (default) and untagged, base64, shortened BLAKE2b:

    $ cksum -a md5 a.txt
    MD5 (a.txt) = b1946ac92492d2347c6235b4d2611184
    $ cksum -a md5 --untagged a.txt
    b1946ac92492d2347c6235b4d2611184  a.txt
    $ cksum -a sha256 --base64 a.txt
    SHA256 (a.txt) = WJG1tSLV3whtD/CxEPvZ0hu0/HFjrzTQgoai6Eb2vgM=
    $ cksum -a blake2b -l 256 a.txt
    BLAKE2b-256 (a.txt) = 93becc6e9882211c3ec3708c95bcd69baab7bb59c7f4bc84ce637b88a534b783

Raw bytes (here the CRC as 4 big-endian bytes):

    $ cksum --raw a.txt | xxd
    00000000: b3be ab91                                ....

Make and verify a list; tagged lines name the algorithm so **-a** is not needed:

    $ cksum -a sha256 f1 f2 > SUMS
    $ cksum -c SUMS
    f1: OK
    f2: OK

Verify an untagged list, which needs **-a**:

    $ cksum -a sha1 --untagged f1 > U1
    $ cksum -a sha1 -c U1
    f1: OK
    $ cksum -c U1
    cksum: U1: no properly formatted checksum lines found

JSON:

    $ cksum --json -a bsd abc
    {"file":"abc","path":"abc","algorithm":"bsd","digest":null,"checksum":16556,"size":3,"blocks":1}

# DIAGNOSTICS

cksum: invalid argument 'foo' for '--algorithm'
: Followed by the list of valid names. Use one of them.

cksum: --text mode is only supported with --untagged
: **-t** (without **--untagged**). Add **--untagged** or drop **-t**.

cksum: --length is only supported with --algorithm=blake2b
: Add `-a blake2b` or remove **-l**.

cksum: the --raw option is not supported with multiple files
: Give one file.

cksum: --check is not supported with --algorithm={bsd,sysv,crc,crc32b}
: Those sums cannot be verified; use a digest algorithm or compare output manually.

cksum: LIST: no properly formatted checksum lines found
: No line parses. For untagged lists add **-a ALGORITHM**; make sure the digest length matches the algorithm.

cksum: nonexist: No such file or directory / Permission denied / Is a directory
: Per-file errors; exit status 1, other files still processed.

cksum: --json cannot be combined with --check, --raw, --base64, --tag, --untagged or --zero
: Remove the conflicting option.

cksum: the --status option is meaningful only when verifying checksums
: Add **-c** (same for **--quiet**, **--strict**, **-w**, **--ignore-missing**).

# SECURITY CONSIDERATIONS

`crc`, `crc32b`, `bsd`, `sysv` are error-detection codes only. MD5 and SHA-1 are broken against deliberate collisions. `sha256`, `sha512`, `blake2b` have no known practical attacks. `sm3` is the Chinese standard hash (GB/T 32905). A list is only as trustworthy as where it came from, and names inside lists are resolved literally (including `../` and absolute paths).

# RESOURCE USAGE

Constant memory, linear time, one file at a time.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/cksum --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "cksum invocation" (`info '(coreutils) cksum invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/cksum-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), cksum, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/cksum.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_cksum.sh`).

See docs/compatibility/cksum.md for details.

# LIMITATIONS

- `--debug` is accepted and prints nothing (GNU reports which CPU-accelerated implementation it chose).
- Check mode cannot verify `crc`, `crc32b`, `bsd`, `sysv` lists.

# TROUBLESHOOTING

Two different cksum implementations print different numbers.
: Probably a different algorithm. The POSIX default `crc` includes the length; `crc32b` (zlib) does not; `bsd` and `sysv` are 16-bit.

Verification with an untagged list fails.
: Pass `-a`; check the digest length matches the algorithm.

# SEE ALSO

sum(1), md5sum(1), sha1sum(1), sha224sum(1), sha256sum(1), sha384sum(1), sha512sum(1), b2sum(1), base64(1), docs/compatibility/cksum.md, docs/architecture.md

# VERSION

This manual describes util-core 0.7.0.
