# NAME

od - dump files in octal and other formats

# SYNOPSIS

    od [OPTION]... [FILE]...
    od [-abcdfilosx]... [FILE] [[+]OFFSET[b]]
    od --traditional [OPTION]... [FILE] [[+]OFFSET[b] [[+]LABEL[b]]]
    od --help | --version

# DESCRIPTION

**od** ("octal dump") prints the bytes of its input in a readable form: as octal, hexadecimal, decimal, characters, named control characters, or floating-point numbers, with an offset at the start of each line. It is the standard tool for "hex dump", "inspect binary file", "show hidden characters", "see what bytes are in a file", "check line endings", "dump as hex", "view NUL bytes" and "convert bytes to numbers". The default output is 16-bit words in octal.

Several formats can be shown for the same data by repeating **-t**. Each output line holds a fixed number of input bytes (16 by default, **-w**). Runs of identical lines are replaced by a single `*` line unless **-v** is given.

    offset   bytes shown as --format words                      end offset
    0000000  H e l l o ,   W o r l d ! \n 001 377       (-c, 16 bytes/line)
    0000020  \n
    0000021                                           <- final total offset

    FILE... --concatenate--> skip -j --> read at most -N --> split into lines
         of -w bytes --> one row per -t type --> '*' for repeated lines

# CONVENTIONS

BYTES is a number: decimal, `0x` hexadecimal, or a leading `0` for octal, optionally followed by a multiplier suffix: `b` (512), `KB` (1000), `K` (1024), `MB`, `M`, `GB`, `G`, and larger. The byte count may be bigger than the input. Offsets in the address column use the radix of **-A** (default octal, 7 digits). `-` as a FILE is standard input. `--` ends options. Long options may be abbreviated.

# OPTIONS

## Selecting input

-j, --skip-bytes=BYTES
: Skip BYTES of input before dumping (across all files, treated as one stream). Skipping past the end: `od: cannot skip past end of combined input`, exit 1. Output offsets start at the skipped position.

-N, --read-bytes=BYTES
: Dump at most BYTES bytes, reading no further, so a following command sharing standard input sees the rest. `-N0` prints only the final offset line. BYTES for **-j**, **-N** and **-S** may be decimal, octal or hexadecimal and take the suffixes `b` (512), `k`/`K`, `M`, `G`, ... (powers of 1024, also `KiB`) and `kB`, `MB`, ... (powers of 1000).

## Output format

-A, --address-radix=RADIX
: Radix of the offset column: `d` decimal, `o` octal (default), `x` hexadecimal, `n` none (no offset column, no `*`-line offset). Anything else: `invalid output address radix 'q'; it must be one character from [doxn]`.

