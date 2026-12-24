# NAME

b2sum - compute and check BLAKE2b message digests (checksums, fingerprints, file hashes)

# SYNOPSIS

    b2sum [-bctzw] [-l BITS] [--tag] [--quiet|--status|--strict|--ignore-missing] [FILE]...
    b2sum --json [FILE]...
    b2sum --json-in
    b2sum --help | --version

# DESCRIPTION

b2sum reads each FILE (or standard input) and prints its BLAKE2b digest, a fixed-length fingerprint of the file's contents (128 hexadecimal characters, 512 bits, by default; **-l** selects shorter lengths). It is used to detect accidental corruption and to confirm that two files are identical, for example after a download or a copy. With **-c** it does the reverse: it reads a list of digests produced earlier, recomputes the digest of every file named in the list, and reports which files still match.

The digest depends only on the bytes of the file. The name, timestamps, permissions and line-ending style do not matter, and the **-b** / **-t** flags do not change the digest on any platform (there is no text-mode translation).

BLAKE2b (RFC 7693) is a fast, modern hash that is faster than MD5 on 64-bit CPUs while remaining secure. Keyed hashing, salt and personalisation are not offered (neither does GNU b2sum).

Digests are produced in a single pass with a 128 KiB read buffer, so memory use is constant regardless of file size.

# CONVENTIONS

FILE operands are read in the order given. A FILE of **-**, or no FILE at all, means standard input. **--** ends option processing, so `b2sum -- -x` checksums a file literally named `-x`. Options and operands may be mixed; later flags of an opposing pair win (for example `-b` then `-t` selects text mode). Long options may be abbreviated to any unique prefix (`--ign` is `--ignore-missing`). Names, flags and digests are case-sensitive in the output; hexadecimal digests read in check mode are accepted in upper or lower case.

# OPTIONS

-b, --binary
: Mark each output line as binary: a `*` replaces the second space between the digest and the name (`DIGEST *NAME`). The digest itself is the same. Exists for compatibility with systems that distinguish text and binary reads; on this implementation it only changes the marker. In check mode the marker in the list is accepted and ignored.

-t, --text
: Text mode, the default: two spaces (`DIGEST  NAME`). The last of **-b** and **-t** on the command line wins. Combining **-t** with **--tag** is an error (see DIAGNOSTICS).

--tag
: BSD-style output, `BLAKE2b (NAME) = DIGEST` (`BLAKE2b-BITS (NAME) = DIGEST` for shorter digests). This format has no text/binary marker, so **--tag** cannot be combined with **-t**. It is not allowed together with **-c** (the check mode detects the format automatically).

-z, --zero
: End every output line with a NUL byte instead of a newline, and do not backslash-escape file names. Use it when names may contain newlines and the output feeds `xargs -0` or another NUL-aware tool. Not allowed with **-c**.

-c, --check
: Read each FILE as a list of digests (one per line, as this command prints them), then verify every listed file. Three line shapes are understood: `DIGEST  NAME` (also `DIGEST *NAME`, and a one-space form), `BLAKE2b (NAME) = DIGEST` (`BLAKE2b-BITS (NAME) = DIGEST` for shorter digests), and either of them starting with a backslash when the name is escaped (`\n` newline, `\r` carriage return, `\\` backslash). Blank lines and lines starting with `#` are ignored; a trailing carriage return (list written on Windows) is removed. A list on standard input cannot verify a file named `-` (that line counts as improperly formatted). Listed files are opened relative to the current directory.

--ignore-missing
: With **-c**, a listed file that does not exist is skipped silently instead of failing. If nothing at all was verified the run still fails with `no file was verified`. Other open errors (permission denied) still fail.

--quiet
: With **-c**, print only failures; successful `NAME: OK` lines are suppressed.

--status
: With **-c**, print nothing on standard output and no summary warnings; only the exit status reports the result. Per-file open errors and warnings requested by **-w** are still written to standard error.

--strict
: With **-c**, exit with status 1 if any line in a list is improperly formatted, even though every checkable line matched.

