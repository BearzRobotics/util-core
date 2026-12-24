# realpath: compatibility record

Status: implemented with the gaps listed below; differential tests pass against GNU realpath 9.7 in the C locale. Date: 2026-11-07

## Reference

GNU coreutils 9.7 (`/usr/bin/realpath --version` on the development machine, installed from Ubuntu `gnu-coreutils` 9.7-3ubuntu2.1). Consulted 2026-11-07: the GNU manual node "realpath invocation" (`info '(coreutils) realpath invocation'`, https://www.gnu.org/software/coreutils/manual/html_node/realpath-invocation.html); POSIX.1-2024 (IEEE Std 1003.1-2024), realpath, https://pubs.opengroup.org/onlinepubs/9799919799/utilities/realpath.html. Behaviour was also checked by differential tests against the GNU binary run with LC_ALL=C (`sh test/test_realpath.sh`). Where POSIX and GNU differ, the text below says which one we follow.

## Supported options

- `-E, --canonicalize` (9.12): all but the last component must exist, the default. The reference 9.7 rejects it. Written from the 9.12 source; no 9.12 binary was run.
- `-e, -m`: All components must exist / none need to.
- `-s, --strip, --no-symlinks`: Do not expand symbolic links (existence and loops are still diagnosed as GNU does). Of -s, -L and -P the last one given counts.
- `-L, -P`: Resolve `..` before symbolic links / as encountered (default).
- `-q`: Quiet.
- `-z`: NUL-terminated.
- `--relative-to=DIR, --relative-base=DIR`: Relative output; a relative-to directory outside the relative-base disables it.
- `--help, --version`: Print help or version and exit.

## Supported behaviour

- Same resolver as readlink (src/paths.zig). As in GNU, a component that cannot be examined (no search permission, a name too long, an I/O error) is an error except with `-m`.

## Library

Module `util_core.realpath` (src/lib/realpath.zig); `src/commands/realpath.zig` is the argument parser and diagnostics wrapper (decision 0004).

## Extensions

None. Output, diagnostics and exit status follow GNU (decision 0005).

## Known deviations and gaps

None known.

## Tests

test/test_realpath.sh (707 cases: option mixes over 33 paths, relative-to/base combinations, names that cannot be examined) — differential tests using run_tree (two fresh directories, GNU in one and ours in the other; stdout, stderr with the directory name masked, exit status and the resulting tree including symlink targets are compared).

## Not yet done

- Not run under multicall dispatch.
- Not run on Windows or macOS.
