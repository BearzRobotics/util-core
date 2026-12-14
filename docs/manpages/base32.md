# NAME

base32 - encode or decode data as base32 (RFC 4648 section 6)

# SYNOPSIS

    base32 [-d] [-i] [-w COLS] [FILE]
    base32 --json-in [-d] [-i] [-w COLS]
    base32 --help | --version

# DESCRIPTION

base32 encodes data with the 32-character alphabet `A-Z 2-7` and `=` padding. Each 5 input bytes become 8 characters (60% larger). The alphabet is case-insensitive-safe and avoids look-alike digits, so it suits values typed by hand or stored on case-folding systems (for example one-time-password secrets). With **-d** it decodes; lower-case input is not accepted. For the extended-hex alphabet use basenc(1) **--base32hex**.

# CONVENTIONS

FILE of **-**, or no FILE, is standard input. **--** ends option processing. Short options combine (`-di`). Long options may be abbreviated to a unique prefix.

# OPTIONS

-d, --decode
: Decode instead of encode. Input is text in the chosen encoding; output is the original bytes, written to standard output as they are decoded (possibly before an error is detected later in the input). Line breaks (`\n`) in the input are always skipped.

-i, --ignore-garbage
: When decoding, silently discard characters that are not in the encoding's alphabet instead of failing. The padding character `=` is never discarded, and a carriage return, space or tab counts as garbage (so without **-i**, text with CRLF line ends or spaces is rejected). Has no effect when encoding.

-w, --wrap=COLS
: When encoding, insert a newline after every COLS output characters (default 76). `0` disables wrapping, and then no trailing newline is written at all. Otherwise non-empty encoded output ends with a newline; empty input gives empty output. COLS must be a non-negative integer (`invalid wrap size: 'x'` otherwise). Attached (`-w20`, `--wrap=20`) and separate (`-w 20`) forms work. Ignored when decoding.

--json-in
: Take the file name from a JSON record on standard input instead of an operand, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. At most one record is accepted (`--json-in: 2 records, but base32 takes at most 1 file name(s)`). Nothing is read as JSON without this option. Not in GNU.

--help
: Print usage to standard output, exit 0.

--version
: Print `base32 (util-core) 0.6.3` and exit 0.

Option interactions

- **-d** selects decoding; **-w** is then ignored and **-i** applies. Without **-d**, **-i** is ignored.
- Only one FILE is accepted: a second operand gives `extra operand 'FILE'`.

# OPERANDS

FILE
: The file to encode or decode; at most one. `-` is standard input.

# INPUT

Any bytes when encoding, read in 64 KiB chunks. When decoding, text in the selected alphabet. Decoding is incremental: complete groups ("quanta") are written as soon as they are valid, and when a group is invalid the bytes that could be decoded from it are written before `invalid input` is reported. Missing `=` padding at the very end of input is accepted when the leftover bits are zero.

# OUTPUT

Standard output: the encoded text (lines of at most COLS characters, each ending in a newline) or the decoded bytes. Standard error: diagnostics prefixed with the command name. Output is buffered (8 KiB) and flushed before an error is printed, so partial results appear first.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | Invalid input when decoding, unreadable file, invalid option or operand, write error. |

No other statuses are used; usage errors also exit 1.

# ENVIRONMENT

None; locale is ignored.

# EXAMPLES

Encode and decode:

    $ printf 'hello' | base32
    NBSWY3DP
    $ printf 'NBSWY3DP' | base32 -d
    hello
    $ printf 'hello!' | base32
    NBSWY3DPEE======

Padding is optional when decoding (the leftover bits must be zero):

    $ printf 'NBSWY3DPEE' | base32 -d
    hello!

Wrap short:

    $ printf 'ab' | base32 -w 4
    MFRA
    ====

Invalid characters (the alphabet has no `0`, `1`, `8`, `9`, and no lower case):

    $ printf 'zzz' | base32 -d
    base32: invalid input

Use **basenc --base32hex** for the "extended hex" alphabet. Encode a file: `base32 file > file.b32`.

# DIAGNOSTICS

base32: invalid input
: Decoding hit a character or group that is not valid. Causes: the wrong encoding, a truncated or corrupted file, a space or carriage return in the text (use **-i**, or `tr -d '\r '` first), missing `=` padding with nonzero trailing bits. Bytes decoded before the fault were already written, so do not trust partial output. Exit 1.

base32: invalid wrap size: 'x'
: **-w** needs a non-negative integer.

base32: nonexist: No such file or directory
: Input file cannot be opened (also Permission denied). Exit 1.

base32: read error: Is a directory
: A directory was given.

base32: extra operand 'f1'
: Only one FILE. Followed by `Try 'base32 --help' for more information.`

base32: option requires an argument -- 'w'
: Also `invalid option -- 'x'` and `unrecognized option '--bogus'`: usage errors, exit 1.


# SECURITY CONSIDERATIONS

Encoding is not encryption: anyone can reverse it. Do not treat encoded secrets as protected. Decoded output may contain any bytes, including terminal escape sequences; do not print untrusted decoded data to a terminal.

# RESOURCE USAGE

Constant memory and linear time, except where noted in the options.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/base32 --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "base32 invocation" (`info '(coreutils) base32 invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/base32-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), base32, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/base32.html. RFC 4648 section 6. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_base32.sh`).

See docs/compatibility/base32.md for details.

# LIMITATIONS

- `--help` is shorter than GNU's.
- Decoding rejects lower case, spaces and CRs unless **-i** removes them (lower case is not in the alphabet, so **-i** would drop it).

# TROUBLESHOOTING

Decoding fails on data copied from an email or web page.
: Line endings may be CRLF or the text may contain spaces; `base32 -di` drops them.

The decoded file differs from the original by a trailing newline.
: `echo` adds a newline to the data; use `printf`. `-w 0` produces no final newline.

# SEE ALSO

basenc(1), base64(1), docs/compatibility/base32.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.3.
