# NAME

md5sum - compute and check MD5 message digests (checksums, fingerprints, file hashes)

# SYNOPSIS

    md5sum [-bctzw] [--tag] [--quiet|--status|--strict|--ignore-missing] [FILE]...
    md5sum --json [FILE]...
    md5sum --json-in
    md5sum --help | --version

# DESCRIPTION

md5sum reads each FILE (or standard input) and prints its MD5 digest, a fixed-length fingerprint of the file's contents (32 hexadecimal characters, 128 bits). It is used to detect accidental corruption and to confirm that two files are identical, for example after a download or a copy. With **-c** it does the reverse: it reads a list of digests produced earlier, recomputes the digest of every file named in the list, and reports which files still match.

The digest depends only on the bytes of the file. The name, timestamps, permissions and line-ending style do not matter, and the **-b** / **-t** flags do not change the digest on any platform (there is no text-mode translation).

MD5 is the 128-bit digest of RFC 1321. It is fast and ubiquitous but cryptographically broken: collisions can be manufactured, so do not use it where an attacker can choose the file contents. It remains fine for catching accidental corruption.

Digests are produced in a single pass with a 128 KiB read buffer, so memory use is constant regardless of file size.

# CONVENTIONS

FILE operands are read in the order given. A FILE of **-**, or no FILE at all, means standard input. **--** ends option processing, so `md5sum -- -x` checksums a file literally named `-x`. Options and operands may be mixed; later flags of an opposing pair win (for example `-b` then `-t` selects text mode). Long options may be abbreviated to any unique prefix (`--ign` is `--ignore-missing`). Names, flags and digests are case-sensitive in the output; hexadecimal digests read in check mode are accepted in upper or lower case.

# OPTIONS

-b, --binary
: Mark each output line as binary: a `*` replaces the second space between the digest and the name (`DIGEST *NAME`). The digest itself is the same. Exists for compatibility with systems that distinguish text and binary reads; on this implementation it only changes the marker. In check mode the marker in the list is accepted and ignored.

-t, --text
: Text mode, the default: two spaces (`DIGEST  NAME`). The last of **-b** and **-t** on the command line wins. Combining **-t** with **--tag** is an error (see DIAGNOSTICS).

--tag
: BSD-style output, `MD5 (NAME) = DIGEST`. This format has no text/binary marker, so **--tag** cannot be combined with **-t**. It is not allowed together with **-c** (the check mode detects the format automatically).

-z, --zero
: End every output line with a NUL byte instead of a newline, and do not backslash-escape file names. Use it when names may contain newlines and the output feeds `xargs -0` or another NUL-aware tool. Not allowed with **-c**.

-c, --check
: Read each FILE as a list of digests (one per line, as this command prints them), then verify every listed file. Three line shapes are understood: `DIGEST  NAME` (also `DIGEST *NAME`, and a one-space form), `MD5 (NAME) = DIGEST`, and either of them starting with a backslash when the name is escaped (`\n` newline, `\r` carriage return, `\\` backslash). Blank lines and lines starting with `#` are ignored; a trailing carriage return (list written on Windows) is removed. A list on standard input cannot verify a file named `-` (that line counts as improperly formatted). Listed files are opened relative to the current directory.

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
: Print one JSON object per input instead of a text line. Keys, always all present, in this order: `file` (operand as given; null for implicit standard input), `path` (same, null for standard input; a `path_bytes` hex field follows when the name is not valid UTF-8), `algorithm` (`"md5"`), `digest` (lowercase hex string), `checksum` (null), `size` (null for this algorithm), `blocks` (null). A file that cannot be read gets a diagnostic on standard error and no object. Cannot be combined with **-c**, **-z**, **--tag**. Not in GNU md5sum.

--json-in
: Take the files from JSON records on standard input, one array or one object per line, as `ls --json` and `find -json` write them: each file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands. Nothing is read as JSON without this option. Not in GNU md5sum. It cannot be combined with `--check`.

--help
: Print usage to standard output and exit 0.

--version
: Print `md5sum (util-core) VERSION` and licence notice to standard output and exit 0.

Option interactions and precedence

