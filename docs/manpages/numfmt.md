# NAME

numfmt - convert numbers from and to human-readable strings

# SYNOPSIS

    numfmt [OPTION]... [NUMBER]...
    numfmt --help | --version

# DESCRIPTION

**numfmt** reformats numbers. It turns large raw numbers into compact human-readable forms with unit suffixes (`1048576` becomes `1.0M`, "bytes to human readable", "format file sizes", "add K/M/G"), and it does the reverse (`2K` becomes `2048`, "human readable to bytes", "expand suffixes"). It can also re-scale, round, pad, apply a printf-style format, and group digits.

NUMBERs are taken from the command line. With no NUMBER, numfmt reads standard input line by line, and converts one or more *fields* of each line (the first whitespace-separated field by default), leaving the rest of the line as it is. This makes it useful at the end of a pipeline: `du -sb * | numfmt --to=iec`, `ls -l | numfmt --field=5 --to=iec --header=1`.

    input number --[--from=UNIT: parse suffix, --from-unit=N]--> value
                 --[--to-unit=N, --to=UNIT: scale, --round=METHOD]--> scaled value
                 --[--format / --padding / --suffix / --grouping]--> text

With none of **--from**, **--to**, **--from-unit**, **--to-unit**, **--format**, **--grouping** (or **--padding** alone), numfmt copies numbers and re-pads them but does no scaling.

# CONVENTIONS

UNIT scalings:

| Scale | Meaning | Suffixes (value of K) |
|---|---|---|
| `none` | no scaling, no suffix accepted or produced (default) | |
| `si` | powers of 1000 | K, M, G, T, P, E, Z, Y, R, Q (K = 1000; output uses lowercase `k` for 1000) |
| `iec` | powers of 1024 | K, M, G, T, P, E, Z, Y, R, Q (K = 1024) |
| `iec-i` | powers of 1024 with `i` | Ki, Mi, Gi, Ti, ... |
| `auto` | (**--from** only) `K` etc. mean 1000... if there is no `i`; with `i` (`Ki`) 1024 | |

Numbers may be negative and may have a decimal fraction (`2.5M`); exponent forms such as `1e3` are not accepted. Long options may be abbreviated.

# OPTIONS

## Scaling

--from=UNIT
: Interpret input suffixes according to UNIT (default `none`: a suffix is rejected). `si`: `1K` = 1000; `iec`: `1K` = 1024 (`1Ki` also accepted); `iec-i`: requires the `i` (`1Ki`; plain `1K` gives `missing 'i' suffix in input`); `auto`: `1K` = 1000 and `1Ki` = 1024.

--to=UNIT
: Scale output into the biggest unit that keeps the number at most three integer digits, appending its suffix: `si` (1.0k, 1.5M), `iec` (1.0K, 1.0M), `iec-i` (1.0Ki). `none` prints a plain number.

--from-unit=N
: Multiply input by N before anything else (default 1): numbers that are counts of N-byte blocks, e.g. 512-byte blocks: `--from-unit=512 --to=iec 10` prints `5.0K`. N is a decimal number.

--to-unit=N
: Divide the value by N before output (default 1): `--to-unit=1000 5000` prints `5`.

--round=METHOD
: How to round when scaling or when a format has fewer digits: `from-zero` (default; away from zero, so 1550 in SI gives `1.6k` and 1001 gives `1.1k`), `up`, `down`, `towards-zero`, `nearest`. Examples: `--to=si --round=down 1999` gives `1.9k`; `--round=nearest 1550` gives `1.6k`.

## Fields and parsing

--field=FIELDS
: Which input fields to convert (default 1). FIELDS is a comma-separated list of numbers and ranges: `2`, `1,3`, `2-` (from 2 to the end), `-3` (1 to 3), `-` (all). Fields are numbered from 1 (`0` gives `fields are numbered from 1`).