-t, --format=TYPE
: Select an output type; may be given several times, each producing its own row (data repeated per row). TYPE is a letter and an optional size:

  | Letter | Meaning | Sizes |
  |---|---|---|
  | `a` | named ASCII character (nul, soh, ..., sp, del), high bit ignored | |
  | `c` | printable character or C escape (`\n`, `\t`, octal `001`, `377`) | |
  | `d` | signed decimal | 1, 2, 4, 8 or C, S, I, L |
  | `u` | unsigned decimal | 1, 2, 4, 8 or C, S, I, L |
  | `o` | octal | 1, 2, 4, 8 or C, S, I, L |
  | `x` | hexadecimal | 1, 2, 4, 8 or C, S, I, L |
  | `f` | floating point | 4, 8, 16 or F, D, L |

  Size letters: C char, S short (2), I int (4), L long (8); F float, D double, L long double. Without a size, `d u o x` use 4 bytes (an `int`) and `f` uses 8 bytes (a double). A trailing `z` appends a `>text<` column with the printable form of the line's bytes. Bad types: `invalid type string 'x3'` followed by `this system doesn't provide a 3-byte integral type`, or `invalid character 'y' in type string 'y'`.

-a
: Same as `-t a`.

-b
: Same as `-t o1` (octal bytes).

-c
: Same as `-t c`.

-d
: Same as `-t u2` (unsigned decimal, 2-byte words).

-f
: Same as `-t fF` (4-byte floats).

-i
: Same as `-t dI` (signed decimal ints).

-l
: Same as `-t dL` (signed decimal longs).

-o
: Same as `-t o2`; this is also what `od` does when no format is given.

-s
: Same as `-t d2` (signed decimal shorts).

-x
: Same as `-t x2` (hexadecimal 2-byte words).

-B, -D, -e, -F, -h, -H, -I, -L, -O, -X
: Traditional spellings of `-t o2`, `u4`, `f8`, `f8`, `x2`, `x4`, `dL`, `dL`, `o4` and `x4`.

-w[BYTES], --width[=BYTES]
: Bytes per output line: default 16. With **-w** and no number, 32. A multiple of the element size should be used; an invalid width gives `warning: invalid width N; using M instead`. `-w0` is an error (`invalid -w argument '0'`; GNU aborts).

-v, --output-duplicates
: Print every line. Without it, a line identical to the one before it is replaced by one `*` line, and the next different line follows.

-S BYTES, --strings[=BYTES]
: The short form requires BYTES (`-S3`); the long form defaults to 3 without a value. Instead of a dump, print each run of at least BYTES printable characters ending in NUL, like `strings(1)`. Cannot be combined with **-t** or the letter formats (`no type may be specified when dumping strings`).

--endian=ORDER
: Byte order of multi-byte elements: `big` or `little`. Default: this machine's own order (little-endian on x86 and ARM Linux). Anything else lists the valid arguments.

--traditional
: Accept the obsolete `OFFSET [LABEL]` operands (see OPERANDS). Without it, only a final operand beginning with `+`, or a final all-digit operand when two operands are given, is taken as an offset.

--help, --version
: Print help or version, exit 0, to standard output.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

## Option interactions and precedence

* With no format option, the format is `-t o2` (octal 2-byte words).
* **-t** and the single-letter formats add up in the order given; each yields one row per input line.
* **-j** counts across all files as a single stream; **-N** then limits the rest.
* **-A n** removes the offset column, so output is just the data.
* **-v** only matters for repeated lines; **-S** replaces the dump entirely.

# OPERANDS

FILE
: Files to read, concatenated as one stream; `-` or none is standard input. A missing file: `od: nosuch: No such file or directory`, exit 1, but already read data is dumped first.

OFFSET[b], LABEL (traditional)
: With **--traditional**, a second operand (or the second and third when three are given) is a start offset in octal digits (a `0x` prefix gives hexadecimal; a trailing `b` multiplies by 512 and `B` by 1024; a leading `+` is allowed; the POSIX decimal form with a trailing `.` is not accepted) and a third a pseudo-address label. Without **--traditional**, a final operand starting with `+` (or a digit string as second operand) is taken as an offset instead of a file. More than one file with **--traditional** gives `compatibility mode supports at most one file`.

# INPUT

Binary input of any size, read sequentially; nothing is interpreted by locale. Multibyte characters are not decoded: `-c` shows each byte. A final partial element (for example the last odd byte with 2-byte words) is padded with zero bytes.

# OUTPUT

Standard output
: One line per `-w` bytes per type: the offset (radix **-A**), then the values separated by spaces and right-aligned to a column width that depends on the type. A final line with the total offset ends the dump (except with **-A n**). The `*` line replaces repeated lines.

Standard error
: `od:` diagnostics.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | Usage error, unreadable file (the other files are still dumped), skip past the end, or write error. |

# ENVIRONMENT

None. Locale variables are ignored (C locale).

# EXAMPLES

Run with `bin` holding `Hello, World!`, a newline, byte 001 and byte 377, and a newline (17 bytes).

Default octal words:

    $ od bin
    0000000 062510 066154 026157 053440 071157 062154 005041 177401
    0000020 000012
    0000021

Show characters (find hidden control characters and line endings):

    $ od -c bin
    0000000   H   e   l   l   o   ,       W   o   r   l   d   !  \n 001 377
    0000020  \n
    0000021

Hexadecimal bytes with the printable text, hex offsets:

    $ od -A x -t x1z bin
    000000 48 65 6c 6c 6f 2c 20 57 6f 72 6c 64 21 0a 01 ff  >Hello, World!...<
    000010 0a                                               >.<
    000011

Plain values without offsets, limited, with skip:

    $ od -An -tu1 -N4 bin
      72 101 108 108
    $ od -j 7 -N 5 -c bin
    0000007   W   o   r   l   d
    0000014

Named characters (`nl`, `soh`, `del`):

    $ od -a bin | head -1
    0000000   H   e   l   l   o   ,  sp   W   o   r   l   d   !  nl soh del

Byte order and words:

    $ od -t x4 --endian=big bin | head -1
    0000000 48656c6c 6f2c2057 6f726c64 210a01ff
    $ od -t x4 --endian=little bin | head -1
    0000000 6c6c6548 57202c6f 646c726f ff010a21

Repeated data (`*` suppression), and showing everything:

    $ head -c 64 /dev/zero > z
    $ od z
    0000000 000000 000000 000000 000000 000000 000000 000000 000000
    *
    0000100
    $ od -v z | tail -3
    0000040 000000 000000 000000 000000 000000 000000 000000 000000
    0000060 000000 000000 000000 000000 000000 000000 000000 000000
    0000100

Several formats at once, and line width:

    $ od -t x1 -t c bin | head -4
    0000000  48  65  6c  6c  6f  2c  20  57  6f  72  6c  64  21  0a  01  ff
              H   e   l   l   o   ,       W   o   r   l   d   !  \n 001 377
    0000020  0a
             \n
    $ od -w4 -tx1 bin | head -2
    0000000 48 65 6c 6c
    0000004 6f 2c 20 57

Find strings in a binary:

    printf 'ab\0cdefg\0hi\0' | od -S3 -A n          # cdefg

Dump a block device header or a downloaded file (read only):

    od -A x -t x1z -N 512 firmware.bin

Skip with the traditional offset operand:

    od --traditional bin 4        # same as -j 4 (octal offset)

# DIAGNOSTICS

od: nosuch: No such file or directory
: File missing or unreadable (also `Permission denied`, `Is a directory`). Exit 1.

od: cannot skip past end of combined input
: **-j** (or an offset operand) is beyond the total size of the files.

od: invalid -N argument 'x'; invalid -j argument; invalid -w argument '0'; invalid -S argument
: Not a number, or a suffix that is not recognised. Use digits with `b`, `K`, `KB`, `M`, ...

od: invalid output address radix 'q'; it must be one character from [doxn]
: **-A** takes d, o, x or n.

od: invalid type string 'x3'; this system doesn't provide a 3-byte integral type
: Use 1, 2, 4 or 8 (or C/S/I/L).

od: invalid character 'y' in type string 'y'
: Unknown type letter: use a c d f o u x.

od: invalid argument 'big2' for '--endian'
: Followed by the valid list (little, big).

od: no type may be specified when dumping strings
: **-S** conflicts with **-t**/**-a** etc.

od: extra operand 'X'; compatibility mode supports at most one file
: With **--traditional** more than one file.

od: warning: invalid width N; using M instead
: **-w** is not a multiple of the element size.

# CAVEATS

* The default 2-byte octal words are byte-order dependent. Use `-t x1`, `-t o1` or **-c** for portable byte-wise dumps, or **--endian**.
* An offset operand that looks like a file (`+4` as the *first* of two operands) is a file name.
* With `-t f`, bytes are reinterpreted as IEEE numbers, so text input shows nonsense values.
* The `*` line hides repeated data; use **-v** when diffing dumps.
* `od` reads all of its input unless **-N** is given: do not point it at an endless device without **-N** and a time limit.

# TROUBLESHOOTING

Offsets look wrong (octal)
: The default radix is octal; use `-A x` or `-A d`.

Hex dump looks byte-swapped
: Multi-byte words use host order. Use `-t x1` or **--endian**.

Strange `<9B>`-style characters do not appear
: od prints bytes as-is; `-c` shows non-printable bytes as 3-digit octal.

`od: cannot skip past end of combined input`
: The file is shorter than **-j**. Check size with `wc -c`.

# SEE ALSO

hexdump(1), xxd(1), cat(1) (**-A**, **-v**), strings(1), cmp(1), docs/compatibility/od.md, docs/architecture.md

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/od --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "od invocation" (`info '(coreutils) od invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/od-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), od, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/od.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_od.sh`).

See docs/compatibility/od.md for details.

# LIMITATIONS

- x87 pseudo-denormal encodings (exponent 0, integer bit 1, non-zero fraction) are printed differently from glibc.
- `-w0` aborts GNU od; here it is an error.
- Multibyte characters are not interpreted.
- `--help` omits the "GNU coreutils online help" footer.


# VERSION

This manual describes util-core 0.6.3.
