# NAME

printf - format and print data (C-style formatted output)

# SYNOPSIS

    printf FORMAT [ARGUMENT]...
    printf --help
    printf --version

# DESCRIPTION

**printf** writes text to standard output under control of FORMAT, in the style of the C `printf` function and the POSIX utility of the same name. FORMAT is ordinary text plus two kinds of special sequences: backslash escapes (`\n`, `\t`, `\x41`) and conversion specifications that start with `%` (`%s`, `%d`, `%5.2f`). Each conversion consumes the next ARGUMENT and converts it to the requested type.

It is the reliable alternative to echo(1): no option parsing of the text, no surprise from `-n` or `-e`, exact control of newlines, padding, number bases and quoting. Use it to print without a newline, to zero-pad numbers, to convert decimal to hex, to build tab- or NUL-separated records, and to quote arbitrary strings so they can be pasted back into a shell (`%q`).

**The format is reused** while arguments remain: `printf '%s\n' a b c` prints three lines. If a pass through FORMAT consumes no arguments, the remaining ones are ignored with a warning. If arguments run out in the middle of a pass, missing string arguments are taken as empty and missing numbers as 0, and output continues to the end of the format.

```text
  FORMAT --> scan --+-- text char ------------------------> output
                    +-- \escape  ------------------------> output byte(s)
                    +-- %conversion --> next ARGUMENT --> convert --> output
  arguments left after the end of FORMAT, and the pass used some?
        yes --> start FORMAT again           no --> finish
```

# OPTIONS

--help
: Print usage and the list of sequences to standard output; exit 0. Only recognised as the first argument.

--version
: Print version information; exit 0. First argument only.

--
: If it is the first argument, skipped; the next word is FORMAT. Use `printf -- '-x\n'` for a format that starts with a dash.

No other options exist. The first operand is always FORMAT, even if it begins with `-`, except for the two words above.

# OPERANDS

FORMAT
: Required. Its escapes and conversions are interpreted as below. Quote it with single quotes in the shell so that `\` and `%` reach the program.

ARGUMENT
: Any number. All arguments are text; numeric conversions parse them as numbers (see NUMBERS). Arguments are not interpreted for escapes except by `%b`.

# FORMAT ESCAPES

Interpreted in FORMAT (not in `%s` arguments):

| Sequence | Meaning |
|---|---|
| `\\` `\"` | backslash, double quote |
| `\a` `\b` `\e` `\f` | alert (7), backspace (8), escape (27), form feed (12) |
| `\n` `\r` `\t` `\v` | newline, carriage return, tab, vertical tab |
| `\c` | stop immediately: no further output, nothing else from FORMAT or arguments |
| `\NNN` | byte with octal value NNN (1 to 3 digits); `\0` prints a NUL byte |
| `\xHH` | byte with hex value HH (1 or 2 digits). With no hex digit: error "missing hexadecimal number in escape", status 1 |
| `\uHHHH`, `\UHHHHHHHH` | Unicode character; see below |
| `%%` | a literal percent sign |

Unknown escapes such as `\q` and a trailing lone backslash are printed unchanged. `\u` and `\U` need exactly 4 or 8 hex digits, otherwise the "missing hexadecimal number" error ends the run. A name below 0x80 prints that byte (`\u0041` is `A`). A higher one is written as UTF-8 when the locale (LC_ALL, LC_CTYPE, LANG) is UTF-8, and otherwise back as an escape in upper-case hex: `\u00E9`, `\U0001F600`. Surrogates (D800 to DFFF) are rejected with "invalid universal character name" and status 1.

Output produced before a fatal escape error is still written.

# CONVERSIONS

A conversion is `%`, optional flags, optional width, optional `.precision`, optional length modifier, and the conversion letter.

Flags: `-` left justify; `+` always sign; space leave room for sign; `#` alternative form (`0x` prefix, forced decimal point, leading `0` for octal); `0` pad with zeros; `'` group digits per LC_NUMERIC. Flags that make no sense for a conversion (for example `#` with `%d`, or `0` with `%s`) are rejected as an invalid conversion specification.

