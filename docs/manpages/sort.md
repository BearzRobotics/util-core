# NAME

sort - sort, merge or check lines of text

# SYNOPSIS

    sort [OPTION]... [FILE]...
    sort [OPTION]... --files0-from=F
    sort --help | --version

# DESCRIPTION

**sort** puts lines in order. It reads every FILE (or standard input), splits the input into records (lines), compares them and writes the sorted concatenation to standard output or to the file named by **-o**. It can also check whether input is already sorted (**-c**, **-C**), merge several already-sorted files (**-m**), and remove duplicates (**-u**). People look for it as "sort lines", "order a file", "sort by column", "sort numerically", "uniq prerequisite", "dedupe sorted", "sort CSV by field".

Lines are compared by one or more *keys*. A key is a range of fields (**-k**) within the line; with no key the whole line is the key. Each key carries its own ordering flags (numeric, month, reverse, ...). Keys are tried in the order given. If all keys compare equal, the lines are compared bytewise as a *last resort*, unless **-s** (stable) or **-u** (unique) is given.

Comparison is always bytewise in the C locale. Locale variables (LC_ALL, LC_COLLATE, LANG) are ignored, so `a` sorts after `B` and non-ASCII bytes sort by value. This matches GNU sort run with `LC_ALL=C`.

# CONVENTIONS

*F* is a field number counted from 1. *C* is a character offset inside the field, also counted from 1. *OPTS* is a run of the single letters **b d f g h i M n R r V**. SIZE is a number with an optional suffix. `--` ends option processing; a lone `-` as FILE means standard input. Long options may be abbreviated to a unique prefix (an ambiguous prefix is an error).

# OPTIONS

## Ordering options

-b, --ignore-leading-blanks
: Skip leading blanks (space and TAB) when locating the start of a key. Without a key it affects the whole line. Needed when fields are separated by runs of blanks, because by default the separator blanks belong to the start of the next field (see FIELDS AND KEYS).

-d, --dictionary-order
: Consider only blanks and ASCII letters and digits. Punctuation is skipped, so `b-c` compares like `bc`.

-f, --ignore-case
: Fold lowercase to uppercase before comparing. ASCII only.

-i, --ignore-nonprinting
: Skip characters outside 0x20-0x7e (control characters and bytes 0x80-0xff). Has no effect together with **-d**, which is stricter.

-n, --numeric-sort
: Compare by the leading decimal number: optional blanks, optional `-`, digits with optional `.` fraction. No `+` sign, no exponent, no hex: `+5`, `0x10` and `1e2` read as 0, 0 and 1 respectively. Text that does not start with a number counts as 0 and then falls through to the last-resort comparison.

-g, --general-numeric-sort
: Compare by the leading number as a C `double`, so `+5`, `1e2` and `0x10` (16) are understood. Slower than **-n**. Text that is not a number sorts before all numbers (`abc` < `-3` < `5`).

-h, --human-numeric-sort
: Numbers with a unit suffix: `512`, `2K`, `3M`, `1G` (K, M, G, T, P, E, Z, Y, R, Q, powers of 1024). Compares the suffix first, then the number.

-M, --month-sort
: Compare the first three letters as a month name, case-insensitively: unknown < JAN < FEB < ... < DEC. Leading blanks are skipped.

-V, --version-sort
: Natural ordering of version numbers inside text: `a1.2 < a1.9 < a1.10`. Follows gnulib's filevercmp.

--sort=WORD
: Same as the matching letter. WORD is `general-numeric`, `human-numeric`, `month`, `numeric`, `random` or `version`, or any unique prefix. Anything else prints the list of valid arguments and exits 2.

-R, --random-sort
: Shuffle: lines are ordered by a hash of the key, so lines whose keys are equal stay together. For a shuffle that does not group equal lines use shuf(1).

--random-source=FILE
: Read the random seed (16 bytes are used) from FILE instead of the system generator. The same FILE gives the same order, byte for byte like GNU sort. Failures to open or read FILE are fatal.

