# NAME

basenc - encode or decode data in one of several encodings (base64, base64url, base32, base32hex, base16, base2, z85, base58)

# SYNOPSIS

    basenc --ENCODING [-d] [-i] [-w COLS] [FILE]
    basenc --json-in --ENCODING [-d] [-i] [-w COLS]
    basenc --help | --version

# DESCRIPTION

basenc is the general text-encoding tool: it does what base64(1) and base32(1) do and adds URL-safe base64, hexadecimal (base16), binary digit strings, Z85 and base58. An encoding option is required. Choose the encoding by the channel the data must pass: URLs and file names (`--base64url`), hand-typed values (`--base32`, `--base58`), debugging (`--base16`, `--base2msbf`), ZeroMQ keys (`--z85`).

# CONVENTIONS

FILE of **-**, or no FILE, is standard input. **--** ends option processing. Short options combine (`-di`). Long options may be abbreviated to a unique prefix.

# OPTIONS

--base64
: Standard base64, as base64(1).

--base64url
: URL and filename safe base64, alphabet `A-Z a-z 0-9 - _`, `=` padding. Decoding rejects `+` and `/` (before any output) unless **-i** is used.

--base32
: Standard base32 as base32(1).

--base32hex
: Extended hex base32, alphabet `0-9 A-V`, `=` padding. Sorts in the same order as the data. Decoding also accepts the letters `W X Y Z` (values 22 to 25) as GNU does, unless **-i** is used, which drops them.

--base16
: Upper-case hexadecimal, two characters per byte, no padding. Decoding accepts lower case too. Wrap counts characters.

--base2msbf
: Eight `0`/`1` characters per byte, most significant bit first.

--base2lsbf
: Eight `0`/`1` characters per byte, least significant bit first.

--z85
: ZeroMQ Z85 (ZeroMQ spec 32): base 85, 4 bytes become 5 characters, alphabet `0-9 a-z A-Z . - : + = ^ ! / * ? & < > ( ) [ ] { } @ % $ #`. Input to encode must be a multiple of 4 bytes, or the run fails with `invalid input (length must be multiple of 4 characters)`; the whole input is held in memory.

--base58
: Base58 (Bitcoin alphabet `123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz`, no `0 O I l`). The input is treated as one big number; each leading zero byte is written as a leading `1`. The whole input is held in memory and the time grows with the square of its length, so it is meant for short values such as keys and addresses. Decoding writes nothing unless the whole input is valid; `=` is not part of the alphabet. No padding.

Exactly one encoding is selected. If several are given the last one wins. With none, `missing encoding type`.

-d, --decode
: Decode instead of encode. Input is text in the chosen encoding; output is the original bytes, written to standard output as they are decoded (possibly before an error is detected later in the input). Line breaks (`\n`) in the input are always skipped.

-i, --ignore-garbage
: When decoding, silently discard characters that are not in the encoding's alphabet instead of failing. The padding character `=` is never discarded, and a carriage return, space or tab counts as garbage (so without **-i**, text with CRLF line ends or spaces is rejected). Has no effect when encoding.

-w, --wrap=COLS
: When encoding, insert a newline after every COLS output characters (default 76). `0` disables wrapping, and then no trailing newline is written at all. Otherwise non-empty encoded output ends with a newline; empty input gives empty output. COLS must be a non-negative integer (`invalid wrap size: 'x'` otherwise). Attached (`-w20`, `--wrap=20`) and separate (`-w 20`) forms work. Ignored when decoding.

--json-in
: Take the file name from a JSON record on standard input instead of an operand, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. At most one record is accepted (`--json-in: 2 records, but basenc takes at most 1 file name(s)`). Nothing is read as JSON without this option. Not in GNU.

--help
: Print usage to standard output, exit 0.

--version
: Print `basenc (util-core) 0.6.3` and exit 0.

Option interactions

- **-d** selects decoding; **-w** is then ignored and **-i** applies. Without **-d**, **-i** is ignored.
- Only one FILE is accepted: a second operand gives `extra operand 'FILE'`.