-d, --delimiter=X
: Fields are separated by the single character X instead of runs of whitespace. With a delimiter, every occurrence of X separates fields. X longer than one character: `the delimiter must be a single character`.

--header[=N]
: Copy the first N lines (default 1 when given without N) unchanged. Ignored (with a warning) for command-line NUMBERs: `--header ignored with command-line input`.

--invalid=MODE
: What to do with fields that are not valid numbers: `abort` (default; print the diagnostic, stop at the first failure, exit 2), `fail` (print the diagnostic for every bad field, copy the line unchanged, continue, exit 2 at the end), `warn` (diagnostic, copy, continue, exit 0), `ignore` (copy silently, exit 0).

--suffix=SUFFIX
: Accept SUFFIX after input numbers (after any unit letter) and append it to output numbers: `--from=iec --suffix=B 2KB` is 2048, `--to=iec --suffix=B 2048` is `2.0KB`.

--unit-separator=SEP
: Print SEP between the number and its unit suffix, and accept it in input: `--to=si --unit-separator=' ' 2000` is `2.0 k`.

-z, --zero-terminated
: Input and output lines end in NUL instead of newline.

## Output layout

--padding=N
: Pad to N characters: N > 0 right-aligns (pads on the left), N < 0 left-aligns. Padding is ignored if the number is wider. When the input field is padded with blanks, output is padded to the same width automatically. `0` gives `invalid padding value '0'`.

--format=FORMAT
: Use a printf-style floating-point conversion `%[0]['][-][N][.][N]f` with optional surrounding text, for example `%10.2f`, `%08.3f`, `x%.1fy`. Exactly one `%f` is required; `%d`, `%%`-only or two directives are errors. Its width overrides **--padding** (`--format padding overriding --padding`). Not combinable with **--grouping**.

--grouping
: Insert the locale's thousands separator in the output number (`1,234,567`). The locale comes from LC_ALL, LC_NUMERIC or LANG (a locale without a thousands separator, such as C, gives the warning `grouping has no effect in this locale` and no grouping). Cannot be combined with **--to** or **--format**.

--debug
: Print extra warnings about invalid input and unused options on standard error (for example `no conversion option specified`, `large input value ...: possible precision loss`).

--json
: Print one JSON object per converted number instead of the converted lines: `input` (the field as read), `output` (the field as the text form prints it, padding and `--format` text included) and `value` (the number in the unit it is printed in, before `--to` scaling and rounding; omitted when a double cannot hold it exactly). Header lines and fields that `--field` does not select are not written. A field that cannot be converted is handled as `--invalid` says: `abort` stops without an object for it, the others write an object whose `output` is the input unchanged and which has no `value`; the diagnostic and exit status are those of the text form. Not in GNU numfmt.

--help, --version
: Print help or version, exit 0, to standard output.

## Option interactions and precedence

    parse --from / --suffix / --unit-separator
      -> multiply by --from-unit
      -> divide by --to-unit
      -> scale with --to and round with --round
      -> format with --format (else --padding) ; --grouping on plain numbers

* **--format** beats **--padding**; **--grouping** excludes **--to** and **--format**.
* Input suffix handling is decided only by **--from**; **--to** never relaxes it (`numfmt --to=si 1K` fails with `rejecting suffix in input`).
* **--invalid** decides diagnostics and exit status; **--debug** only adds warnings.

# OPERANDS

NUMBER
: Zero or more numbers, each converted and printed on its own line. If none are given, numbers are read from standard input.

# INPUT

Standard input is read line by line (NUL with **-z**). The selected fields are parsed as numbers (optional leading sign, digits, optional `.fraction`, optional unit suffix, optional **--suffix**). Leading blanks before a number are preserved with padding rules. Non-selected fields and field separators are copied unchanged. Numbers are held as double precision plus exact integer arithmetic where possible, so large values near 2^64 can lose precision; use **--debug** to see the warning `large input value ...: possible precision loss`. Values above 999Q cannot be scaled.