-r, --reverse
: Reverse the comparison result. With **-k** keys that carry their own ordering letters, a global **-r** is applied only to the last-resort comparison (**--debug** says so), so put **r** inside the key (`-k2,2nr`) when you mean it.

## Keys and field separation

-k, --key=KEYDEF
: Define a key. KEYDEF is `F[.C][OPTS][,F[.C][OPTS]]`: start field and optional character offset, then optional end field and offset (default: end of line). OPTS after the start apply to the whole key; **b** after the start applies only to the start position and **b** after the end only to the end. A key with no OPTS letters inherits the global ordering options; a key with any letter does not. May be repeated. The obsolete `+POS1 -POS2` form (origin 0) is still accepted, with an "obsolescent key" note under **--debug**.

-t, --field-separator=SEP
: Use the single byte SEP as field separator instead of the blank/non-blank transition. `\0` means NUL. A multi-byte SEP is an error. SEP itself is not part of any field. May be given more than once only with the same value.

## Mode options

-c, --check[=diagnose-first]
: Check only. Print the first out-of-order line as `sort: FILE:LINE: disorder: TEXT` on standard error and exit 1; print nothing and exit 0 if ordered. With **-u**, equal neighbours also count as disorder. Exactly one input is allowed.

-C, --check=quiet, --check=silent
: Like **-c** but silent; only the exit status reports the result. **-c** and **-C** together are an error.

-m, --merge
: Merge inputs that are already sorted by the same options. Reads one line from each input at a time, so it needs very little memory; on equal keys the earlier input wins. Unsorted input gives unsorted output with no diagnostic (use **-c** first). A file named twice as `-` is read completely first.

-u, --unique
: Print only the first line of each run of lines whose keys compare equal. Implies no last-resort comparison. With keys, "equal" means the keys are equal, not the whole lines.

-s, --stable
: Disable the last-resort comparison: lines with equal keys keep their input order.

-z, --zero-terminated
: Records end with NUL instead of newline, on input and output, to pair with `find -print0` and `xargs -0`. It does not change how **--files0-from** reads its list, which is always NUL-separated.

-o, --output=FILE
: Write the result to FILE. The input is read completely before FILE is opened for writing, so `sort -o f f` is safe in place. Giving two different **-o** names is an error. If FILE cannot be opened, nothing is sorted: `sort: open failed: FILE: ...` and exit 2.

--files0-from=F
: Take the input file names from F, separated by NUL; F of `-` reads the names from standard input. A trailing NUL is allowed; an empty name is `sort: F:N: invalid zero-length file name`; an empty list is `sort: no input from 'F'`. No other FILE operands may be given.

## Resource options

-S, --buffer-size=SIZE
: Memory to use before spilling sorted runs to temporary files. Digits with an optional one-letter suffix: `b` bytes, `K` (default when no suffix), `M`, `G`, `T`, `P`, `E`, `Z`, `Y`, `R`, `Q` (powers of 1024), or `%` of physical memory. Default is an eighth of memory. The figure is approximate: sorting needs some room beyond the lines themselves.

-T, --temporary-directory=DIR
: Directory for temporary files, default `$TMPDIR` or `/tmp`. Repeatable; directories are used in turn. Temporary files are unlinked at creation, so none is left behind even if sort is killed.

--batch-size=NMERGE
: Merge at most NMERGE runs at once (default 16, minimum 2, capped by the descriptor limit). More runs than that take extra merge passes.

--compress-program=PROG
: Pipe temporary files through PROG when writing and through `PROG -d` when reading, e.g. `gzip` or `zstd`. Failure to run it gives `couldn't execute 'PROG': ...`.

--parallel=N
: Use at most N threads for sorting (default: number of processors, at most 8). 0 is an error.

--debug
: Annotate output: under each line underline the part used as the key, and warn on standard error about questionable usage (leading blanks significant in a key, **-r** only affecting the last resort, numeric keys spanning several fields, ignored options). Rejected with **-c**, **-C** and **-o**.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

--help, --version
: Print help or version and exit 0 (standard output).

