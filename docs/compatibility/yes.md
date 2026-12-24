# yes: compatibility record

Status: matches GNU yes. Date: 2026-11-04

## Reference

GNU coreutils 9.7 (`/usr/bin/yes --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "yes invocation" (`info '(coreutils) yes invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/yes-invocation.html). POSIX does not specify `yes`. Behaviour was also checked by differential tests against the GNU binary (`sh test/test_yes.sh`).

## Supported options

- `--help`: Print usage and exit 0.
- `--version`: Print version and exit 0.
- `--`: End option processing.

## Library

Module `util_core.yes` (`src/lib/yes.zig`); `src/commands/yes.zig` is the argument parser and diagnostic wording only (decision 0004).

## Extensions

None.

## Known deviations and gaps

None known.

## Tests

test/test_yes.sh: differential checks of the first lines of output, the option rules and the diagnostics against GNU yes.

## Not yet done

- Not run under multicall dispatch.
- Not run on Windows or macOS.