-w, --warn
: With **-c**, print a warning for each improperly formatted line, naming the list and the line number.

--json
: Print one JSON object per input instead of a text line. Keys, always all present, in this order: `file` (operand as given; null for implicit standard input), `path` (same, null for standard input; a `path_bytes` hex field follows when the name is not valid UTF-8), `algorithm` (`"blake2b"`), `digest` (lowercase hex string), `checksum` (null), `size` (null for this algorithm), `blocks` (null). A file that cannot be read gets a diagnostic on standard error and no object. Cannot be combined with **-c**, **-z**, **--tag**. Not in GNU b2sum.

--json-in
: Take the files from JSON records on standard input, one array or one object per line, as `ls --json` and `find -json` write them: each file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands. Nothing is read as JSON without this option. Not in GNU b2sum. It cannot be combined with `--check`.

-l, --length=BITS
: Digest length in bits, a multiple of 8 from 8 to 512. 0, or any value above 512, means the full 512 bits (128 hex characters). The default is 512. A shorter digest is not a truncation of the 512-bit one: BLAKE2b is parameterised by length, so `-l 128` gives a different value (`ea41b4de...` for the sample file), and the tag line says `BLAKE2b-128 (NAME) = ...`. A length of 512 is tagged plain `BLAKE2b`. In check mode the length is taken from each list line (from the hex length, or from a `BLAKE2b-BITS` tag), so **-l** is not needed to verify. Accepts `-l128`, `-l 128`, `--length=128`, `--length 128`.

--help
: Print usage to standard output and exit 0.

--version
: Print `b2sum (util-core) VERSION` and licence notice to standard output and exit 0.

Option interactions and precedence