# OUTPUT

Standard output
: The converted numbers or lines. Output in `--to=si/iec` shows one decimal place for values below 10 in their unit (`1.5k`, `1.0M`) and none otherwise (`10k`, `118M`); rounding applies.

Standard error
: Diagnostics `numfmt: ...`.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | All numbers converted (or errors tolerated by `--invalid=warn/ignore`). |
| 1 | Usage error (bad option or argument). |
| 2 | A conversion failed (`--invalid=abort` or `fail`; with `fail` the final message `failed to convert some of the input numbers` is printed). |

# ENVIRONMENT

LC_ALL, LC_NUMERIC, LANG
: Consulted only by **--grouping** to find the thousands separator. All other formatting is in the C locale (decimal point `.`).

# EXAMPLES

Bytes to human readable:

    $ numfmt --to=iec 1048576 123456789
    1.0M
    118M
    $ numfmt --to=si 1000000 1500
    1.0M
    1.5k
    $ numfmt --to=iec-i 2048
    2.0Ki

Human readable to bytes:

    $ numfmt --from=iec 1K 2.5M
    1024
    2621440
    $ numfmt --from=auto 1Ki 1K
    1024
    1000

Convert between systems; blocks to bytes:

    $ numfmt --from=si --to=iec 5M
    4.8M
    $ numfmt --from-unit=512 --to=iec 10
    5.0K

Rounding:

    $ numfmt --to=si 1550
    1.6k
    $ numfmt --to=si --round=down 1999
    1.9k

Fields and delimiters in a pipeline:

    $ echo '5 1024 x' | numfmt --field=2 --to=iec
    5 1.0K x
    $ echo 'a:1024:b' | numfmt -d: --field=2 --to=si
    a:1.1k:b
    $ echo '1024 2048 3072' | numfmt --field=2- --to=iec
    1024 2.0K 3.0K

