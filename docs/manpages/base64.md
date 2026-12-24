# NAME

base64 - encode or decode data as base64 (RFC 4648 section 4)

# SYNOPSIS

    base64 [-d] [-i] [-w COLS] [FILE]
    base64 --json-in [-d] [-i] [-w COLS]
    base64 --help | --version

# DESCRIPTION

base64 encodes data as printable ASCII using the 64-character alphabet `A-Z a-z 0-9 + /` with `=` padding, so binary files can travel through text-only channels such as email, JSON, configuration files or shell variables. Each 3 input bytes become 4 characters (about 33% larger). With **-d** it decodes. For the URL-safe alphabet (`-` and `_`) use basenc(1) **--base64url**.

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
: Take the file name from a JSON record on standard input instead of an operand, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. At most one record is accepted (`--json-in: 2 records, but base64 takes at most 1 file name(s)`). Nothing is read as JSON without this option. Not in GNU.

--help
: Print usage to standard output, exit 0.

--version
: Print `base64 (util-core) 0.7.0` and exit 0.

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

Encode and decode a string (use `printf`, not `echo`, to avoid encoding a trailing newline):

    $ printf 'hello' | base64
    aGVsbG8=
    $ printf 'aGVsbG8=' | base64 -d
    hello

Wrap at 76 characters (default), at 20, or not at all:

    $ printf 'hello world, this is a longer line to wrap around the column limit of seventy-six chars!!' | base64
    aGVsbG8gd29ybGQsIHRoaXMgaXMgYSBsb25nZXIgbGluZSB0byB3cmFwIGFyb3VuZCB0aGUgY29s
    dW1uIGxpbWl0IG9mIHNldmVudHktc2l4IGNoYXJzISE=
    $ printf 'hello world, this is a longer line' | base64 -w 20
    aGVsbG8gd29ybGQsIHRo
    aXMgaXMgYSBsb25nZXIg
    bGluZQ==
    $ printf 'hello' | base64 -w 0
    aGVsbG8=

Decode text containing stray characters (partial output appears before the error):

    $ printf 'aGVs!bG8=' | base64 -d
    helbase64: invalid input
    $ printf 'aGVs!bG8=' | base64 -di
    hello

Unpadded input is accepted when the leftover bits are zero:

    $ printf 'aGVsbG8' | base64 -d
    hello

Files and standard input; a file whose name starts with a dash:

    $ base64 a.txt
    aGVsbG8K
    $ base64 - < a.txt
    aGVsbG8K
    $ base64 -- -a

Round trip a binary file and compare:

    base64 image.png > image.b64 && base64 -d image.b64 | cmp - image.png

Name from `ls --json` (exactly one record):

    $ printf '[{"path":"a.txt"}]' | base64 --json-in
    aGVsbG8K

# DIAGNOSTICS

base64: invalid input
: Decoding hit a character or group that is not valid. Causes: the wrong encoding, a truncated or corrupted file, a space or carriage return in the text (use **-i**, or `tr -d '\r '` first), missing `=` padding with nonzero trailing bits. Bytes decoded before the fault were already written, so do not trust partial output. Exit 1.

base64: invalid wrap size: 'x'
: **-w** needs a non-negative integer.

base64: nonexist: No such file or directory
: Input file cannot be opened (also Permission denied). Exit 1.

base64: read error: Is a directory
: A directory was given.

base64: extra operand 'f1'
: Only one FILE. Followed by `Try 'base64 --help' for more information.`

base64: option requires an argument -- 'w'
: Also `invalid option -- 'x'` and `unrecognized option '--bogus'`: usage errors, exit 1.


# SECURITY CONSIDERATIONS

Encoding is not encryption: anyone can reverse it. Do not treat encoded secrets as protected. Decoded output may contain any bytes, including terminal escape sequences; do not print untrusted decoded data to a terminal.

# RESOURCE USAGE

Constant memory and linear time, except where noted in the options.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/base64 --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "base64 invocation" (`info '(coreutils) base64 invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/base64-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), base64, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/base64.html. RFC 4648 section 4. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_base64.sh`).

See docs/compatibility/base64.md for details.

# LIMITATIONS

- `--help` is shorter than GNU's.
- A directory operand prints `read error: Is a directory` as GNU does.
- Decoding rejects spaces and CRs unless **-i** is given.

# TROUBLESHOOTING

Decoding fails on data copied from an email or web page.
: Line endings may be CRLF or the text may contain spaces; `base64 -di` drops them.

The decoded file differs from the original by a trailing newline.
: `echo` adds a newline to the data; use `printf`. `-w 0` produces no final newline.

# SEE ALSO

basenc(1), base32(1), cksum(1), md5sum(1), docs/compatibility/base64.md, docs/architecture.md

# VERSION

This manual describes util-core 0.7.0.
