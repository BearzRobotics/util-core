# NAME

sort - sort, merge or check lines of text

# SYNOPSIS

    sort [OPTION]... [FILE]...
    sort [OPTION]... --files0-from=F
    sort --help | --version

# DESCRIPTION

Writes the sorted concatenation of all FILEs to standard output. With no FILE, or when FILE is `-`, standard input is read. Lines are compared by one or more keys (the whole line when no key is given); lines whose keys compare equal are then compared bytewise unless -s or -u is given.

# OPTIONS

-b, -d, -f, -i, -r
: Ignore leading blanks in key positions; dictionary order; fold case (ASCII); ignore non-printing (0x20-0x7e kept); reverse.

-n, -g, -h, -M
: Numeric (exact decimal), general numeric (double), human numeric (SI suffixes k/K, M..Q), month (JAN..DEC). `--sort=WORD` selects them by name or unique prefix.

-k F[.C][OPTS][,F[.C][OPTS]]
: Key definition; OPTS from `bdfghiMnRrV`. A key with no letters inherits the global options.

-t SEP
: Field separator (one byte, or `\0` for NUL).

-s, -u
: Stable (no last-resort comparison); output only the first of each run of equal keys.

-c, -C, --check[=diagnose-first|quiet|silent]
: Check that the single input is sorted (and strictly ordered with -u); exit 1 on disorder.

-m
: Merge presorted inputs (k-way, earlier input wins ties).

-o FILE
: Write to FILE; input is read completely first, so `sort -o f f` works.

-z
: NUL-terminated records.

--files0-from=F
: Read NUL-separated input names from F (`-` for standard input).

-S, --buffer-size=SIZE
: Sort about this much in memory; more goes to temporary files. A number counts KiB unless a suffix says otherwise (b, K, M, G, ..., %). The default is an eighth of the memory.

-T, --temporary-directory=DIR
: Where temporary files go, instead of `$TMPDIR` or `/tmp`. May be given several times.

--batch-size=NMERGE
: Merge at most NMERGE files at once (default 16, at most 256 or what the descriptor limit allows).

--compress-program=PROG
: Write temporary files through PROG and read them through PROG -d.

--parallel=N
: Sort on at most N threads (default: one per processor, up to 8).

-R, --random-sort, --random-source=FILE, -V, --version-sort, --debug
: Random order keeping equal keys together; version order; show the part of each line used to sort (see COMPATIBILITY).

--help, --version
: Print help or version and exit.

--json-in
: Take the file names from JSON records on standard input instead of operands, one array or one object per line, as `ls --json` and `find -json` write them: the file is `path_bytes` if the record has it, else `path`; records with `"total":true` are skipped. Every record is checked first, and a bad one means nothing is done. No records, nothing to do. It cannot be combined with file operands, and a file called `-` is that file, not standard input. Nothing is read as JSON without this option. Not in GNU.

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

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success (with -c/-C: the input is ordered). |
| 1 | With -c/-C: the input is not ordered. |
| 2 | An error occurred (unreadable input, bad option or key, unsupported option). |


# ENVIRONMENT

`TMPDIR`: where temporary files go. Locale variables are ignored; comparisons are bytewise.

# STANDARD STREAMS

Sorted output goes to standard output unless -o is given; diagnostics go to standard error prefixed with the command name.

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

docs/compatibility/sort.md, docs/architecture.md

# VERSION

This manual describes util-core 0.6.2.

