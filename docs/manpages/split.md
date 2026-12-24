# NAME

split - split a file into pieces (by lines, bytes or number of chunks)

# SYNOPSIS

    split [OPTION]... [FILE [PREFIX]]
    split --help | --version

# DESCRIPTION

split cuts FILE (or standard input) into several output files named PREFIXaa, PREFIXab, ... (default PREFIX `x`, so `xaa`, `xab`, ...). By default every piece has 1000 lines. Pieces can instead be defined by size in bytes (-b), by whole lines up to a byte limit (-C), by line count (-l), or the input can be divided into a given number of pieces (-n), including pieces written to standard output or to a command (--filter). Reassemble the pieces with `cat xaa xab ... > original` (the shell sorts the names correctly).

split never alters its input. It does create files in the current directory (or wherever PREFIX points), and overwrites existing files of the same names without asking.

```text
        +--> PREFIXaa  (first piece)
 FILE --+--> PREFIXab
        +--> PREFIXac ...           suffix: aa..zz, then zaa.. (grows)
 -d: 00..99, then 9000.. ; -x: hex
```

# CONVENTIONS

SIZE is a number with an optional suffix: b (512), K (1024), M, G, T, P, E, Z, Y, R, Q, or kB, MB, GB ... for powers of 1000. N is a plain integer. FILE `-` or no FILE is standard input. `--` ends options. Without a PREFIX operand the default is `x`.

# OPTIONS

-l, --lines=N, -N
: Lines per output file (default 1000). The obsolete `-N` (for example `split -2`) is the same. A line is terminated by newline, or by the -t separator.

-b, --bytes=SIZE
: Bytes per output file. A piece may end in the middle of a line or character.

-C, --line-bytes=SIZE
: At most SIZE bytes of whole records per file: lines are never split unless one is longer than SIZE.

-n, --number=CHUNKS
: Split into CHUNKS pieces. Forms: `N` N pieces by bytes (equal size, the last may be shorter), `K/N` write only piece K of N to standard output, `l/N` N pieces by lines without splitting a line (by size), `l/K/N` the K-th of those to standard output, `r/N` round-robin distribution of lines over N pieces, `r/K/N` the K-th round-robin piece to standard output. For input that is not a regular file of known size, split first copies it to a temporary file in `$TMPDIR` (default /tmp), as large as the input (a pipe of up to 128 KiB is held in memory).

-a, --suffix-length=N
: Suffix length (0 = automatic: starts at 2 and grows as needed; the default). With a fixed length, running out of names is an error (`split: output file suffixes exhausted`) after the pieces already written.

-d, -x, --numeric-suffixes[=FROM], --hex-suffixes[=FROM]
: Numeric (`-d`) or hexadecimal (`-x`) suffixes starting at FROM (default 0) instead of letters. When numeric names run out, the length grows by a digit (`d_98 d_99 d_9000 d_9001`).

--additional-suffix=SUFFIX
: Append to every name (`--additional-suffix=.txt` gives `q_aa.txt`). SUFFIX may not contain a slash.

-e, --elide-empty-files
: With -n, do not create empty files.

-t, --separator=SEP
: Record separator (default newline) for -l, -C, -n l/ and -n r/; `-t '\0'` is NUL. The separator stays at the end of its piece. May be given once.

--filter=COMMAND
: Pipe each piece to `$SHELL -c COMMAND` with $FILE set to what the piece's name would be, instead of writing the file (default shell `/bin/sh`). A command that fails ends split with its status: `split: with FILE=ff_aa, exit 3 from command: exit 3`; a command that closes its input early is ignored (broken pipe). Cannot be combined with -n K/N.

-u, --unbuffered
: Write immediately (-n r/...) instead of in buffered blocks.

--verbose
: Report each file created on standard output: `creating file 'p_00'`.

--help, --version
: Print help or version and exit.

Option interactions and precedence

Only one of -l, -b, -C and -n may be chosen: `split: cannot split in more than one way`. With `-n` the suffix is made long enough for the number of pieces when -a is not given; a -a that is too small is an error (`split: the suffix length needs to be at least 2`). `-d` and `-x` replace each other. `--filter` cannot be mixed with an output to standard output (K/N forms).

```text
 -l N    N lines per piece                 -n N     N pieces, equal bytes
 -b SIZE SIZE bytes per piece              -n l/N   N pieces, whole lines
 -C SIZE <= SIZE bytes, whole lines        -n r/N   lines dealt round-robin
```

# OPERANDS

FILE
: The input; `-` is standard input. The input file is never overwritten: if a piece would have the name of the input, split stops with `split: 'xab' would overwrite input; aborting` (status 1; pieces made before that stay).

PREFIX
: Prefix of every output name, including any directory (`out/part_`). The directory must exist. Default `x`.

# INPUT

Arbitrary bytes. Standard input is read to the end. For `-n` forms that need the size, a pipe is spooled first (see TMPDIR).

# OUTPUT

Standard output
: Normally nothing (with --verbose the created names). For `-n K/N` the K-th piece.

Standard error
: Diagnostics prefixed `split: `.