- **--ignore-missing**, **--quiet**, **--status**, **--strict** and **-w** are errors without **-c**: `b2sum: the --status option is meaningful only when verifying checksums`.
- **--status** suppresses both the per-file lines and the summary warnings, so it overrides **--quiet**.
- **-b**/**-t** and **--tag**: **--tag** wins for formatting but conflicts with **-t**.
- **--json** conflicts with **-c**, **-z** and **--tag**.
- **-l** only affects generation; **-a** and **--untagged** do not exist here, see cksum(1) for a multi-algorithm tool.

# OPERANDS

FILE
: A file to digest, or in check mode a list of digests. `-` is standard input. May be repeated; each is processed independently and a failure on one does not stop the others. A directory is opened but cannot be read: `b2sum: DIR: Is a directory`. With **--json-in** file operands are refused.

# INPUT

Binary data, any size, any encoding. There is no line-ending or character-set conversion. Standard input is read to end of file, so `b2sum` with no operand waits for input from a terminal until Ctrl-D. In check mode the list is read incrementally and each file is verified as its line is read, so lines before a failure are already reported when the failure occurs.

# OUTPUT

Standard output

One line per FILE, written in operand order, in one of these shapes:

    DIGEST  NAME          default (text mode)
    DIGEST *NAME          with -b
    BLAKE2b (NAME) = DIGEST     with --tag (BLAKE2b-BITS for -l)

Standard input given as a file operand `-` is printed with the name `-`. When there are no operands, the name is `-` too. If the name contains a backslash, newline or carriage return the line begins with a backslash and those characters are written as `\\`, `\n`, `\r` (unless **-z**). Standard output is buffered in 8 KiB and flushed before every diagnostic, so output and errors appear in a stable order on a shared terminal.

In check mode: `NAME: OK`, `NAME: FAILED`, or `NAME: FAILED open or read` for each listed file (names escaped as above).

How check mode works for each line of the list:

```text
list line --> parse (untagged / tagged / escaped)
                |-- unparsable --> counted "improperly formatted"
                |                  (-w warns; --strict makes exit 1)
                `-- ok --> open NAME --> recompute digest
                             |-- cannot open --> "FAILED open or read"
                             |                   (--ignore-missing skips
                             |                    only "not found")
                             |-- differs ------> "NAME: FAILED"
                             `-- same ---------> "NAME: OK" (hidden by
                                                 --quiet / --status)
```

Any FAILED line, unreadable file, or list without a valid line gives exit status 1.

Standard error

Diagnostics start with `b2sum: `. In check mode a summary is added unless **--status** is given: `WARNING: N computed checksum did NOT match`, `WARNING: N listed file could not be read`, `WARNING: N line is improperly formatted`.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Every file was digested, or every listed file matched. |
| 1 | Any failure: unreadable file, usage error, invalid option, a checksum mismatch or unreadable listed file, a list with no valid lines, **--strict** with improperly formatted lines, or **--ignore-missing** with nothing verified, or a write error. |

No other codes are used; usage errors also exit 1. When one of several files fails the others are still processed and the final status is 1.

# ENVIRONMENT

None. Locale variables are ignored; behaviour is that of the C locale.

# FILES

Any operand, plus (with -c) the files named inside the list, resolved relative to the current directory, not relative to the list's location. No configuration files.

# EXAMPLES

Digest a file, then verify it later:

    $ b2sum a.txt
    f60ce482e5cc1229f39d71313171a8d9f4ca3a87d066bf4b205effb528192a75f14f3271e2c1a90e1de53f275b4d4793eef2f5e31ea90d2ce29d2e481c36435f  a.txt
    $ b2sum a.txt > a.b2sum
    $ b2sum -c a.b2sum
    a.txt: OK

Digest standard input:

    $ printf 'hello\n' | b2sum
    f60ce482e5cc1229f39d71313171a8d9f4ca3a87d066bf4b205effb528192a75f14f3271e2c1a90e1de53f275b4d4793eef2f5e31ea90d2ce29d2e481c36435f  -

Shorter digest (128 bits) and its tagged form:

    $ b2sum -l 128 a.txt
    ea41b4de6c03f13a95758b28dd75693e  a.txt
    $ b2sum -l 128 --tag a.txt
    BLAKE2b-128 (a.txt) = ea41b4de6c03f13a95758b28dd75693e

BSD tagged output and binary marker:

    $ b2sum --tag a.txt
    BLAKE2b (a.txt) = f60ce482e5cc1229f39d71313171a8d9f4ca3a87d066bf4b205effb528192a75f14f3271e2c1a90e1de53f275b4d4793eef2f5e31ea90d2ce29d2e481c36435f
    $ b2sum -b a.txt
    f60ce482e5cc1229f39d71313171a8d9f4ca3a87d066bf4b205effb528192a75f14f3271e2c1a90e1de53f275b4d4793eef2f5e31ea90d2ce29d2e481c36435f *a.txt

Detect a modified file (status 1), quietly:

    $ echo tampered > f2
    $ b2sum -c --quiet SUMS
    f2: FAILED
    b2sum: WARNING: 1 computed checksum did NOT match
    $ echo $?
    1

Script a pass/fail test with no output:

    if b2sum -c --status SUMS; then echo intact; else echo changed; fi

Verify only the files that exist locally:

    b2sum -c --ignore-missing SUMS

Checksum a name that starts with a dash or contains spaces:

    b2sum -- -x 'sp ace'

Names with newlines, NUL-separated for `xargs -0`:

    find . -type f -print0 | xargs -0 b2sum -z > SUMS.nul

JSON (one object per line):

    $ b2sum --json a.txt
    {"file":"a.txt","path":"a.txt","algorithm":"blake2b","digest":"f60ce482e5cc1229f39d71313171a8d9f4ca3a87d066bf4b205effb528192a75f14f3271e2c1a90e1de53f275b4d4793eef2f5e31ea90d2ce29d2e481c36435f","checksum":null,"size":null,"blocks":null}

Take names from another tool:

    ls --json | b2sum --json-in

# DIAGNOSTICS

b2sum: nonexist: No such file or directory
: The file does not exist. Others still processed; exit 1.

b2sum: /root/x: Permission denied
: No read permission. Check `ls -l`, or run as a user that can read it.

b2sum: .: Is a directory
: Directories cannot be digested. Use find(1): `find . -type f -exec b2sum {} +`.

b2sum: the --status option is meaningful only when verifying checksums
: **--status**, **--quiet**, **--strict**, **-w**, **--ignore-missing** need **-c** (the message names the option).

b2sum: --tag does not support --text mode
: Remove **-t**.

b2sum: the --zero option is not supported when verifying checksums
: Remove **-z** when using **-c**. Likewise `the --tag option is meaningless when verifying checksums`.

b2sum: LIST: no properly formatted checksum lines found
: The list has no line this tool can parse. Typical causes: the list was made by a different algorithm (a SHA-256 list given to `b2sum`), or the digest length is wrong. Untagged lines of any BLAKE2b length (even number of hex characters up to 128) are accepted; a SHA-2 or MD5 list is not in this format. Use cksum(1) **-c**, which reads tagged lines of any algorithm.

b2sum: invalid length: '7' (and, for a number, `length is not a multiple of 8`)
: **-l** needs a whole number of bytes: use 8, 16, ... 512.

b2sum: LIST: N: improperly formatted BLAKE2b checksum line
: Shown with **-w**; line N of LIST is not parseable. Fix or delete it. With **--strict** this also fails the run.

b2sum: 'standard input': no file was verified
: **--ignore-missing** skipped every listed file.

b2sum: --json-in: record 1: invalid JSON, or `extra operand 'f1'` / `file operands cannot be combined with --json-in`
: Remove operands, or feed correctly formed `ls --json` records.

FILE: FAILED open or read (on standard output)
: A listed file could not be opened or read; the reason is on standard error just before.

b2sum: invalid option -- 'x' / unrecognized option '--bogus'
: Followed by `Try 'b2sum --help' for more information.` Exit 1.

# SECURITY CONSIDERATIONS

BLAKE2b has no known practical attacks. A digest verifies integrity only against a list you trust: a list fetched over the same untrusted channel as the file proves nothing, so obtain it from a separate trusted source or a signature. File names inside a list are taken literally and relative to the current directory; a list may name `../other` or an absolute path, so do not run **-c** on an untrusted list in a sensitive directory expecting it to stay inside. Digest comparison is not constant-time (not intended for secret authentication).

# RESOURCE USAGE

Constant memory (one 128 KiB buffer plus a small line buffer). Time is linear in the total bytes read. One file open at a time.

# CONCURRENCY AND ATOMICITY

The tool only reads. A file that changes while being read gives a digest of whatever bytes were read; there is no locking. Pipelines such as `producer | b2sum` work as the data streams.

# SIGNALS

No special handling. SIGINT or SIGTERM terminate the process; lines already written remain. A closed output pipe is reported as a write error (exit 1).

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/b2sum --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "b2sum invocation" (`info '(coreutils) b2sum invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/b2sum-invocation.html). POSIX does not specify this utility. Digest: RFC 7693. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_b2sum.sh`).

See docs/compatibility/b2sum.md for details.

# LIMITATIONS

- There is no text-mode translation: **-t** and **-b** only change the marker.
- `--debug` and other GNU-only options are not provided.
- `--help` is shorter than GNU's.

# TROUBLESHOOTING

The digest differs from the one published.
: Check you are using the same algorithm (BLAKE2b, and the same **-l** length). A downloaded file in text mode (FTP, or converted line endings) differs by bytes; fetch again in binary. Compare with `cmp`.

`-c` says "no properly formatted checksum lines found".
: See DIAGNOSTICS: wrong algorithm or a list with stray text (HTML saved instead of the list).

Listed file not found although it exists.
: Names are relative to the current directory; `cd` to the directory the list was made in.

The command seems to hang.
: No operand was given; it is reading standard input. Press Ctrl-D or give a file.

# SEE ALSO

cksum(1), sum(1), md5sum(1), sha1sum(1), sha224sum(1), sha256sum(1), sha384sum(1), sha512sum(1), b2sum(1), cmp(1), base64(1), xargs(1), find(1)

docs/compatibility/b2sum.md, docs/architecture.md

# VERSION

This manual describes util-core 0.7.0.
