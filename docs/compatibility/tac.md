# tac: compatibility record

Status: implemented with the gaps listed below; differential tests pass against GNU tac 9.7. Date: 2026-11-04, `-r` 2026-12-07

## Reference

GNU coreutils 9.7 (`/usr/bin/tac --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-04: the GNU manual node "tac invocation" (`info '(coreutils) tac invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/tac-invocation.html). POSIX does not specify `tac`. Behaviour was also checked by differential tests against the GNU binary (`sh test/test_tac.sh`).

## Supported options

- `-b, --before`: The separator is attached to the beginning of the record that follows it.
- `-s, --separator=STRING`: Use STRING as the record separator (default newline). An empty string means NUL.
- `-r, --regex`: Interpret the separator as a regular expression, in the Emacs-style syntax GNU tac uses: `+` and `?` are operators, `\(` `\)` group, `\|` alternates, and `^` and `$` match at line boundaries. As in GNU the text is searched from the end, so `[0-9]+` finds each digit of `12` separately. The separator may not be empty.
- `--help, --version`: Print help or version and exit.

## Supported behaviour

- Each file is reversed separately; `-` and no operands mean standard input.
- Multi-byte separators are matched without overlap; the result was compared against GNU for overlapping and edge cases (separators at the start, end and doubled).

## Library

Module `util_core.tac` (`src/lib/tac.zig`); `src/commands/tac.zig` is the thin wrapper that parses arguments and words the diagnostics (decision 0004).

## Extensions

None.

## Known deviations and gaps

- With `-r` every input is read whole into memory. GNU reads in pieces.
- With `-r`, an alternation takes its longest branch only up to 512 bytes past the first one that matches.
- A named regular file is read backwards in 64 KiB windows (memory stays proportional to the window and the longest record). Standard input, pipes and size-0 pseudo files are read fully into memory; GNU spools those to a temporary file.
- Where GNU tac says less about a failure, ours keeps the reason: a directory operand is `read error: Is a directory` (GNU: `read error: Invalid argument`), and a failed write is always `write error: REASON` (GNU sometimes prints `write error` alone).

## Tests

test/test_tac.sh (stdout, normalised stderr, exit status compared with GNU tac 9.7).

## Not yet done

- Not run under multicall dispatch.
- Not run on Windows or macOS.