# OPERANDS

FILE
: The file to encode or decode; at most one. `-` is standard input.

# INPUT

Any bytes when encoding, read in 64 KiB chunks (**--z85** and **--base58** read everything first). When decoding, text in the selected alphabet. Decoding is incremental: complete groups ("quanta") are written as soon as they are valid, and when a group is invalid the bytes that could be decoded from it are written before `invalid input` is reported. Missing `=` padding at the very end of input is accepted when the leftover bits are zero.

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

Pick an encoding (exactly one is required):

    $ printf 'hello' | basenc --base64url
    aGVsbG8=
    $ printf 'hello' | basenc --base32hex
    D1IMOR3F
    $ printf 'hello' | basenc --base16
    68656C6C6F
    $ printf 'hello' | basenc --base2msbf
    0110100001100101011011000110110001101111
    $ printf 'hello' | basenc --base2lsbf
    0001011010100110001101100011011011110110
    $ printf 'hell' | basenc --z85
    xK#0@
    $ printf 'hello' | basenc --base58
    Cn8eVZg

Decode:

    $ printf 'Cn8eVZg' | basenc --base58 -d
    hello
    $ printf '68656c6C6f' | basenc --base16 -d
    hello
    $ printf '01101000' | basenc --base2msbf -d
    h

Wrap and no wrap:

    $ printf 'hello' | basenc --base16 -w 4
    6865
    6C6C
    6F

Leading zero bytes become leading `1` characters in base58:

    $ printf '\0\0hello' | basenc --base58
    11Cn8eVZg

Z85 needs a multiple of 4 bytes:

    $ printf 'hello' | basenc --z85
    basenc: invalid input (length must be multiple of 4 characters)

No encoding chosen:

    $ printf 'hello' | basenc
    basenc: missing encoding type
    Try 'basenc --help' for more information.

# DIAGNOSTICS

basenc: invalid input
: Decoding hit a character or group that is not valid. Causes: the wrong encoding, a truncated or corrupted file, a space or carriage return in the text (use **-i**, or `tr -d '\r '` first), missing `=` padding with nonzero trailing bits. Bytes decoded before the fault were already written, so do not trust partial output. Exit 1.

basenc: invalid wrap size: 'x'
: **-w** needs a non-negative integer.

basenc: nonexist: No such file or directory
: Input file cannot be opened (also Permission denied). Exit 1.

basenc: read error: Is a directory
: A directory was given.

basenc: extra operand 'f1'
: Only one FILE. Followed by `Try 'basenc --help' for more information.`

basenc: option requires an argument -- 'w'
: Also `invalid option -- 'x'` and `unrecognized option '--bogus'`: usage errors, exit 1.


# SECURITY CONSIDERATIONS

Encoding is not encryption: anyone can reverse it. Do not treat encoded secrets as protected. Decoded output may contain any bytes, including terminal escape sequences; do not print untrusted decoded data to a terminal.

# RESOURCE USAGE

Constant memory and linear time, except where noted in the options.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/basenc --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "basenc invocation" (`info '(coreutils) basenc invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/basenc-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), basenc, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/basenc.html. RFC 4648 sections 4 to 8; ZeroMQ spec 32/Z85. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_basenc.sh`).

See docs/compatibility/basenc.md for details.

# LIMITATIONS

- `--help` is shorter than GNU's.
- Block sizes for partial output on malformed large inputs follow GNU 9.7 observations for small inputs; inputs much larger than 64 KiB with errors in the middle are not tested.
- `--base58` and `--z85` read the whole input into memory; `--base58` is quadratic.
- `--base58` is an extension: GNU basenc has no base58.

# TROUBLESHOOTING

Decoding fails on data copied from an email or web page.
: Line endings may be CRLF or the text may contain spaces; `basenc -di` drops them.

The decoded file differs from the original by a trailing newline.
: `echo` adds a newline to the data; use `printf`. `-w 0` produces no final newline.

# SEE ALSO

base64(1), base32(1), docs/compatibility/basenc.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.3.
