# NAME

cmp - compare two files byte by byte (binary file comparison, first difference, list all differing bytes)

# SYNOPSIS

    cmp [OPTION]... FILE1 [FILE2 [SKIP1 [SKIP2]]]
    cmp --json-in [OPTION]...
    cmp --help | -v | --version

# DESCRIPTION

cmp compares two files byte by byte and reports the first place where they differ. It is the right tool for binary files, archives, images, firmware, disk images and anything else where "same or different, and where" matters more than a line-oriented edit script. For text that you want to see side by side or patch, use diff(1).

With no FILE2, or when a FILE is `-`, standard input is read. Giving `-` for both files compares standard input with itself and always succeeds. When the inputs are equal cmp prints nothing and exits 0. When they differ it prints one line naming both files, the byte number and the line number of the first difference (both counted from 1), and exits 1. When one input is a proper prefix of the other, cmp reports on standard error where the shorter one ended and exits 1.

SKIP1 and SKIP2 (or the -i option) give a number of bytes to skip at the start of each input before comparing. Byte and line numbers in the report are counted from the point after the skipped bytes.

If FILE1 and FILE2 are the same regular file (same device and inode, for instance a file and a symbolic link to it, with the same offsets) cmp does not read the data and reports "equal"; in the JSON report `bytes_compared` is then 0.

How the work flows:

```text
  FILE1 --skip SKIP1--+
                      +--> compare byte by byte --> first difference? --> stdout
  FILE2 --skip SKIP2--+     (at most LIMIT bytes)   (or all, with -l)
                                  |
                                  +--> one input ends first
                                       --> stderr "EOF on ..."
```

# CONVENTIONS

FILE `-` is standard input. Numbers for SKIP and LIMIT are decimal unless they start with `0x` (hexadecimal) or `0` (octal). Byte numbers and line numbers in reports start at 1. `--` ends option processing, so `cmp -- -odd-name other` compares a file called `-odd-name`.

# OPTIONS

-b, --print-bytes
: Also show the differing bytes: as octal and as a character (control characters as `^X`, bytes with the high bit set as `M-` followed by the same notation, so byte 0x80 is `M-^@`). With the first-difference output the word `char` becomes `byte`. `-c` and `--print-chars` are accepted as the same option.

-i SKIP, --ignore-initial=SKIP
: Skip the first SKIP bytes of both inputs.

-i SKIP1:SKIP2, --ignore-initial=SKIP1:SKIP2
: Skip the first SKIP1 bytes of FILE1 and the first SKIP2 bytes of FILE2. When skips are given more than once, or also as operands, the largest value for each file is used. Skipping more bytes than a file has leaves it empty, so two files that both end inside their skipped part compare equal.

-l, --verbose
: Print the byte number (decimal) and the two differing bytes (octal) of every difference, one per line, and go on to the end of the shorter input. The byte number column is as wide as the number of digits of the smaller file size. If one file is shorter, the `EOF on` message is written to standard error and the status is 1.

-n LIMIT, --bytes=LIMIT
: Compare at most LIMIT bytes (after skipping). `-n 0` compares nothing and succeeds. A negative or non-numeric LIMIT is rejected.

-s, --quiet, --silent
: Print nothing; only the exit status tells the result. Incompatible with -l. Open and read errors are also silent but still give status 2.

--json
: Print the result as one JSON object instead of text: `file1`, `file2`, `equal`, `bytes_compared`, `first_difference` (an object with `byte`, `line`, `byte1`, `byte2`, or null), `eof` (an object with `file`, `after_byte`, `line`, `partial_line`, or null) and, with -l, `difference_count` and the list `differences`. The exit status is unchanged. Refused with -b and -s. Not in GNU cmp.

--help
: Print a usage summary to standard output and exit 0.

-v, --version
: Print version information to standard output and exit 0.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

Option interactions and precedence

