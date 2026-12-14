# NAME

seq - print a sequence of numbers

# SYNOPSIS

    seq [OPTION]... LAST
    seq [OPTION]... FIRST LAST
    seq [OPTION]... FIRST INCREMENT LAST
    seq --help
    seq --version

# DESCRIPTION

**seq** prints the numbers from FIRST to LAST in steps of INCREMENT, one per line by default. It is the usual way to generate a counter or a range for a shell loop (`for i in $(seq 1 10)`), to number things, to create test data, or to produce evenly spaced decimal values. FIRST and INCREMENT default to 1. The sequence includes LAST when a step lands exactly on it, and is empty when it can never reach it (`seq 3 1` prints nothing and succeeds).

Operand count decides the meaning:

```text
 seq LAST                  1, 2, ..., LAST
 seq FIRST LAST            FIRST, FIRST+1, ..., LAST
 seq FIRST INCR LAST       FIRST, FIRST+INCR, ... while within LAST
                           INCR > 0 counts up (stop when value > LAST)
                           INCR < 0 counts down (stop when value < LAST)
```

Numbers may be integers, decimals (`0.1`), with exponents (`1e3`), hexadecimal (`0x10`), signed (`-5`, `+3`), or `inf`/`-inf`. Decimal arithmetic is exact: when FIRST, INCREMENT and LAST are plain decimal numbers and no format is given, values are held as scaled integers, so `seq 0 0.1 0.3` correctly includes `0.3` and never prints `0.30000000000000004`. With **-f**, hexadecimal or infinite operands, values are computed as FIRST + k * INCREMENT in floating point.

The number of digits after the point is the larger of those of FIRST and INCREMENT (not LAST): `seq 1 0.5 2` prints `1.0 1.5 2.0`, `seq 0.1 0.1 0.35` stops at `0.3`.

# OPTIONS

-f FORMAT, --format=FORMAT
: Print each number with the printf-style FORMAT. FORMAT must contain exactly one conversion for floating-point values (`%e %E %f %F %g %G %a %A`), optionally with flags, width and precision (`%.2f`, `%05.1f`), plus any text, and `%%` for a percent sign. Text before and after is repeated for every number. Integer conversions such as `%d` and `%s` are rejected. Cannot be combined with **-w**. Using **-f** switches from exact decimal arithmetic to floating-point.

-s STRING, --separator=STRING
: Put STRING between numbers instead of a newline. A final newline is always written after the last number, whatever the separator. STRING can be empty (`-s ''` gives `123`) or several characters. No escape processing: `-s '\t'` is a backslash and t; use `$'\t'` in bash.

-w, --equal-width
: Pad numbers with leading zeros to the same width, the width of the widest of FIRST and LAST as written. Applies only when all operands have a known number of decimals (not hexadecimal, not infinite). Negative numbers keep their sign in front of the zeros (`seq -w -1 1` gives `-1 00 01`).

--help
: Print usage and exit 0.

--version
: Print version and exit 0.

--
: End of options. Not usually needed for negative numbers because an argument starting with `-` and a digit or `.` is treated as a number (`seq -1 1`).

Short options bundle (`-ws:` is **-w** and **-s :**). A value can be attached (`-s,`, `--separator=,`) or separate (`-s ,`, `--separator ,`). Long options may be abbreviated when unambiguous (`--sep`, `--eq`, `--fo`). Options and operands can be mixed. Last **-f** or **-s** wins.

# OPERANDS

LAST, FIRST, INCREMENT
: Numbers as above. An operand that does not parse is an error (`seq: invalid floating point argument: 'abc'`); `nan` is rejected explicitly; an INCREMENT of 0 is rejected because the sequence would never end. One to three operands are required.

`inf` as LAST gives an endless sequence, ended only when the reader goes away or the process is killed. Always limit with `head`, `timeout`, or `ulimit -v`.

# OUTPUT

Standard output receives the numbers; standard input is not read. Output is buffered in 8 KiB blocks, so a pipeline reader sees whole blocks. Large integer sequences are generated with a fast path with identical output. Integers up to 64 bits are exact; beyond that, exact decimal arithmetic still holds for plain decimal operands (`seq 9223372036854775806 9223372036854775808` prints three lines).

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success (including an empty sequence). |
| 1 | Invalid number, zero increment, missing or extra operand, invalid format, invalid option, or write error. |

# ENVIRONMENT

No environment variable is consulted.

