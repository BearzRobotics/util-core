# NAME

factor - print the prime factors of each integer

# SYNOPSIS

    factor [OPTION] [NUMBER]...
    factor --help
    factor --version

# DESCRIPTION

**factor** breaks each positive integer into its prime factors (prime factorization, "prime decomposition") and prints one line per number: the number, a colon, and the primes in ascending order, repeated according to multiplicity (`12: 2 2 3`). With no NUMBER operands it reads numbers from standard input instead, so it works in pipelines.

Numbers up to 2^128 - 1 (about 3.4e38) are factored using exact 128-bit arithmetic: trial division by small primes, a Miller-Rabin primality test and Brent's variant of Pollard's rho method. Larger numbers are accepted too: small factors are removed by trial division, and what remains is attacked with big-integer Miller-Rabin and rho, which only succeeds practically when the number has a factor of moderate size. Every rho search stops after a fixed number of steps (536870912), and then the number is reported as "too hard".

# OPTIONS

-h, --exponents
: Print repeated factors in the form `p^e`, unless the exponent is 1: `360: 2^3 3^2 5`. The short option is **-h** (not **-e**), as in GNU.

--json
: Print one JSON object per number on its own line: `{"number":"12","factors":["2","2","3"]}`. Both the number (without leading zeros) and the factors are decimal **strings**, because they can exceed 2^53 and even 2^128. Factors are in ascending order with repeats; 0 and 1 have an empty list. A token that is not a number gets the usual error on standard error and no object. Cannot be combined with **-h** (`factor: --json cannot be combined with -h`, status 1). Not in GNU factor.

--help
: Print usage to standard output and exit 0.

--version
: Print version and exit 0.

--
: End of options, so that operands starting with `-` are seen as operands (they will be rejected as invalid, since negatives are not allowed).

Options can be mixed with operands in any order. Long options accept unique prefixes (`--exp`); **--json=VALUE** is rejected. An operand that starts with `-` is treated as an option, so `factor -5` fails with "invalid option -- '5'".

# OPERANDS

NUMBER
: A non-negative integer in decimal, of any length. A leading `+` and leading zeros are accepted (`+7` and `007` give `7: 7`). Not accepted: negative numbers, decimals (`1.5`), hexadecimal (`0x10`), exponents, empty strings, thousands separators. `0` and `1` print an empty factor list (`0:` and `1:`). Operands are processed in order; a bad one reports an error and processing goes on with the next.

# INPUT

If there are no NUMBER operands, numbers are read from standard input: any amount of text, separated by blanks (spaces, tabs) and newlines, in any layout (several per line, blank lines ignored). Reading is streaming, so very large inputs do not need to be held in memory. Each token is handled exactly like an operand, including errors.

# OUTPUT

One line per number on standard output: `NUMBER: F1 F2 ...`. For 0 and 1 the line is just `NUMBER:`. The number is printed in normalised form (`+7` and `007` become `7`). Output is written to a buffer and flushed at the end or when full, with the error messages appearing on standard error in between, so on one terminal the ordering of the two streams may differ from the order of the numbers.

# EXIT STATUS

| Status | Meaning |
|---|---|
| 0 | Every number was factored. |
| 1 | At least one token was not a valid number, or could not be factored ("too hard"), or an option error or a read/write error occurred. The other numbers are still processed and printed. |

# ENVIRONMENT

No environment variable is consulted.

# EXAMPLES

    $ factor 12
    12: 2 2 3
    $ factor -h 360
    360: 2^3 3^2 5
    $ factor 0 1 2
    0:
    1:
    2: 2

Large numbers (2^64 - 1 and 2^128 - 1):

    $ factor 18446744073709551615
    18446744073709551615: 3 5 17 257 641 65537 6700417
    $ factor 340282366920938463463374607431768211455
    340282366920938463463374607431768211455: 3 5 17 257 641 65537 274177 6700417 67280421310721

A beyond-128-bit number with moderate factors:

    $ factor 100000000000000000000000000000000000000007
    100000000000000000000000000000000000000007: 317 141767 1287620401 1728135292692949031248613

From standard input, several per line:

    $ printf '12\n15 20\n' | factor
    12: 2 2 3
    15: 3 5
    20: 2 2 5

Bad tokens do not stop the run, but the status is 1:

    $ printf '10\nxx\n' | factor; echo $?
    10: 2 5
    factor: 'xx' is not a valid positive integer
    1

JSON:

    $ factor --json 12 1
    {"number":"12","factors":["2","2","3"]}
    {"number":"1","factors":[]}

Is a number prime? (exactly one factor, itself):

    n=97; [ "$(factor "$n" | wc -w)" -eq 2 ] && echo prime

Largest prime factor:

    factor 600851475143 | awk '{print $NF}'

# DIAGNOSTICS

factor: 'abc' is not a valid positive integer
: The token is not a decimal integer. Quote shell expansions; check for decimal points, signs, hex or empty strings. The run continues; final status 1.

factor: 340282366920938463463374607431768211457: too hard to factor (no elliptic-curve method; gave up after 536870912 rho steps)
: The number (here 2^128 + 1) is above 128 bits or hard, with no small factors, and the rho method did not find a factor within its step limit (about a second on the tested machine). GNU factor finishes such numbers with the elliptic-curve method that is not implemented here. Use a different tool (for example PARI/GP `factor`). Status 1.

factor: invalid option -- 'x' / factor: option '--json' doesn't allow an argument
: Usage errors. Status 1.

factor: read error: MESSAGE
: Standard input could not be read. Status 1.

# TROUBLESHOOTING

"factor -5 says invalid option."
: Negative numbers are not supported and a leading dash means an option. Use `--` only if you want to see the "not a valid positive integer" message.

"factor hangs on a big number."
: A prime of 128 bits or more, or a product of two large primes, can take a long time or reach the step limit. Interrupt with Ctrl-C or run it under `timeout 60 factor N`. Time grows with the size of the second-smallest prime factor.

"Output is in the wrong order relative to errors."
: stdout is buffered; use `2>&1` with care or run `stdbuf -oL`.

# DIFFERENCES FROM GNU

Output text is identical to GNU factor for numbers that are factored. GNU uses GMP and elliptic curves and so also handles large hard numbers such as 2^128 + 1 immediately. **--json** is an extension.

# COMPATIBILITY

Reference: GNU coreutils 9.7 (`/usr/bin/factor --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "factor invocation" (`info '(coreutils) factor invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/factor-invocation.html). POSIX does not specify this utility. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_factor.sh`).

See docs/compatibility/factor.md for details.

# LIMITATIONS

- **Hard numbers:** GNU also uses elliptic-curve factoring; this implementation does not. A number whose smallest unresolved factors are both large (for example two primes of 57 bits needs about 10 seconds; two of 64 bits or 2^128+1 is out of reach) is reported on standard error as `too hard to factor` after 2^29 rho steps, exit status 1, instead of being factored. Numbers beyond 128 bits whose remaining part is composite are limited to a few thousand big-integer rho steps.
- `--version` prints `factor (util-core) 0.1.0`; `--help` is shorter than GNU's.

# SEE ALSO

seq(1), expr(1), bc(1), docs/compatibility/factor.md

# VERSION

This manual describes util-core 0.6.3.
