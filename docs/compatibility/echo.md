# echo: compatibility record

Status: matches GNU echo 9.7 in the C locale. Date: 2026-11-04

## Reference

GNU coreutils 9.7 (`/usr/bin/echo --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "echo invocation" (`info '(coreutils) echo invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/echo-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), echo, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/echo.html. Behaviour was also checked by differential tests against the GNU binary (`sh test/test_echo.sh`). Where POSIX and GNU differ, the text below says which one we follow.

## Supported options

- `-n`: Do not output the trailing newline.
- `-e`: Interpret backslash escapes: \\a \\b \\c \\e \\f \\n \\r \\t \\v \\\\ \\0NNN and \\NNN (up to 3 octal digits) \\xHH (1-2 hex digits). \\c stops all further output.
- `-E`: Do not interpret escapes (default). Last of -e/-E wins.
- POSIXLY_CORRECT: escapes are always interpreted and nothing is an option unless the first argument is exactly `-n`.
- `--help, --version`: Recognised only as the sole argument.

## Library

Module `util_core.echo` (`src/lib/echo.zig`); `src/commands/echo.zig` is the argument parser and diagnostic wording only (decision 0004).

## Extensions

None.

## Known deviations and gaps

None known.

## Tests

test/test_echo.sh

## Not yet done

- Not run under multicall dispatch.
- Not run on Windows or macOS.