Width is a number, or `*` to take it from the next argument (a negative value means left justify). Precision is `.N` or `.*`: digits for integers, digits after the point for `%f`/`%e`, maximum **bytes** for `%s`. Widths and precisions count bytes, not characters. Length modifiers `h l L j z t` are accepted and ignored (`%b` and `%q` take none). The flag `I` (glibc: the locale's digits) is accepted for `d i u f F g G`; digits stay ASCII.

Numbered arguments: `%2$s` takes the second argument, `*3$` and `.*3$` take a width or precision from the third. Numbers count from where the current use of FORMAT began, and that use consumes as many arguments as the highest number, or as many as the unnumbered conversions took, whichever is more. `printf '%2$s %1$s\n' a b c d` prints `b a` then `d c`.

| Letter | Argument is converted as |
|---|---|
| `d` `i` | signed decimal integer |
| `u` | unsigned decimal (so `-1` is 18446744073709551615) |
| `o` `x` `X` | unsigned octal, lower/upper-case hexadecimal |
| `f` `F` `e` `E` `g` `G` `a` `A` | floating point (80-bit extended internally, as GNU) |
| `c` | the first byte of the argument; an empty argument prints a NUL byte |
| `s` | the string; precision truncates |
| `b` | string with backslash escapes interpreted like FORMAT, except octal is written `\0NNN`; `\c` stops all output. No flags, width or precision allowed |
| `q` | quoted so a shell reads it back as the same word: plain if safe, `'...'`, `"..."`, or `$'...'` for control bytes. No flags, width or precision allowed |
| `%` | literal percent (must be exactly `%%`) |

Any other letter, such as `%z`, `%(`, or a format that ends after `%`, is an "invalid conversion specification", a fatal error: printing stops (earlier output is kept) and the status is 1.

# NUMBERS

An argument for a numeric conversion is parsed like C `strtoimax`: optional leading blanks, optional sign, then decimal, octal (leading `0`), hexadecimal (`0x`), or binary (`0b`). `010` is 8 and `0x1f` is 31. A leading quote makes the value the character code of the next byte: `"'A"` is 65 (in a UTF-8 locale a full character is read, otherwise a byte). Characters following the character constant are ignored with a warning.

Problems print a diagnostic but do **not** stop output; the final status is 1:

* not a number at all: `'abc': expected a numeric value`, value used is 0
* leading number followed by junk: `'12abc': value not completely converted`, the leading number is used (`1e3` for `%d` falls here and gives 1)
* too large: `'99999999999999999999': Numerical result out of range`, the maximum is used (a floating number too large or too small for the 80-bit format says the same)

Empty or missing arguments count as 0 without a diagnostic.

# OUTPUT

Everything goes to standard output through an 8 KiB buffer and is flushed at the end (and before a fatal diagnostic). Diagnostics go to standard error, which can interleave oddly with buffered output when both are the same terminal. The formatted bytes are written exactly; no newline is added. There is no multibyte awareness: width and precision count bytes.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Success. A warning about excess arguments or a character constant does not change it. |
| 1 | Missing FORMAT, a bad numeric argument (output continued), a fatal format error (invalid conversion, missing hex digits, invalid universal character name, invalid `*` width/precision), a width or precision too large to print (`write error: field width or precision too large`), out of memory (`memory exhausted`), or a write error. |

# ENVIRONMENT

LC_ALL, LC_CTYPE, LANG
: Searched in that order, first non-empty wins. If the value names UTF-8, a quoted character constant (`'é`) yields the Unicode code point instead of the first byte.

LC_NUMERIC (and LC_ALL, LANG)
: The `'` flag groups digits and uses the decimal point of this locale (read when first needed). Under the C locale the flag has no visible effect; with `LANG=en_US.UTF-8`, `printf "%'d" 1234567` prints `1,234,567`.

# EXAMPLES

Basic, with format reuse:

    $ printf '%s=%d\n' a 1 b 2
    a=1
    b=2

Padding, precision, alignment:

    $ printf '%5.2f|%-8s|%08.3f\n' 3.14159 hi 2.5
     3.14|hi      |0002.500
    $ printf '%*d|%-*d|\n' 5 42 5 42
       42|42   |
    $ printf '%10.3s|\n' abcdef
           abc|

Number bases:

    $ printf '%x %X %o %#x %#o\n' 255 255 8 255 8
    ff FF 10 0xff 010
    $ printf '%d\n' 0x1f 010 "'A"
    31
    8
    65

Quote for the shell, and escapes in arguments with `%b`:

    $ printf '%q\n' 'a b' "it's" ''
    'a b'
    "it's"
    ''
    $ printf '%b\n' 'a\tb\0101'
    a	bA

No trailing newline, NUL separated records for `xargs -0`:

    printf '%s\0' one 'two words' | xargs -0 -n1 echo

Reuse of the format and missing arguments:

    $ printf '%s %s\n' a
    a 
    $ printf '%d %d\n' 1 2 3
    1 2
    3 0

Safe replacement for `echo -n` and `echo -e`:

    printf 'Continue? '
    printf '%s\n' "$user_text"

Print a string that starts with a dash or contains `%`:

    printf '%s\n' '-n' '100%'

# DIAGNOSTICS

printf: missing operand
: No FORMAT. Status 1.

printf: 'abc': expected a numeric value
: A numeric conversion got non-numeric text. Output continues with 0; status 1. Check the argument, or use `%s`.

printf: '12abc': value not completely converted
: Trailing junk after the number (including `1e3` or `3.5` for an integer conversion). Use `%f` for fractions.

printf: '99999999999999999999': Numerical result out of range
: The value does not fit in 64 bits. Status 1.

printf: %z: invalid conversion specification
: Unsupported letter or flag combination. Use `%%` for a literal percent. Output stops.

printf: missing hexadecimal number in escape
: `\x`, `\u` or `\U` without enough digits. Output stops.

printf: invalid universal character name \ud800
: A surrogate (D800 to DFFF) names no character.

printf: warning: ignoring excess arguments, starting with 'x'
: FORMAT has no conversions but arguments were given. Status stays 0.

printf: warning: X: character(s) following character constant have been ignored
: An argument like `'AB` used only `A`.

printf: write error: No space left on device
: stdout failed (disk full or closed). Status 1.

printf: write error: field width or precision too large
: A width or precision of 2147483647 or more; that conversion is omitted. Status 1.

# TROUBLESHOOTING

"My text with a percent sign breaks."
: In FORMAT `%` is special. Print user data with `printf '%s\n' "$data"`, never `printf "$data"`.

"The backslashes in arguments are not interpreted."
: Only FORMAT and `%b` arguments process escapes; use `%b`.

"Percent-d printed 0 and status is 1."
: The argument was not a number; see the diagnostic line before it.

"Characters like e-acute are misaligned in a table."
: Width counts bytes. Pad in the shell, or use a tool that knows display width (see expand(1), column).

# DIFFERENCES FROM GNU

Follows GNU printf 9.7 including `%b`, `%q`, `\e`, `\c`, and numbered `%N$` arguments, except that `%If` and `%Ig` print the number (GNU in the C locale prints only the point). `--help` text names util-core. The shell built-in printf of your shell may not support `%q`, `%b`, `'` or 80-bit floats.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/printf --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "printf invocation" (`info '(coreutils) printf invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/printf-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), printf, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/printf.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_printf.sh`).

See docs/compatibility/printf.md for details.

# LIMITATIONS

- `--help`/`--version` print util-core text (GNU prints its argv[0] path).
- Width and precision count bytes.
- `1e400` and other values beyond x87 range are `inf` only past f80, as in GNU.
- A width or precision of 2147483647 or more cannot be printed, as in C: the conversion is left out and the status is 1. The diagnostic gives the reason (`write error: field width or precision too large`; GNU: `write error`). Running out of memory is reported as `memory exhausted`.

# SEE ALSO

echo(1), seq(1), expr(1), od(1), docs/compatibility/printf.md

# VERSION

This manual describes util-core 0.6.3.
