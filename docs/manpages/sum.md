# NAME

sum - print BSD or System V checksums and block counts of files (16-bit legacy checksum)

# SYNOPSIS

    sum [-r | -s | --sysv] [FILE]...
    sum --json [-r | -s] [FILE]...
    sum --json-in [-r | -s]
    sum --help | --version

# DESCRIPTION

sum prints a 16-bit checksum and a size in blocks for each FILE, or for standard input. It is the old Unix checksum utility, kept for compatibility with scripts and with files documented by their `sum` output. Two historic algorithms are offered: the BSD one (default) and the System V one.

These checksums are weak. They catch accidental changes such as a few flipped bytes but miss reordered data, and they are trivial to forge. For anything else use cksum(1) (CRC-32), or a digest such as sha256sum(1) or b2sum(1). sum cannot verify a list; it only prints.

# CONVENTIONS

FILE of **-** is standard input; so is no FILE at all. **--** ends options. Short options may be combined (`-rs`). Long options may be abbreviated (`--sy`).

# OPTIONS

-r
: BSD algorithm, the default: a 16-bit rotate-right-and-add checksum, block count in 1024-byte units. Output `CCCCC BBBBB` with the checksum zero-padded to 5 digits and the block count right-aligned in width 5.

-s, --sysv
: System V algorithm: the sum of all bytes folded to 16 bits, block count in 512-byte units. Output `C B` with plain numbers, no padding.

If both **-r** and **-s** appear the last one wins.

--json
: One JSON object per file: `{"path":"a.txt","algorithm":"bsd","checksum":36979,"blocks":1}`. `path` is the operand as given (null for standard input, including an operand `-`); `path_bytes` (hex) follows when the name is not valid UTF-8; `algorithm` is `"bsd"` or `"sysv"`; `checksum` and `blocks` are numbers. A file that cannot be read gets a diagnostic on standard error and no object. Not in GNU sum.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file (read as `./-`), not standard input. Nothing is read as JSON without this option. Not in GNU.

--help, --version
: Print usage or `sum (util-core) 0.6.3` to standard output; exit 0.

# OPERANDS

FILE
: Zero or more files. Each is read completely. An unreadable file produces a diagnostic and exit status 1 but does not stop the others. A directory gives `Is a directory`.

# INPUT

Arbitrary bytes. Standard input is read to EOF. Constant memory (64 KiB buffer).

# OUTPUT

Standard output: one line per file, `SUM BLOCKS NAME`.

    BSD  (-r):  00012     3 NAME     SUM in 5 digits, BLOCKS width 5, 1024-byte blocks
    SysV (-s):  12 3 NAME            plain numbers, 512-byte blocks

BLOCKS is the size rounded up: 0 bytes is 0 blocks, 1 to 1024 bytes is 1 BSD block. The NAME is printed when at least one FILE operand is given, exactly as written (including `-` for standard input); with no operand it is omitted (`sum < a.txt` prints `36979     1`). Names are not escaped.

Standard error: `sum: NAME: reason` for each failure.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | All inputs were read. |
| 1 | An input could not be opened or read, an option is invalid, or output failed. |

# ENVIRONMENT

None; locale is ignored.

# EXAMPLES

Default (BSD) and System V:

    $ sum a.txt
    36979     1 a.txt
    $ sum -s a.txt
    542 1 a.txt

From standard input (no name printed):

    $ sum < a.txt
    36979     1

Several inputs, including standard input:

    $ sum - a.txt < /dev/null
    00000     0 -
    36979     1 a.txt

Block rounding (2048 zero bytes = 2 BSD blocks, 2049 bytes = 5 SysV blocks):

    $ head -c 2048 /dev/zero | sum
    00000     2
    $ head -c 2049 /dev/zero | sum -s
    0 5

JSON, and names from `ls --json`:

    $ sum --json a.txt
    {"path":"a.txt","algorithm":"bsd","checksum":36979,"blocks":1}
    $ ls --json | sum --json-in

Compare directory trees with a stronger sum instead:

    find . -type f -exec sha256sum {} +

# DIAGNOSTICS

sum: nonexist: No such file or directory
: No such file; exit 1, remaining files still processed.

sum: .: Is a directory
: Directories cannot be summed.

sum: invalid option -- 'x' / sum: unrecognized option '--bogus'
: Followed by `Try 'sum --help' for more information.` Exit 1.

sum: option '--sysv' doesn't allow an argument
: Remove the `=VALUE`.

# SECURITY CONSIDERATIONS

Not suitable for integrity against an attacker; forging a matching value is trivial.

# RESOURCE USAGE

Constant memory, linear time.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/sum --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "sum invocation" (`info '(coreutils) sum invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/sum-invocation.html). POSIX does not specify this utility. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_sum.sh`).

See docs/compatibility/sum.md for details.

# LIMITATIONS

- No check mode and no checksum list format.
- **-r** and **-s** are the only algorithms; GNU sum has the same two.

# TROUBLESHOOTING

The number differs from another system's sum.
: Check -r versus -s (the two algorithms and block sizes differ; some systems default to System V). BSD pads with zeros, System V does not.

# SEE ALSO

cksum(1), md5sum(1), sha256sum(1), b2sum(1), docs/compatibility/sum.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.3.
