# factor: compatibility record

Status: implemented with the gaps listed below; differential tests pass against GNU factor 9.7 in the C locale. Date: 2026-11-07

Library: `util_core.factor` (src/lib/factor.zig); the command is a thin wrapper (decision 0004).

## Reference

GNU coreutils 9.7 (`/usr/bin/factor --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "factor invocation" (`info '(coreutils) factor invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/factor-invocation.html). POSIX does not specify this utility. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_factor.sh`). Where POSIX and GNU differ, the text below says which one we follow.

## Supported options

- `-h, --exponents`: Print repeated factors as `p^e` unless e is 1.
- `--help, --version`: Print help or version and exit.

## Supported behaviour

- Numbers are read from the operands or, with none, from standard input (blank, tab and newline separate tokens). A leading `+` and leading blanks and zeros are accepted; anything else is `'TOKEN' is not a valid positive integer` (exit 1, processing continues).
- Numbers up to 2^128-1 use 128-bit arithmetic: trial division by primes below 2000, Miller-Rabin (25 prime bases), Brent's Pollard rho in Montgomery form (2^21 steps above 2^64), then Lenstra's elliptic-curve method (src/lib/factor_ecm.zig; references in the file). Larger inputs (up to 2048 bits) are reduced by trial division with std.math.big, perfect powers are split, and what remains is factored by the same elliptic-curve search.
- Output is `N: f1 f2 ...` in ascending order; `0:` and `1:` have no factors.

## Known deviations and gaps

- No known deviation in the numbers factored: every number GNU 9.7 factors is factored here, usually faster (two 64-bit primes take 0.2 seconds here and over a minute in GNU; 2^128+1 takes 0.2 seconds here and about a minute in GNU). The give-up after about 35 digits of factor search (and above 2048 bits) is reported as `too hard to factor`; GNU keeps running instead.
- `--version` prints `factor (util-core) 0.0.0-dev`; `--help` is shorter than GNU's.

## Extensions

None. Numbers above 2^128-1 are accepted as GNU (with GMP) does; the "too hard to factor" give-up after the elliptic-curve search is a deviation, see above.

## Tests

test/test_factor.sh (629 cases: every number to 300, word and 128-bit boundaries, prime products, powers, numbers beyond 128 bits, operand and stdin forms, errors, seeded random values, hard semiprimes of 56 to 72 bits, prime powers) compared with GNU factor 9.7 under LC_ALL=C. Run it against a ReleaseSafe or ReleaseFast build; a Debug build is too slow for the largest cases.

## Not yet done

- Not run under multicall dispatch.
- Not run on Windows or macOS.