- **--ignore-missing**, **--quiet**, **--status**, **--strict** and **-w** are errors without **-c**: `md5sum: the --status option is meaningful only when verifying checksums`.
- **--status** suppresses both the per-file lines and the summary warnings, so it overrides **--quiet**.
- **-b**/**-t** and **--tag**: **--tag** wins for formatting but conflicts with **-t**.
- **--json** conflicts with **-c**, **-z** and **--tag**.
- **--length**, **-a** and **--untagged** do not exist here; see cksum(1) for a multi-algorithm tool.

# OPERANDS

FILE
: A file to digest, or in check mode a list of digests. `-` is standard input. May be repeated; each is processed independently and a failure on one does not stop the others. A directory is opened but cannot be read: `md5sum: DIR: Is a directory`. With **--json-in** file operands are refused.

# INPUT

Binary data, any size, any encoding. There is no line-ending or character-set conversion. Standard input is read to end of file, so `md5sum` with no operand waits for input from a terminal until Ctrl-D. In check mode the list is read incrementally and each file is verified as its line is read, so lines before a failure are already reported when the failure occurs.

# OUTPUT

Standard output

One line per FILE, written in operand order, in one of these shapes:

    DIGEST  NAME          default (text mode)
    DIGEST *NAME          with -b
    MD5 (NAME) = DIGEST  with --tag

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

Diagnostics start with `md5sum: `. In check mode a summary is added unless **--status** is given: `WARNING: N computed checksum did NOT match`, `WARNING: N listed file could not be read`, `WARNING: N line is improperly formatted`.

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

    $ md5sum a.txt
    b1946ac92492d2347c6235b4d2611184  a.txt
    $ md5sum a.txt > a.md5sum
    $ md5sum -c a.md5sum
    a.txt: OK

Digest standard input:

    $ printf 'hello\n' | md5sum
    b1946ac92492d2347c6235b4d2611184  -

BSD tagged output and binary marker:

    $ md5sum --tag a.txt
    MD5 (a.txt) = b1946ac92492d2347c6235b4d2611184
    $ md5sum -b a.txt
    b1946ac92492d2347c6235b4d2611184 *a.txt

Detect a modified file (status 1), quietly:

    $ echo tampered > f2
    $ md5sum -c --quiet SUMS
    f2: FAILED
    md5sum: WARNING: 1 computed checksum did NOT match
    $ echo $?
    1

Script a pass/fail test with no output:

    if md5sum -c --status SUMS; then echo intact; else echo changed; fi

Verify only the files that exist locally:

    md5sum -c --ignore-missing SUMS

Checksum a name that starts with a dash or contains spaces:

    md5sum -- -x 'sp ace'

Names with newlines, NUL-separated for `xargs -0`:

    find . -type f -print0 | xargs -0 md5sum -z > SUMS.nul

JSON (one object per line):

    $ md5sum --json a.txt
    {"file":"a.txt","path":"a.txt","algorithm":"md5","digest":"b1946ac92492d2347c6235b4d2611184","checksum":null,"size":null,"blocks":null}

Take names from another tool:

    ls --json | md5sum --json-in

# DIAGNOSTICS

md5sum: nonexist: No such file or directory
: The file does not exist. Others still processed; exit 1.

md5sum: /root/x: Permission denied
: No read permission. Check `ls -l`, or run as a user that can read it.

md5sum: .: Is a directory
: Directories cannot be digested. Use find(1): `find . -type f -exec md5sum {} +`.

md5sum: the --status option is meaningful only when verifying checksums
: **--status**, **--quiet**, **--strict**, **-w**, **--ignore-missing** need **-c** (the message names the option).

md5sum: --tag does not support --text mode
: Remove **-t**.

md5sum: the --zero option is not supported when verifying checksums
: Remove **-z** when using **-c**. Likewise `the --tag option is meaningless when verifying checksums`.

md5sum: LIST: no properly formatted checksum lines found
: The list has no line this tool can parse. Typical causes: the list was made by a different algorithm (a SHA-256 list given to `md5sum`), or the digest length is wrong. Digests are matched strictly by length (32 hex characters here). Use cksum(1) **-c**, which reads tagged lines of any algorithm.

md5sum: LIST: N: improperly formatted MD5 checksum line
: Shown with **-w**; line N of LIST is not parseable. Fix or delete it. With **--strict** this also fails the run.

md5sum: 'standard input': no file was verified
: **--ignore-missing** skipped every listed file.

md5sum: --json-in: record 1: invalid JSON, or `extra operand 'f1'` / `file operands cannot be combined with --json-in`
: Remove operands, or feed correctly formed `ls --json` records.

FILE: FAILED open or read (on standard output)
: A listed file could not be opened or read; the reason is on standard error just before.

md5sum: invalid option -- 'x' / unrecognized option '--bogus'
: Followed by `Try 'md5sum --help' for more information.` Exit 1.

# SECURITY CONSIDERATIONS

MD5 is broken against deliberate attackers (practical collision attacks exist); use sha256sum(1) or b2sum(1) for anything security-relevant. A digest verifies integrity only against a list you trust: a list fetched over the same untrusted channel as the file proves nothing, so obtain it from a separate trusted source or a signature. File names inside a list are taken literally and relative to the current directory; a list may name `../other` or an absolute path, so do not run **-c** on an untrusted list in a sensitive directory expecting it to stay inside. Digest comparison is not constant-time (not intended for secret authentication).

# RESOURCE USAGE

Constant memory (one 128 KiB buffer plus a small line buffer). Time is linear in the total bytes read. One file open at a time.

# CONCURRENCY AND ATOMICITY

The tool only reads. A file that changes while being read gives a digest of whatever bytes were read; there is no locking. Pipelines such as `producer | md5sum` work as the data streams.

# SIGNALS

No special handling. SIGINT or SIGTERM terminate the process; lines already written remain. A closed output pipe is reported as a write error (exit 1).

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/md5sum --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "md5sum invocation" (`info '(coreutils) md5sum invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/md5sum-invocation.html). POSIX does not specify this utility. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_md5sum.sh`).

See docs/compatibility/md5sum.md for details.

# LIMITATIONS

- There is no text-mode translation: **-t** and **-b** only change the marker.
- `--debug` and other GNU-only options are not provided.
- `--help` is shorter than GNU's.

# TROUBLESHOOTING

The digest differs from the one published.
: Check you are using the same algorithm (MD5, 32 hex characters). A downloaded file in text mode (FTP, or converted line endings) differs by bytes; fetch again in binary. Compare with `cmp`.

`-c` says "no properly formatted checksum lines found".
: See DIAGNOSTICS: wrong algorithm or a list with stray text (HTML saved instead of the list).

Listed file not found although it exists.
: Names are relative to the current directory; `cd` to the directory the list was made in.

The command seems to hang.
: No operand was given; it is reading standard input. Press Ctrl-D or give a file.

# SEE ALSO

cksum(1), sum(1), md5sum(1), sha1sum(1), sha224sum(1), sha256sum(1), sha384sum(1), sha512sum(1), b2sum(1), cmp(1), base64(1), xargs(1), find(1)

docs/compatibility/md5sum.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.3.