- `-l` and `-s` cannot be combined (`options -l and -s are incompatible`, status 2). `--json` cannot be combined with `-s` or `-b`.
- `-b` combines with `-l`: each line then shows the octal values with their character forms.
- Skips: the operands SKIP1 and SKIP2 and every `-i` act together; for each file the largest value wins. A single `-i N` or a lone SKIP1 applies to both files; give `SKIP1` and `SKIP2` (or `-i A:B`) to skip different amounts.
- Option letters can be abbreviated in their long form (`--ignore=4`, `--verb`) when unambiguous.
- Multiplier suffixes: `kB` 1000, `K` or `KiB` 1024, `MB` 1000000, `M` or `MiB` 1048576, then G, T, P, E, Z, Y (a suffix without digits means 1). A value too large for 64 bits is taken as the largest 64-bit number.

# OPERANDS

FILE1
: The first file, or `-` for standard input. Required (cmp with no operands says `missing operand after 'cmp'`).

FILE2
: The second file, or `-` for standard input. Default `-`, so `producer | cmp file` compares a file with a stream.

SKIP1, SKIP2
: Optional byte counts to skip, in the notation above. A third operand is SKIP1, a fourth is SKIP2; more are an error (`extra operand`).

# INPUT

Both inputs are read as raw bytes; there is no text mode, no encoding and no newline conversion, so CR LF and LF differ. Both are read as streams, so pipes and special files work, and cmp stops reading as soon as it has the answer (first difference without -l, or LIMIT bytes). Regular files may be of any size. A directory gives `cmp: DIR: Is a directory` and status 2.

Line numbers count the newline bytes (0x0A) seen so far plus one, so "line" is meaningful for text and merely a landmark for binary data.

# OUTPUT

Standard output

The first-difference line, `FILE1 FILE2 differ: char N, line L` (the word `byte` replaces `char` with -b, and with -b the line ends with `is OCT1 C1 OCT2 C2`), or with -l one line per differing byte: `N OCT1 OCT2`. With --json the single JSON object.

Standard error

The end-of-input report `cmp: EOF on FILE after byte N`, `cmp: EOF on FILE after byte N, line L`, `cmp: EOF on FILE after byte N, in line L` (the last line is incomplete, that is it lacks a newline) or `cmp: EOF on FILE which is empty`, plus all diagnostics. With -l the EOF message is written when the comparison ends, which can place it before earlier stdout lines on a terminal if stdout is buffered.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | The inputs are the same (for the compared region). |
| 1 | The inputs differ, or one ended before the other. |
| 2 | Trouble: an unreadable input, an invalid option or operand, or a write error. |

Even with -s, a missing or unreadable file gives 2. A write error on standard output (for example a full disk behind a redirection) gives 2 with `cmp: standard output: No space left on device`; with -s nothing is written, so that cannot happen.

# ENVIRONMENT

None are consulted for the comparison. Locale variables have no effect; cmp is byte oriented.

# FILES

The two named inputs, read only. cmp never writes to a file.

# EXAMPLES

Basic use

    $ printf 'one\ntwo\nthree\nfour\n' > a
    $ printf 'one\nTWO\nthree\nfour\nfive\n' > b
    $ cmp a b
    a b differ: char 5, line 2

Show the differing bytes

    $ cmp -b a b
    a b differ: byte 5, line 2 is 164 t 124 T

List every differing byte (octal values), with character forms

    $ cmp -lb a b
    cmp: EOF on 'a' after byte 19
     5 164 t    124 T
     6 167 w    127 W
     7 157 o    117 O

The three differing bytes are the "two" versus "TWO"; the message on standard error says a ended first because b has an extra line.

A file that is a prefix of another

    $ printf abc > p; printf abcdef > q
    $ cmp p q
    cmp: EOF on 'p' after byte 3, in line 1

Skip a header

    $ cmp -i 4 a b                # skip 4 bytes of each
    $ cmp a b 4 0                 # skip 4 bytes of a, none of b
    $ cmp -i 16:0 image.bin raw.bin   # image has a 16-byte header

Compare only the beginning

    $ cmp -n 3 a b                # first 3 bytes only: equal, status 0
    $ cmp -n 1M disk1.img disk2.img

Standard input

    $ producer | cmp - expected.bin
    $ tar cf - dir | cmp - dir.tar

Use in scripts (no output, only the status)

    if cmp -s old.conf new.conf; then
        echo unchanged
    else
        echo "changed or unreadable (status $?)"
    fi