Files
: PREFIXaa, PREFIXab, ... with mode 0666 minus umask, written in order. When the input ends, the last piece may be shorter. An empty input creates no file (except with -n N, which creates N empty files unless -e is given).

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. |
| 1 | An error occurred: bad option or value, unreadable input, unwritable output, suffixes exhausted. A --filter command failure gives that command's status. Pieces already written stay. |

# ENVIRONMENT

SHELL
: The shell that runs `--filter` commands (default `/bin/sh`).

TMPDIR
: Where `-n` copies input whose size it cannot ask for, such as a pipe of more than 128 KiB (default `/tmp`). The copy is as large as the input.

Locale variables are ignored; behaviour is that of the C locale.

# FILES

PREFIXaa, PREFIXab, ...
: The pieces, created or truncated in the current directory (or the PREFIX directory).

# EXAMPLES

Split 25 numbered lines into pieces of 10 lines (xaa xab xac of 10, 10 and 5 lines):

    $ seq 1 25 > in.txt
    $ split -l 10 in.txt
    $ wc -l xa?
    10 xaa
    10 xab
     5 xac
    25 total

Numeric suffixes and a prefix, with a report:

    $ split -l 10 -d --verbose in.txt p_
    creating file 'p_00'
    creating file 'p_01'
    creating file 'p_02'

Bytes: pieces of 20 bytes; cut a large file into 100 MB pieces and put it back together:

    split -b 100MB big.iso big.iso.part-
    cat big.iso.part-* > restored.iso

Three equal pieces by bytes (22 bytes each here) and by lines:

    $ split -n 3 in.txt n_ ; wc -c n_*
    22 n_aa
    22 n_ab
    22 n_ac
    66 total
    $ split -n l/3 in.txt L_ ; wc -l L_*
    11 L_aa
     7 L_ab
     7 L_ac
    25 total

Only the second of three byte pieces, on standard output:

    split -n 2/3 in.txt

Round robin, two pieces, interleaved by line:

    split -n r/2 in.txt R_

Compress each piece as it is made (`$FILE` is the would-be file name):

    split -l 5 --filter='gzip > $FILE.gz' in.txt g_

Process each piece with a command and no files at all:

    $ seq 1 3 | split -l 1 --filter='cat; echo --' -
    1
    --
    2
    --
    3
    --

Whole lines up to 10 bytes, and a suffix:

    split -C 10 in.txt C_
    split -l 2 --additional-suffix=.txt -a 2 in.txt q_

# DIAGNOSTICS

split: invalid number of lines: '0' / invalid number of bytes: '0' / invalid number of chunks: '0'
: The count must be a positive number. (For -C the text says lines, as GNU does.)

split: cannot open 'FILE' for reading: No such file or directory
: The input cannot be read. Status 1.

split: PREFIXaa: No such file or directory
: The directory of PREFIX does not exist or is not writable; a failed piece stops split.

split: output file suffixes exhausted
: With `-a N` fixed, more pieces were needed than N characters can name (26^N, or 10^N with -d). Raise -a or use 0 (automatic).

split: cannot split in more than one way
: Two of -l, -b, -C, -n were given.

split: invalid chunk number: '4'
: In `-n K/N` K must be between 1 and N (the same for `invalid number of chunks`).

split: with FILE=NAME, exit N from command: exit N
: A --filter command failed; its exit status becomes split's.

split: extra operand 'b'
: More than the FILE and PREFIX operands.

split: 'FILE' would overwrite input; aborting
: A piece would be written to the file being read. Choose another PREFIX or directory.

split: invalid suffix '/x', contains directory separator
: --additional-suffix may not contain a slash.

split: --filter does not process a chunk extracted to stdout
: --filter was combined with `-n K/N`.

# TROUBLESHOOTING

Existing files were overwritten
: split truncates PREFIX* names without asking. Use a fresh directory or a distinctive prefix.

The pieces sort wrongly
: Names grow in a way that keeps `ls` order for letters (`zaa` after `yz`); numeric names with a fixed -a can exhaust. Use the shell glob `PREFIX*` in order.

-n with a pipe uses a lot of disk space
: The input is first copied to `$TMPDIR`. Set TMPDIR to a large disk, or write the stream to a file first.

Lines were cut in the middle
: -b ignores lines. Use -l, -C or -n l/N.

# SEE ALSO

csplit(1), cat(1), head(1), tail(1), dd(1), gzip(1), docs/compatibility/split.md, docs/architecture.md

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/split --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "split invocation" (`info '(coreutils) split invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/split-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), split, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/split.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_split.sh`).

See docs/compatibility/split.md for details.

# LIMITATIONS

- `--hex-suffixes=FROM` is implemented as documented; GNU 9.7 itself produces garbage names (`xf:`, `xfC`...) for it, so it is not tested.
- With `-n l/N` or `r/N` where N exceeds the input size GNU keeps creating files until the suffixes run out; we stop at N.
- `--help` omits the "GNU coreutils online help" footer.

# VERSION

This manual describes util-core 0.7.0.