## Option interactions and precedence

    global ordering letters --+
                              |  inherited only by keys that have no letters
    -k KEYDEF letters --------+--> ordering for that key
    -t / blanks --> field boundaries (shared by all keys)
    -s or -u present? --> no last-resort comparison; otherwise whole-line
                          bytewise comparison, reversed by -r

* Mutually exclusive ordering modes: **-g -h -n -M -R -V** (and **-d**/**-i** with a numeric mode) cannot be combined on the same key; sort reports `options '-gnr' are incompatible` and exits 2.
* **-c**/**-C** cannot be combined with **-o** (`options '-co' are incompatible`), **--debug** or more than one input.
* **-m** with **-c** is a check; with **-u** it also drops duplicates.
* Options may follow operands (`sort f.txt -r` works); use `--` before file names starting with `-`.

# OPERANDS

FILE
: Input file. `-` is standard input. With no FILE standard input is read. Directories give `sort: read failed: DIR: Is a directory`. Several FILEs are concatenated before sorting (or merged with **-m**).

# FIELDS AND KEYS

By default a field is a (possibly empty) run of blanks followed by a run of non-blanks, so the leading blanks belong to the field. With **-t**, fields are separated by SEP exactly: `a,,b` has three fields.

    line:      "  apple   42  x"
    default:   |--F1------||-F2---||F3|     F1="  apple" F2="   42" F3="  x"
    -k2,2:     key is "   42"      (blanks included, hence -b or -n)
    -k2.4,2.5: characters 4..5 of field 2
    -t, line "b,2,x":   F1="b" F2="2" F3="x"

An end position without a character offset (`-k2,2`) includes the whole end field; with one (`-k2.4,2.5`) it ends at that character. Offsets count in bytes. A key whose start lies beyond the line is empty.

# INPUT

Input is read as bytes; any encoding works. A final line without newline is accepted and gets a newline in the output (or NUL with **-z**). Embedded NULs are ordinary bytes unless **-z**. When input does not fit **-S** memory, sorted runs are written to temporary files and merged (external merge sort).

    inputs --> split into records --> sort runs in memory (threads)
                                          |
                  spill run N to temp file when buffer is full
                                          v
              k-way merge, at most --batch-size runs per pass --> output

# OUTPUT

Standard output
: The sorted records, each terminated by newline (NUL with **-z**). Nothing is written with **-c/-C**. Output starts only after all input is read (except **-m**, which streams).

Standard error
: Diagnostics, prefixed `sort:`; **--debug** notes; the **-c** disorder line.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success (with -c/-C: the input is ordered). |
| 1 | With -c/-C: the input is not ordered. |
| 2 | An error occurred (unreadable input, bad option or key, unsupported option, cannot write). |

# ENVIRONMENT

TMPDIR
: Directory for temporary files when **-T** is not given (fallback `/tmp`).

LC_ALL, LC_COLLATE, LC_CTYPE, LC_NUMERIC, LANG
: Ignored. Comparison is bytewise.

# FILES

Temporary files are created in the **-T**/`$TMPDIR`/`/tmp` directory and unlinked immediately.

# EXAMPLES

Sort lines and drop duplicates (run in a scratch directory):

    $ printf 'banana\napple\nCherry\napple\n' | sort -u
    Cherry
    apple
    banana

Case-insensitive, then ties keep input order:

    $ printf 'a 1\nA 2\na 3\n' | sort -f -s -k1,1
    a 1
    A 2
    a 3

Sort by second field numerically, and largest first:

    $ printf 'b 2\na 10\nc 1\n' | sort -k2,2n
    c 1
    b 2
    a 10
    $ printf 'b 2\na 10\nc 1\n' | sort -k2,2nr
    a 10
    b 2
    c 1

Human sizes and month names, version numbers:

    $ printf '2K\n1G\n512\n3M\n' | sort -h        # 512 2K 3M 1G
    $ printf 'Mar\nJan\nfoo\nDec\n' | sort -M      # foo Jan Mar Dec
    $ printf 'a1.10\na1.9\na1.2\n' | sort -V       # a1.2 a1.9 a1.10

Colon-separated, sort by 2nd field:

    $ printf 'x:b\ny:a\n' | sort -t: -k2,2
    y:a
    x:b

In-place sort (safe):

    sort -o list.txt list.txt

Check order in a script:

    if sort -C data.txt; then echo sorted; else echo "not sorted"; fi

NUL-separated names, and many files without a long command line:

    find . -name '*.log' -print0 | sort -z | tr '\0' '\n'
    find . -name '*.log' -print0 | sort --files0-from=- | head

Large sort with a private temporary directory and compression:

    sort -S 512M -T /var/tmp --compress-program=gzip big.txt >sorted.txt

# DIAGNOSTICS

sort: cannot read: FILE: No such file or directory
: FILE does not exist or is unreadable ("Permission denied"). Exit 2. No sorted output is written at all: sort stops with status 2 as soon as an input cannot be opened. Fix the path or permissions.

sort: read failed: DIR: Is a directory
: A directory was given as input. Exit 2.

sort: open failed: FILE: ...
: Used for **-o** targets, **--files0-from** lists and **-c** inputs that cannot be opened.

sort: FILE:LINE: disorder: TEXT
: **-c**: line LINE is out of order. Exit 1. With **-u** this also fires for duplicates.

sort: field number is zero: invalid field specification '0'
: Key fields start at 1.

sort: options '-gnr' are incompatible
: More than one ordering mode on the same key. Split the keys: `-k1,1n -k2,2g`.

sort: multi-character tab 'ab'
: **-t** takes one byte; use `-t '\0'` for NUL.

sort: invalid suffix in -S argument '12x'
: Use one of b K M G T P E Z Y R Q %.

sort: extra operand 'kv' not allowed with -c
: Check mode takes one input.

sort: options '-cC' are incompatible
: Give only one of **-c** and **-C**.

sort: invalid argument 'bogus' for '--sort'
: Followed by the list of valid arguments.

sort: cannot create temporary file in 'DIR': No such file or directory
: **-T** or `$TMPDIR` names a directory that does not exist or is not writable. Fix it or unset TMPDIR.

sort: number in parallel must be nonzero; invalid --batch-size argument '1'; minimum --batch-size argument is '2'
: Out-of-range numbers.

sort: option requires an argument -- 'o'; unrecognized option '--bogus'
: Usage errors; followed by `Try 'sort --help' for more information.` Exit 2.

sort: no input from '-'
: **--files0-from** received an empty list.

sort: text ordering performed using simple byte comparison
: Only with **--debug**; informational.

# CAVEATS

* Without a key, `sort -n` compares only the leading number; lines that do not start with a number are all equal (0) and then ordered bytewise.
* `sort -k2` uses everything from field 2 to the end of line, not just field 2. Write `-k2,2` for a single field.
* A global **-r** is not inherited by keys that carry their own letters.
* Leading blanks belong to the following field, so `-k2,2` on blank-aligned columns usually wants **-b** or a numeric flag.

# TROUBLESHOOTING

Output looks "wrongly" sorted (uppercase first, `10` before `9`)
: Comparison is bytewise: `Cherry` precedes `apple`, `10` precedes `9`. Use **-f** for case folding and **-n** for numbers. Locale settings are ignored on purpose.

`-k2` sorts on more than field 2
: Add the end: `-k2,2`.

`sort -c` says disorder but the file looks sorted
: The file was sorted with different options (locale, **-n**, **-f**). Check with the same options you intend to use.

`uniq` leaves duplicates
: uniq only merges adjacent lines; run `sort file | uniq` or `sort -u file`.

Sorting a very large file fills `/tmp`
: Point **-T** to a bigger volume, raise **-S**, or use **--compress-program**.

# OPTION REFERENCE

Every option as `sort --help` lists it, with its long names. Descriptions follow the built-in help.

-b, --ignore-leading-blanks
: ignore leading blanks

-d, --dictionary-order
: consider only blanks and alphanumeric characters

-f, --ignore-case
: fold lower case to upper case characters

-g, --general-numeric-sort
: compare according to general numerical value

-i, --ignore-nonprinting
: consider only printable characters

-M, --month-sort
: compare (unknown) < 'JAN' < ... < 'DEC'

-h, --human-numeric-sort
: compare human readable numbers (e.g., 2K 1G)

-n, --numeric-sort
: compare according to string numerical value

-R, --random-sort
: shuffle, but group identical keys

--random-source=FILE
: get random bytes from FILE

-r, --reverse
: reverse the result of comparisons

--sort=WORD
: sort according to WORD: general-numeric -g, human-numeric -h, month -M, numeric -n, random -R, version -V

-V, --version-sort
: natural sort of (version) numbers within text

--batch-size=NMERGE
: merge at most NMERGE inputs at once

-c, --check, --check=diagnose-first
: check for sorted input; do not sort

-C, --check=quiet, --check=silent
: like -c, but do not report first bad line

--compress-program=PROG
: compress temporaries with PROG; decompress them with PROG -d

--debug
: annotate the part of the line used to sort, and warn about questionable usage to stderr

--files0-from=F
: read input from the files specified by NUL-terminated names in file F; If F is - then read names from standard input

-k, --key=KEYDEF
: sort via a key; KEYDEF gives location and type

-m, --merge
: merge already sorted files; do not sort

-o, --output=FILE
: write result to FILE instead of standard output

-s, --stable
: stabilize sort by disabling last-resort comparison

-S, --buffer-size=SIZE
: use SIZE for main memory buffer

-t, --field-separator=SEP
: use SEP instead of non-blank to blank transition

-T, --temporary-directory=DIR
: use DIR for temporaries, not $TMPDIR or /tmp; multiple options specify multiple directories

--parallel=N
: change the number of sorts run concurrently to N

-u, --unique
: output only the first of lines with equal keys; with -c, check for strict ordering

-z, --zero-terminated
: line delimiter is NUL, not newline

--help
: display this help and exit

--version
: output version information and exit

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/sort --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "sort invocation" (`info '(coreutils) sort invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/sort-invocation.html) and "Version sort ordering"; POSIX.1-2024 (IEEE Std 1003.1-2024), sort, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/sort.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_sort.sh`).

See docs/compatibility/sort.md for details.

# LIMITATIONS

- `--debug` prints GNU's start-up notes on stderr and underlines the key extents under each output line (tabs shown as `>`, numeric/general/human/month keys marked only over the parsed text), in the C locale only; obsolete `+POS1 -POS2` keys are accepted. `--debug` with `-c`, `-C` or `-o` is rejected like GNU. `-V/--version-sort` follows gnulib's filevercmp (suffix handling, `~`, leading dots) and `-R/--random-sort` hashes keys with MD5 over the 16-byte `--random-source` seed exactly like GNU (the key text is NUL-terminated only when the collation locale is not C/POSIX), so seeded output matches GNU byte for byte; without a seed the system RNG is used.
- Temporary files lose their names as soon as they are made (not on Windows), so none is left behind however sort ends; GNU removes its own on exit and on signals.
- `-c`/`-C` and `-m` read one line per input at a time. `-m` with standard input named twice reads everything first.
- `-S` is approximate: the sorting itself needs some room beyond the lines.
- Comparison is bytewise (C locale). LC_COLLATE, LC_CTYPE and LC_NUMERIC (thousands separators, multibyte characters) are not consulted; `-f` folds ASCII only.
- `-g` parses with `double`; GNU uses `long double`, so values that differ only beyond 53 bits compare equal here, and values beyond the range of a double read as zero or infinity (1e-400 equals 0). NaNs compare equal to each other; GNU orders them by representation.
- An ambiguous long option prints `option '--s' is ambiguous` without GNU's `; possibilities:` list (shared `cli.badLong`).
- A write failure reports `write failed: 'standard output'` without the strerror text.

# SEE ALSO

uniq(1), comm(1), join(1), shuf(1), cut(1), awk(1), docs/compatibility/sort.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.3.