Distinguish "differs" from "error"

    cmp -s a b; rc=$?
    case $rc in 0) echo same;; 1) echo differ;; *) echo "error $rc" >&2;; esac

JSON

    $ cmp --json a b
    {"file1":"a","file2":"b","equal":false,"bytes_compared":5,"first_difference":{"byte":5,"line":2,"byte1":116,"byte2":84},"eof":null}

Files from another command

    ls --json a b | cmp --json-in

# DIAGNOSTICS

cmp: nope: No such file or directory
: A named file does not exist; status 2. Check the spelling and the current directory (`ls -l`). With -s the message is suppressed but the status is still 2.

cmp: noperm: Permission denied
: No read permission. Status 2. Check `ls -l` and your user or group.

cmp: .: Is a directory
: cmp compares files, not directories. Use `diff -r` for directories. Status 2.

cmp: missing operand after 'cmp'
: No file name given. Followed by `cmp: Try 'cmp --help' for more information.` Status 2.

cmp: extra operand '3'
: More than four operands. Status 2.

cmp: options -l and -s are incompatible
: Pick one; status 2.

cmp: option --json is incompatible with -s
: Also with -b. Status 2.

cmp: invalid --bytes value 'x'
: LIMIT is not a number, is negative, or has a bad suffix. Status 2.

cmp: invalid --ignore-initial value 'zz'
: SKIP is not a number, or `-i` has more than one colon (`1:2:3`). Status 2.

cmp: invalid option -- 'z'
: Unknown option. Status 2.

cmp: EOF on 'p' after byte 3, in line 1
: Not an error in the usual sense: the files agree up to the end of `p` but are of different length. Status 1.

cmp: standard output: No space left on device
: Writing the report failed. Status 2.

# SECURITY CONSIDERATIONS

cmp only reads. It follows symbolic links given as operands. Comparing a secret file against guessed content with cmp reveals the first differing position, so do not expose its output to untrusted parties for secret data; use `cmp -s` when only equality matters. cmp is not a constant-time comparison.

# RESOURCE USAGE

Memory use is small and fixed for the text forms; with `--json -l` the list of differences is kept in memory until the report is written, so a huge number of differing bytes costs memory in proportion. Time is linear in the amount compared. Without -l, cmp stops at the first difference, so a difference near the start of huge files is fast to find.

# SIGNALS

No special handling. SIGINT or SIGTERM ends cmp with the usual signal status and nothing is left behind, since nothing is written.

# COMPATIBILITY

Standards

POSIX.1-2024 cmp; the GNU diffutils 3.12 options (-b, -i, -l, -n, -s, SKIP operands, multiplier suffixes) behave as in GNU cmp.

Stability guarantees

The text output and exit statuses are stable. The `--json` and `--json-in` forms are extensions of util-core.

# LIMITATIONS

The line number is a count of 0x0A bytes; there is no notion of other line terminators. When both operands are standard input the comparison is trivially equal.

# TROUBLESHOOTING

Everything differs at the first byte

You probably compared a text file with a CR LF version or with an encoded form; try `cmp -l a b | head` to see the bytes, or `diff --strip-trailing-cr`.

cmp reports EOF but the files look the same

One file has extra trailing bytes, often a final newline. `cmp -l a b` lists the bytes, and `tail -c 5 FILE | od -c` shows the end.

Status is 2 in a script that only wanted "different or not"

Status 2 means an error such as a missing file. Test for 1 explicitly, or check the file exists first.

Numbers look off after -i

Byte and line numbers are counted from the first compared byte, not from the start of the file. Add the skip to get the file offset.

# CAVEATS

Giving the same regular file twice (`cmp FILE FILE`, or a file and a link to it, with the same skips) succeeds without reading it.

# DIFFERENCES FROM GNU

None known in the text modes. `--json` and `--json-in` are extensions. Option names are matched by unambiguous prefix, as GNU does.

# SEE ALSO

diff(1), diff3(1), sdiff(1), od(1), docs/compatibility/cmp.md

# VERSION

This manual describes util-core 0.6.3.