# EXAMPLES

    $ seq 3
    1
    2
    3
    $ seq 2 4
    2
    3
    4
    $ seq 1 2 9
    1
    3
    5
    7
    9
    $ seq 5 -1 1
    5
    4
    3
    2
    1

Decimals, exact:

    $ seq 0 0.1 0.3
    0.0
    0.1
    0.2
    0.3
    $ seq 1 0.5 2 | tr '\n' ' '
    1.0 1.5 2.0

One line with a separator:

    $ seq -s, 4
    1,2,3,4
    $ seq -s ', ' 3
    1, 2, 3

Zero padded names:

    $ seq -w 8 10
    08
    09
    10
    $ seq -f 'file%03.0f.txt' 3
    file001.txt
    file002.txt
    file003.txt

Formats:

    $ seq -f %.2f 1 0.5 2
    1.00
    1.50
    2.00
    $ seq -f '%5.1f%%' 2
      1.0%
      2.0%

Hexadecimal operands (printed in decimal):

    $ seq 0x10 0x12
    16
    17
    18

Loops (the sequence is generated before the loop starts):

    for i in $(seq 1 5); do echo "item $i"; done

Endless output, bounded:

    ( ulimit -v 2000000; seq 1 inf | head -n 3 )

Empty sequence is not an error:

    seq 3 1; echo $?        # prints 0

# DIAGNOSTICS

seq: invalid floating point argument: 'abc'
: An operand is not a number. Status 1.

seq: invalid 'not-a-number' argument: 'nan'
: NaN is not accepted. Status 1.

seq: invalid Zero increment value: '0'
: INCREMENT is zero. Status 1.

seq: missing operand / seq: extra operand '4'
: Give 1 to 3 operands. Status 1.

seq: format '%d' has unknown %d directive
: -f accepts only floating-point conversions; use `%.0f` for integers. Also `format 'x' has no % directive`, `format '%f%f' has too many % directives`, `format '...' ends in %`.

seq: format string may not be specified when printing equal width strings
: **-f** and **-w** were both given. Choose one, or build the padding in the format: `-f %03.0f`.

seq: option requires an argument -- 'f' / option '--separator' requires an argument
: Value missing after the option. Status 1.

seq: write error: No space left on device
: Output could not be written. Status 1.

# TROUBLESHOOTING

"seq 1 0.1 2 prints 1.0 1.1 ..., I wanted integers."
: Precision comes from FIRST and INCREMENT. Use integers, or `-f %.0f`.

"Negative numbers are taken as options."
: Only when written like `-x`. `-1`, `-.5` and `-1e3` are numbers. Use `--` before odd operands.

"seq 10 loops forever in a pipeline."
: Not seq; check the reader. Only `inf` or a huge LAST lasts long.

"Output lines of different widths."
: Use **-w** or a width in **-f**.

# CAVEATS

A defect in this release: when LAST has more decimals than FIRST and INCREMENT (for example `seq 1.5` or `seq 1 1.5`), the exact path prints the scaled integer (`10` for `1`, so `seq 1.5` prints `10`) instead of `1`, where GNU prints `1`. Avoid fractional LAST values with integer FIRST and INCREMENT, or give FIRST an equal number of decimals (`seq 1.0 1.5`, which prints `1.0`).

# DIFFERENCES FROM GNU

Same options, error texts and decimal-places rules as GNU seq 9.7. GNU uses 80-bit `long double`; the float path here does too. See the CAVEATS entry for the one known divergence.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/seq --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "seq invocation" (`info '(coreutils) seq invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/seq-invocation.html). POSIX does not specify `seq`. Behaviour was also checked by differential tests against the GNU binary (`sh test/test_seq.sh`).

See docs/compatibility/seq.md for details.

# LIMITATIONS

- The -f / hex / non-decimal path computes in x87 long double on every platform, as GNU does on x86.
- Decimal operands whose exact value does not fit in 128 bits fall back to the long double path. They are still printed with the decimal places of FIRST and INCREMENT, as in GNU, but the digits are those of a double.
- The `'` flag of `-f` groups digits and uses the locale's decimal point (Linux); otherwise numbers are written and read with `.`.
- An option that follows a number-like operand is still parsed as an option (GNU stops option parsing at the first negative-number operand).
- `--help` text is shorter than GNU's; ASCII quotes in diagnostics.

# SEE ALSO

printf(1), shuf(1), yes(1), head(1), docs/compatibility/seq.md

# VERSION

This manual describes util-core 0.6.3.