Human-readable sizes of a `du`/`ls` listing, keeping the header:

    ls -l | numfmt --header=1 --field=5 --to=iec
    du -sb /var/log/* | numfmt --field=1 --to=iec --padding=8

Padding, formats and suffix:

    $ numfmt --padding=8 12
          12
    $ numfmt --padding=-8 12 | cat -A
    12      $
    $ numfmt --format='%08.3f' 3.14159
    0003.142
    $ numfmt --to=iec --suffix=B 2048
    2.0KB

Digit grouping (needs a locale with a separator, e.g. `LC_ALL=en_US.UTF-8`):

    $ numfmt --grouping 1234567
    1,234,567

Tolerate bad lines:

    $ printf 'abc 5\n' | numfmt --invalid=warn
    numfmt: invalid number: 'abc'
    abc 5

JSON output:

    $ numfmt --json --to=si 1500
    {"input":"1500","output":"1.5k","value":1500}

# DIAGNOSTICS

numfmt: invalid number: 'abc'
: The field is not a number. With default **--invalid=abort** the run stops, exit 2. Use `--invalid=warn` or `ignore` to continue.

numfmt: rejecting suffix in input: '1K' (consider using --from)
: A unit suffix appeared but **--from** is `none`. Add `--from=si`, `iec` or `auto`.

numfmt: invalid suffix in input: '1e3'
: Unknown unit letters (exponent notation is not supported).

numfmt: missing 'i' suffix in input: '1K' (e.g Ki/Mi/Gi)
: **--from=iec-i** needs `Ki`, not `K`.

numfmt: value too large to be printed: '1.18059e+21' (consider using --to)
: The number does not fit without scaling; add **--to**. `value too large to be converted` is the input-side equivalent; `cannot handle values > 999Q` means even scaling cannot print it.

numfmt: invalid argument 'bogus' for '--to'
: Followed by the list of valid values. Exit 1. Likewise for **--from**, **--round**, **--invalid**.

numfmt: invalid padding value '0'; invalid field value; fields are numbered from 1; invalid field range; invalid decreasing range; missing list of fields
: Option value errors, followed by `Try 'numfmt --help' for more information.`

numfmt: invalid format '%d', directive must be %[0]['][-][N][.][N]f
: Also `format 'X' has no % directive`, `ends in %`, `has too many % directives`, `invalid precision`.

numfmt: the delimiter must be a single character
: **-d** takes one character.

numfmt: --grouping cannot be combined with --format; grouping cannot be combined with --to
: Choose one.

numfmt: grouping has no effect in this locale
: The locale has no thousands separator; set LC_ALL to a locale that has one.

numfmt: failed to convert some of the input numbers
: Final line with `--invalid=fail`. Exit 2.

# CAVEATS

* Rounding defaults to *from-zero* (away from zero), so 1001 prints as `1.1k`, not `1.0k`. Use `--round=nearest` for conventional rounding.
* Values below 1000 (or 1024) are not rescaled and are printed without a suffix.
* Standard input conversion happens per line; a header must be named with **--header**.
* Percent signs in **--format** other than the single directive are rejected.

# TROUBLESHOOTING

`rejecting suffix in input`
: Add `--from=iec` (for K = 1024) or `--from=si` (K = 1000).

Columns misalign after conversion
: Use **--padding=N** with a fixed width, or `--format='%10f'`.

Unexpected `1.1k` for 1001
: That is from-zero rounding; see CAVEATS.

Only the first column is converted
: Default **--field** is 1. Use `--field=2` or `--field=1-`.

# OPTION REFERENCE

Every option as `numfmt --help` lists it, with its long names. Descriptions follow the built-in help.

--debug
: print warnings about invalid input

-d, --delimiter=X
: use X instead of whitespace for field delimiter

--field=FIELDS
: replace the numbers in these input fields (default=1); see FIELDS below

--format=FORMAT
: use printf style floating-point FORMAT; see FORMAT below for details

--from=UNIT
: auto-scale input numbers to UNITs; default is 'none'; see UNIT below

--from-unit=N
: specify the input unit size (instead of the default 1)

--grouping
: use locale-defined grouping of digits, e.g. 1,000,000 (which means it has no effect in the C/POSIX locale)

--header[=N]
: print (without converting) the first N header lines; N defaults to 1 if not specified

--invalid=MODE
: failure mode for invalid numbers: MODE can be: abort (default), fail, warn, ignore

--padding=N
: pad the output to N characters; positive N will right-align; negative N will left-align; padding is ignored if the output is wider than N; the default is to automatically pad if a whitespace is found

--round=METHOD
: use METHOD for rounding when scaling; METHOD can be: up, down, from-zero (default), towards-zero, nearest

--unit-separator=SEP
: insert SEP between number and unit on output, and accept an optional SEP in input numbers

--suffix=SUFFIX
: add SUFFIX to output numbers, and accept optional SUFFIX in input numbers

--to=UNIT
: auto-scale output numbers to UNITs; see UNIT below

--to-unit=N
: the output unit size (instead of the default 1)

-z, --zero-terminated
: line delimiter is NUL, not newline

--json
: print one JSON object per converted number (not in GNU)

--help
: display this help and exit

--version
: output version information and exit

-M
: from first to M'th field (inclusive)


# SEE ALSO

du(1), ls(1), df(1), printf(1), docs/compatibility/numfmt.md, docs/architecture.md

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/numfmt --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "numfmt invocation" (`info '(coreutils) numfmt invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/numfmt-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), numfmt, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/numfmt.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_numfmt.sh`).

See docs/compatibility/numfmt.md for details.

# LIMITATIONS

- Numbers are parsed and printed in the C locale (decimal point `.`); only `--grouping` consults LC_ALL/LC_NUMERIC/LANG, for the thousands separator.
- `--help` omits the "GNU coreutils online help" footer.


# VERSION

This manual describes util-core 0.6.3.
