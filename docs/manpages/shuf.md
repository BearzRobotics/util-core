# NAME

shuf - generate random permutations of lines, numbers or arguments

# SYNOPSIS

    shuf [OPTION]... [FILE]
    shuf -e [OPTION]... [ARG]...
    shuf -i LO-HI [OPTION]...
    shuf --help | --version

# DESCRIPTION

**shuf** writes the lines of its input in random order. It is the tool for "shuffle a file", "randomize lines", "pick a random line", "random sample of N lines", "random number in a range", "choose a random item from a list" and "bootstrap sample with replacement". The input is one of three sources:

* a FILE, or standard input when FILE is absent or `-` (each line is an element);
* the command-line arguments themselves with **-e**;
* the integers LO through HI with **-i LO-HI**.

The result is a uniform random permutation (each ordering equally likely), or with **-n COUNT** a random sample of COUNT elements, or with **-r** a sequence drawn *with replacement*.

    FILE / stdin lines --+
    -e ARG ...         --+--> permute or sample --> stdout (or -o FILE)
    -i LO-HI           --+          ^
                                    |
                 system generator, or --random-source=FILE bytes

By default randomness comes from the system generator, so every run differs. With **--random-source=FILE** the output is a deterministic function of the bytes in FILE (the same bytes give the same output), which is useful for tests and reproducible samples.

# CONVENTIONS

LO and HI are non-negative decimal integers with LO <= HI (they must fit in 64 bits). COUNT is a non-negative decimal integer. `--` ends options (useful with **-e** when an element starts with `-`). Long options may be abbreviated.

# OPTIONS

-e, --echo
: Treat each command-line operand as one input line instead of reading a file. With no operands the output is empty. Cannot be combined with **-i**.

-i, --input-range=LO-HI
: Use the integers LO, LO+1, ..., HI as the input lines; no file is read and no operand is allowed. Giving **-i** twice is an error. `5-1`, `1-` and `3` are rejected.

-n, --head-count=COUNT
: Output at most COUNT lines. Several **-n** options: the smallest wins (`-n2 -n5` and `-n5 -n2` both print 2). `-n0` prints nothing. For a file larger than 8 MiB, shuf samples line by line instead of holding the whole file in memory.

-o, --output=FILE
: Write to FILE instead of standard output. The input is read completely before FILE is created or truncated, so FILE may be the input file (`shuf -o f f`). Two different **-o** are an error.

-r, --repeat
: Pick lines independently, so a line may appear several times. Without **-n** the output is endless (stop it with `head` or a signal). With nothing to choose from: `shuf: no lines to repeat`.

-z, --zero-terminated
: Lines are separated by NUL instead of newline, on input and output. A newline inside the input is then ordinary data and appears inside one element.

--random-source=FILE
: Read random bytes from FILE instead of the system generator. Only as many bytes as needed are consumed, in a fixed manner, so the output is reproducible and matches GNU shuf for the same file. If FILE is too short: `shuf: 'FILE': end of file` (exit 1). Two different sources are an error.

--help, --version
: Print help or version, exit 0, to standard output.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. At most 1 record are accepted. Nothing is read as JSON without this option. Not in GNU.

## Option interactions and precedence

* **-e** and **-i** are mutually exclusive (`cannot combine -e and -i options`).
* **-i** takes no operand; **-e** takes any number; otherwise at most one FILE (`extra operand`).
* **-n** limits the output of every mode, including **-r** (the way to bound a repeated draw).
* **-o** only changes the destination; diagnostics still go to standard error.

# OPERANDS

FILE
: Input file; `-` or none means standard input. A directory gives `shuf: read error: Is a directory`.

ARG
: With **-e**, one line each.

# INPUT

Lines end with newline (NUL with **-z**). A last line without a terminator is kept and gets one on output. Without **-n** the whole input is read into memory first; shuf cannot start output before it has seen all of it, so it blocks on a slow pipe until end of input.

# OUTPUT

Standard output
: The chosen elements, each followed by newline (NUL with **-z**). Nothing is written when the input is empty.

Standard error
: `shuf:` diagnostics.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success (including empty input). |
| 1 | Usage error, unreadable input or random source, cannot create the output file, no lines to repeat. |

# ENVIRONMENT

None. The system random generator is used when **--random-source** is absent.

# FILES

--random-source=FILE
: Any file or device, for example `/dev/urandom`, or a fixed file for reproducible output.

# EXAMPLES

Shuffle a file:

    shuf names.txt > shuffled.txt

Pick one random line, or a random sample of 5 lines:

    shuf -n 1 names.txt
    shuf -n 5 names.txt

Shuffle the numbers 1 to 5, and a random number from 1 to 100:

    $ shuf -i 1-5
    1 4 5 3 2     (one line each; order varies)
    $ shuf -i 1-100 -n 1

Choose among words on the command line:

    $ shuf -e red green blue -n 1

Draw with replacement (dice rolls):

    $ shuf -r -n 5 -i 1-6

Reproducible shuffle (the same seed gives the same output every time):

    head -c 100 /dev/zero > seed
    shuf --random-source=seed -i 1-6      # always 1 2 3 4 5 6 with an all-zero seed

Shuffle a file in place:

    shuf -o list.txt list.txt

Shuffle NUL-separated names:

    find . -type f -print0 | shuf -z | xargs -0 ls -ld

Elements that start with a dash:

    shuf -e -- -n a b

# DIAGNOSTICS

shuf: invalid input range: '5-1'
: **-i** needs `LO-HI` with LO <= HI. Also for values too large (`: Value too large for defined data type`).

shuf: invalid line count: 'x'
: **-n** needs a non-negative integer.

shuf: cannot combine -e and -i options
: Choose one source. Followed by `Try 'shuf --help' for more information.`

shuf: extra operand 'q'
: More than one FILE, or an operand together with **-i**.

shuf: multiple -i options specified / multiple output files specified / multiple random sources specified
: Each of these options may be given only once (with the same value for **-o**).

shuf: no lines to repeat
: **-r** with empty input.

shuf: nosuch: No such file or directory
: FILE missing or unreadable (the same form is used for **-o** and **--random-source** that cannot be opened). Exit 1.

shuf: 'FILE': end of file
: The **--random-source** has fewer bytes than the shuffle needed. Use a longer file.

shuf: read error: Is a directory
: A directory was given as input.

# CAVEATS

* Without **-n**, **-r** never ends. Always bound it or pipe into `head`.
* A reproducible **--random-source** is not secret; do not use a fixed or guessable file for anything security-related.
* A large input is loaded in memory (unless **-n** sampling applies), so shuffling a multi-gigabyte file needs matching RAM.
* **-z** with ordinary text files yields a single element.

# TROUBLESHOOTING

The same output every time
: You passed a constant **--random-source**.

`shuf -e` prints nothing
: No operands were given, or you used `--` incorrectly; **-e** takes the *remaining* operands as elements.

`shuf: end of file` with `/dev/null`
: `/dev/null` yields no bytes; use `/dev/urandom` or a seed file.

# SEE ALSO

sort(1) (**-R** shuffles but keeps equal lines together), seq(1), head(1), docs/compatibility/shuf.md, docs/architecture.md

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/shuf --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "shuf invocation" (`info '(coreutils) shuf invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/shuf-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), shuf, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/shuf.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_shuf.sh`).

See docs/compatibility/shuf.md for details.

# LIMITATIONS

- `--help` omits the "GNU coreutils online help" footer.


# VERSION

This manual describes util-core 0.7.0.
